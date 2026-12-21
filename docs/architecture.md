# SkyGraph — Architecture & Database Design

This document details the polyglot persistence architecture, data modeling, distributed consistency guarantees, indexing strategy, and sharding design of **SkyGraph**.

---

## 1. System Architecture

SkyGraph is a stateless Spring Boot REST API built on a **polyglot NoSQL architecture** combining **MongoDB** and **Neo4j**:

```mermaid
flowchart TB
    subgraph Clients
        UI["Web / REST Client"]
        Swagger["Swagger UI (/swagger-ui.html)"]
    end

    subgraph Backend["Spring Boot 3.5 Application (Java 17)"]
        Sec["Spring Security + JwtFilter<br/>(Stateless HMAC-SHA256 RBAC)"]
        Ctrl["REST Controllers<br/>(Auth, User, Flight, Airport, Airline, City)"]
        Svc["Service Layer<br/>(Hybrid Queries & Dual-DB Sync)"]
        Sim["Async Telemetry Simulator<br/>(CsvFlightLoader + SimulationClock)"]
        Repo["Spring Data Repositories<br/>(MongoDB + Neo4j)"]

        Sec --> Ctrl --> Svc --> Repo
        Sim --> Svc
    end

    subgraph DataLayer["Distributed NoSQL Data Layer"]
        Mongo[("MongoDB 3-Node Replica Set<br/>flights | airports | users")]
        Neo4j[("Neo4j Graph Database<br/>Airport | City | ROUTE | LOCATED_IN")]
    end

    UI --> Sec
    Swagger --> Sec
    Repo --> Mongo
    Repo --> Neo4j
```

### Layered Backend Design

- **`config/`**: Stateless JWT generation/validation (`JwtUtils`, `JwtFilter`), hierarchical RBAC (`SecurityConfig`), and the simulated timeline manager (`SimulationClock`).
- **`controller/`**: OpenAPI-annotated REST controllers exposing public, role-restricted, and admin endpoints.
- **`service/`**: Business logic, cross-database synchronization, hybrid query orchestration (`FlightService`, `CityService`), and asynchronous telemetry ingestion (`FlightSimulationManager`, `FlightSimulationService`, `CsvFlightLoader`).
- **`repository/`**: MongoDB aggregation pipelines, custom `WriteConcern.W1` telemetry updates (`FlightRepositoryCustomImpl`), `$geoNear` geospatial queries, and Neo4j Cypher traversals.

---

## 2. Data Modeling

### 2.1 MongoDB (Document Database)

MongoDB stores high-volume operational records, geospatial airport coordinates, and user accounts across three collections:

#### `flights` Collection (~4.77M documents)
Each document embeds flight identification, denormalized origin/destination airport details, schedule timestamps, aggregated delay/cancellation stats, and an optional live telemetry sub-document (`flight_log`) present while the flight is airborne:

```json
{
  "_id": "ObjectId(...)",
  "flight_info": {
    "flight_key": "JFK_AUS_AA_2026_2_25_726",
    "airline": { "iata": "AA", "name": "American Airlines Inc." },
    "schedule": {
      "departure_datetime": "2026-02-25T07:26:00.000Z",
      "arrival_datetime": "2026-02-25T10:40:00.000Z"
    }
  },
  "route": {
    "origin": {
      "iata": "JFK",
      "airport_name": "John F. Kennedy International Airport",
      "city": "New York",
      "state": "NY",
      "country": "USA"
    },
    "destination": {
      "iata": "AUS",
      "airport_name": "Austin-Bergstrom International Airport",
      "city": "Austin",
      "state": "TX",
      "country": "USA"
    },
    "distance_km": 2554.24
  },
  "stats": {
    "tot_delay_minutes": null,
    "is_cancelled": 0,
    "is_diverted": 0,
    "air_time_minutes": null
  },
  "flight_log": {
    "live_location": { "type": "Point", "coordinates": [-97.67045, 30.20174] },
    "altitude": 0,
    "speed": 2,
    "timestamp": "2026-02-25T16:44:52.000Z",
    "eta": "2026-02-25T16:41:12.000Z"
  }
}
```

#### `airports` Collection (342 documents)
Stores airport metadata with GeoJSON `Point` coordinates indexed via `2dsphere` for rapid emergency proximity queries:

```json
{
  "_id": "ABE",
  "name": "Lehigh Valley International Airport",
  "city": "Allentown",
  "state": "PA",
  "country": "USA",
  "location": { "type": "Point", "coordinates": [-75.4404, 40.65236] }
}
```

#### `users` Collection
Stores registered accounts with UUID identifiers, unique `username` and `email` indexes, BCrypt-hashed passwords (strength 12), and RBAC role (`REGISTERED_USER`, `TRAFFIC_CONTROLLER`, `AIRLINE_REPRESENTATIVE`, `ADMIN`).

---

### 2.2 Neo4j (Graph Database)

Neo4j models the aviation network topology to efficiently run multi-hop traversals, centrality rankings, and structural similarity queries:

```mermaid
graph LR
    A1["(:Airport)<br/>iata_code, name,<br/>latitude, longitude"]
    A2["(:Airport)<br/>iata_code, name,<br/>latitude, longitude"]
    C1["(:City)<br/>city_state, name, state_id,<br/>population, density, timezone"]

    A1 -- "[:ROUTE {num_voli, mean_scheduled_time}]" --> A2
    A1 -- "[:LOCATED_IN]" --> C1
```

- **Composite City Key (`city_state`)**: Prevents ambiguity across duplicate US city names (e.g., `salt_lake_city_ut_usa`).
- **Incremental Route Maintenance**: Each `ROUTE` relationship maintains `num_voli` (flight count) and `mean_scheduled_time`, allowing `O(1)` running-average updates whenever a flight is created, updated, or deleted without scanning historical flights.

---

## 3. Hybrid Polyglot Queries

SkyGraph leverages both databases together for workflows that require both graph topology and detailed operational schedules:

1. **Quickest Real Multi-Hop Itinerary** (`GET /api/routes/quickest-real`):
   - **Step 1 (Neo4j)**: Enumerates up to 10 candidate airport-code paths between `origin` and `dest` up to `maxHops`.
   - **Step 2 (MongoDB)**: For each candidate path, queries the earliest scheduled departure per leg while enforcing a **minimum 45-minute layover** between connecting flights.
   - **Step 3 (Application)**: Computes total door-to-door duration for all feasible itineraries and returns the fastest valid journey.

2. **City Traffic Statistics** (`GET /api/cities/{city}/stats`):
   - **Step 1 (Neo4j)**: Resolves all `Airport` IATA codes connected to the target `City` via `LOCATED_IN`.
   - **Step 2 (MongoDB)**: Counts departures and arrivals across those IATA codes within the requested `TimeInterval`.

---

## 4. Consistency, CAP Theorem & Sharding

### 4.1 Cross-Database Consistency Protocol

Write operations affecting shared entities (`Airport` and `Flight` CRUD) follow a deterministic **Neo4j-first** protocol:

1. **Phase 1 — Neo4j**: Execute the graph mutation first. If it fails, abort immediately so MongoDB remains untouched.
2. **Phase 2 — MongoDB**: Execute the document mutation. If it fails after Neo4j has committed, emit a structured critical error log specifying the exact compensating action required to roll back the Neo4j change.

### 4.2 MongoDB Replica Set & CAP Trade-Offs

In production/cluster deployment, MongoDB runs as a **3-node Replica Set** providing Partition Tolerance (**P**), with per-operation **C/A** policies:

| Operation Type | Policy | CAP Focus | Rationale |
| :--- | :--- | :---: | :--- |
| Live telemetry updates (`flight_log`) | `WriteConcern.W1` | **AP** | High-frequency (~20k/day) ephemeral position snapshots; low latency and availability outweigh single-tick durability |
| Critical writes (Flight/Airport/User CRUD) | `WriteConcern.MAJORITY` | **CP** | Guarantees replication across at least 2 of 3 nodes before acknowledging |
| Read queries | `readPreference=nearest` | **AP** | Routes reads to the lowest-latency replica member under eventual consistency |

### 4.3 Horizontal Sharding Strategy

To scale beyond a single replica set under the estimated daily workload (~30,000 flight searches and ~20,000 live telemetry updates/day), the `flights` collection is designed for a **compound shard key**:

```json
{ "route.origin.iata": 1, "flight_info.flight_key": 1 }
```

- **Prefix (`route.origin.iata`)**: Preserves data locality so origin-filtered searches route to targeted shards instead of scatter-gather broadcasts.
- **Suffix (`flight_info.flight_key`)**: Provides unique granularity so major hubs (e.g., `ATL`, `JFK`, `ORD`) split cleanly across chunks without creating write hotspots.

The `airports` (342 docs) and `users` collections are small enough that sharding is unnecessary.

---

## 5. Indexing & Experimental Validation

All database indexes are codified in [`database/mongodb/indexes.js`](../database/mongodb/indexes.js) and [`database/neo4j/load_datasets.cypher`](../database/neo4j/load_datasets.cypher).

### MongoDB Benchmarks (`explain("executionStats")`)

| Test Scenario | Index | Docs Examined | Docs Returned | Execution Time |
| :--- | :--- | :---: | :---: | :---: |
| Temporal range on `flights` | None (COLLSCAN) | 4,772,506 | 18,175 | 49,344 ms |
| Temporal range on `flights` | `flight_info.schedule.departure_datetime` | 18,175 | 18,175 | **618 ms** |
| Single flight lookup | `flight_info.flight_key` (unique) | 1 | 1 | **25 ms** |
| Emergency proximity (50 km) | `airports.location` (`2dsphere`) | 5 | 4 | **144 ms** |

### Neo4j Benchmarks (`PROFILE`)

| Query | Execution | DB Accesses | Total Time |
| :--- | :--- | :---: | :---: |
| Get `City` by `name` | Without Index | 630 | 512 ms |
| Get `City` by `name` | With Range Index on `City.name` | **8** | **473 ms** |
| Get `Airport` by `iata_code` | Without Index | 690 | 298 ms |
| Get `Airport` by `iata_code` | With Unique Constraint on `Airport.iata_code` | **6** | **239 ms** |

---

## 6. Real-Time Flight Simulation

At startup, `FlightSimulationManager` (`CommandLineRunner`) loads [`data/logs.csv`](../data/logs.csv) via `CsvFlightLoader` into a timestamp-ordered min-heap (`PriorityQueue<FlightLogDTO>`). `FlightSimulationService` (`@Async`) processes telemetry batches against `SimulationClock` (advancing in 10-minute simulated steps) and updates `flight_log` in MongoDB with `WriteConcern.W1`. A scheduled task (`FlightService.checkLandingFlights`) checks airborne flights every 5 minutes and finalizes landed flights (altitude `< 500 ft` and `now >= ETA`) by recording their final delay and clearing `flight_log`.
