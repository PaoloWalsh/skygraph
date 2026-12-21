# SkyGraph

**Polyglot NoSQL Flight Tracking & Aviation Analytics Platform**

[![Java](https://img.shields.io/badge/Java-17-ED8B00?logo=openjdk&logoColor=white)](https://openjdk.org/)
[![Spring Boot](https://img.shields.io/badge/Spring%20Boot-3.5.0-6DB33F?logo=springboot&logoColor=white)](https://spring.io/projects/spring-boot)
[![MongoDB](https://img.shields.io/badge/MongoDB-Replica%20Set-47A248?logo=mongodb&logoColor=white)](https://www.mongodb.com/)
[![Neo4j](https://img.shields.io/badge/Neo4j-Graph%20DB-008CC1?logo=neo4j&logoColor=white)](https://neo4j.com/)
[![OpenAPI](https://img.shields.io/badge/OpenAPI-3.1%20%2F%20Swagger-85EA2D?logo=swagger&logoColor=black)](https://swagger.io/)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

SkyGraph is a backend REST API designed for large-scale air traffic monitoring and strategic aviation analytics. Built on a **polyglot persistence architecture** combining **MongoDB** (document store with geospatial & aggregation capabilities) and **Neo4j** (graph database for route topology & centrality analysis), it processes **4.77M+ historical and scheduled flights**, **6,500+ live telemetry logs**, **342 airports**, and **311 cities**.

> Developed for the *Large-Scale and Multi-Structured Databases* course (M.Sc. in Computer Engineering, University of Pisa, A.Y. 2025/2026).

---

## Table of Contents

- [Key Features](#key-features)
- [UI Design Mockups](#ui-design-mockups)
- [Architecture Overview](#architecture-overview)
- [Performance & Scalability Highlights](#performance--scalability-highlights)
- [Tech Stack](#tech-stack)
- [Project Structure](#project-structure)
- [Getting Started](#getting-started)
- [API Overview](#api-overview)
- [Documentation](#documentation)
- [Authors](#authors)
- [License](#license)

---

## Key Features

- **Real-Time Flight Tracking & Simulation**: Streams live flight telemetry (`lat`, `lon`, `altitude`, `speed`, `ETA`) asynchronously from FlightRadar24 logs into MongoDB using a priority-queue simulation clock, with automatic scheduled landing finalization.
- **Role-Based Access Control (RBAC)**: Stateless **JWT authentication** (HMAC-SHA256) with BCrypt password hashing and hierarchical Spring Security roles:
  `ADMIN` > `TRAFFIC_CONTROLLER` / `AIRLINE_REPRESENTATIVE` > `REGISTERED_USER` > `Guest`.
- **Traffic Controller Operations**:
  - **Emergency Landing Lookup**: Geospatial `$geoNear` query (MongoDB `2dsphere` index) returning the 5 closest airports to any live airborne flight.
  - **Closed-Airport Fallback**: Graph + spatial Cypher query ranking alternative hubs within 200 km by `sharedConnections / log(distanceKm + 1)`.
  - **Carrier & Route Performance**: Delay, flight volume, and distance analytics over configurable time intervals (`LAST_DAY`, `LAST_WEEK`, `LAST_MONTH`, `LAST_YEAR`).
- **Airline Representative Strategic Analytics**:
  - **Hybrid Quickest Real Itinerary**: Queries Neo4j for candidate multi-hop routes, then chains actual MongoDB flight schedules enforcing a strict **45-minute minimum layover**.
  - **Two-Hop Hub Centrality**: Custom Neo4j centrality score weighting direct outbound traffic (60%) and 1-hop neighbor traffic (40%).
  - **Network & City Insights**: Most frequent, cancelled, and diverted routes; delay trends by day of week; hybrid city traffic statistics; comprehensive airline efficiency reports (`km/min`).
- **Dual-Database CRUD Synchronization**: Atomic Neo4j-first write protocol keeping `Airport` and `ROUTE` graph relationships synchronized with MongoDB collections.

---

## UI Design Mockups

The REST API was designed to power an interactive web dashboard. Below are selected interface mockups from the project specification (all 7 screens are available in [`docs/mockups/`](docs/mockups/)):

| Live Flight Map & Search | Traffic Controller — Emergency & Alternatives |
| :---: | :---: |
| ![Flight Search Results](docs/mockups/02-flight-search-results.png) | ![Emergency Landing & Alternative Routes](docs/mockups/05-traffic-controller-emergency-alternatives.png) |

| Airline Representative — Routes & Hubs | Airline Representative — Cities & Delays |
| :---: | :---: |
| ![Airline Rep Routes and Airports](docs/mockups/06-airline-rep-routes-airports.png) | ![Airline Rep Cities and Airlines](docs/mockups/07-airline-rep-cities-airlines.png) |

---

## Architecture Overview

SkyGraph separates operational/analytical document workloads from topological graph workloads:

```mermaid
flowchart LR
    Client["REST Client / Swagger UI"] -->|JWT Bearer Auth| API["Spring Boot REST API<br/>(Controllers + Services)"]

    Sim["FlightSimulationManager<br/>(Async PriorityQueue)"] -->|W1 Live Telemetry| API

    API -->|Document & Geo Queries<br/>Aggregations / CRUD| Mongo[("MongoDB<br/>3-Node Replica Set<br/>(flights, airports, users)")]
    API -->|Cypher Traversals<br/>Centrality & Routes| Neo4j[("Neo4j Graph DB<br/>(Airport, City,<br/>ROUTE, LOCATED_IN)")]
```

| Database | Stored Entities | Primary Responsibilities |
| :--- | :--- | :--- |
| **MongoDB** | `flights` (4.77M+ docs), `airports` (GeoJSON), `users` | Historical & scheduled flights, live telemetry (`flight_log`), aggregation pipelines, `$geoNear` geospatial lookups, user authentication |
| **Neo4j** | `(:Airport)`, `(:City)`, `[:ROUTE]`, `[:LOCATED_IN]` | Multi-hop route discovery, hub centrality scoring, closed-airport similarity search, city-to-airport topological mapping |

For detailed data models, CAP theorem tuning, consistency protocols, and sharding design, see [`docs/architecture.md`](docs/architecture.md).

---

## Performance & Scalability Highlights

- **CAP Theorem Tuning (MongoDB Replica Set)**:
  - High-frequency `flight_log` telemetry updates use **`WriteConcern.W1`** to prioritize availability and low latency (**AP**).
  - Critical writes (flight CRUD, user management) use **`majority`** write concern for durability (**CP**).
  - Read operations use **`readPreference=nearest`** for minimal network latency.
- **Indexing Validation** (benchmarked via MongoDB `explain("executionStats")` and Neo4j `PROFILE` on 4.77M+ flight documents):

| Query / Target | Without Index | With Index | Improvement |
| :--- | :---: | :---: | :---: |
| MongoDB Temporal Range (`departure_datetime`) | 49,344 ms (4,772,506 docs) | **618 ms** (18,175 docs) | **~80× faster** (1:1 selectivity) |
| MongoDB Unique Lookup (`flight_key`) | Full scan | **25 ms** (1 doc) | Near `O(1)` |
| MongoDB Geospatial (`2dsphere`, 50 km radius) | Full scan | **144 ms** (5 docs examined) | Spatial pruning |
| Neo4j `Airport` lookup (`iata_code` constraint) | 690 DB accesses (298 ms) | **6 DB accesses** (239 ms) | **115× fewer DB hits** |
| Neo4j `City` lookup (`name` range index) | 630 DB accesses (512 ms) | **8 DB accesses** (473 ms) | **78× fewer DB hits** |

- **Horizontal Sharding Design**: Compound shard key `{ "route.origin.iata": 1, "flight_info.flight_key": 1 }` on `flights` combines origin-based data locality for targeted searches (~30k/day) with unique key granularity to prevent hub hotspots under heavy telemetry ingestion (~20k/day).

---

## Tech Stack

- **Backend**: Java 17, Spring Boot 3.5.0, Spring Web, Spring Validation
- **Security**: Spring Security, Stateless JWT (`jjwt 0.12.5`), BCrypt
- **Databases**: MongoDB (`spring-boot-starter-data-mongodb`), Neo4j (`spring-boot-starter-data-neo4j`)
- **API Documentation**: Springdoc OpenAPI 3 / Swagger UI (`2.8.9`)
- **Build & Tooling**: Maven Wrapper (`./mvnw`), Lombok, Docker Compose

---

## Project Structure

```text
SkyGraphProject/
├── src/
│   ├── main/
│   │   ├── java/it/unipi/SkyGraph/
│   │   │   ├── config/          # SecurityConfig, JwtFilter, JwtUtils, SimulationClock
│   │   │   ├── controller/      # REST controllers (Auth, User, Flight, Airport, Airline, City)
│   │   │   ├── dto/             # Request/response DTOs
│   │   │   ├── enums/           # Roles, TimeInterval, sorting enums
│   │   │   ├── exception/       # GlobalExceptionHandler
│   │   │   ├── model/           # MongoDB @Document and Neo4j @Node/@Relationship entities
│   │   │   ├── repository/      # MongoDB aggregations, custom W1 updates, Neo4j Cypher queries
│   │   │   └── service/         # Business logic, hybrid queries, async flight simulation
│   │   └── resources/
│   │       └── application.properties
│   └── test/java/it/unipi/SkyGraph/
├── data/                        # Sample datasets & FlightRadar24 simulation logs
│   ├── airports.csv
│   ├── cities.csv
│   ├── live_historic_flights.csv
│   └── logs.csv
├── database/
│   ├── mongodb/indexes.js       # MongoDB index bootstrap script
│   └── neo4j/load_datasets.cypher # Neo4j constraints, indexes & CSV import script
├── docs/
│   ├── architecture.md          # Detailed architecture, CAP, sharding & benchmarks
│   ├── api.md                   # Complete REST API reference
│   ├── mockups/                 # UI design mockups (7 screens)
│   ├── SkyGraph_Report.pdf      # Full technical project report
│   └── SkyGraph_Presentation.pdf # Final project presentation slides
├── docker-compose.yml           # Local MongoDB + Neo4j stack
├── .env.example                 # Environment variable template
├── pom.xml                      # Maven build configuration
├── mvnw / mvnw.cmd              # Maven Wrapper
└── LICENSE
```

---

## Getting Started

### Prerequisites

- **Java 17+** (JDK 17)
- **Docker & Docker Compose** (recommended for running MongoDB and Neo4j locally), or existing MongoDB 7+ and Neo4j 5+ instances

### 1. Clone the Repository

```bash
git clone https://github.com/PaoloWalsh/SkyGraphProject.git
cd SkyGraphProject
```

### 2. Configure Environment Variables

Copy the example environment file and customize credentials or URIs if needed:

```bash
cp .env.example .env
```

Key environment variables (defined in [`src/main/resources/application.properties`](src/main/resources/application.properties)):

| Variable | Default | Description |
| :--- | :--- | :--- |
| `MONGODB_URI` | `mongodb://localhost:27017/SkyGraph` | MongoDB standalone or Replica Set URI |
| `NEO4J_URI` | `bolt://localhost:7687` | Neo4j Bolt endpoint |
| `NEO4J_USERNAME` | `neo4j` | Neo4j username |
| `NEO4J_PASSWORD` | `changeme` | Neo4j password |
| `LOG_FILE` | `logs/skygraph.log` | Application log file path |

### 3. Start MongoDB & Neo4j

```bash
docker compose up -d
```

- **MongoDB** starts on `localhost:27017` and automatically applies the indexes in [`database/mongodb/indexes.js`](database/mongodb/indexes.js).
- **Neo4j** starts on `bolt://localhost:7687` (Browser UI at `http://localhost:7474`). You can initialize constraints, indexes, and graph nodes using [`database/neo4j/load_datasets.cypher`](database/neo4j/load_datasets.cypher).

> **Note on Datasets**: The full 4.77M-flight dataset (sourced from Kaggle's *2015 Flight Delays and Cancellations*, *United States Cities Database*, and FlightRadar24 API) is omitted from Git due to repository size limits. Sample CSVs and the live simulation telemetry file (`data/logs.csv`) are included in [`data/`](data/).

### 4. Run the Application

```bash
./mvnw spring-boot:run
```

On startup, `FlightSimulationManager` loads [`data/logs.csv`](data/logs.csv) and begins streaming simulated live telemetry asynchronously into MongoDB.

### 5. Explore the API (Swagger UI)

Once running, open the interactive OpenAPI documentation at:

- **Swagger UI**: `http://localhost:8080/swagger-ui.html`
- **OpenAPI JSON**: `http://localhost:8080/v3/api-docs`

To call protected endpoints, register/login via `/api/auth/register` and `/api/auth/login`, then click **Authorize** in Swagger UI and paste your JWT token.

---

## API Overview

| Domain | Base Path | Highlights |
| :--- | :--- | :--- |
| **Authentication** | `/api/auth` | User registration & JWT login |
| **Users** | `/api/users` | Paginated user search, profile retrieval, role assignment (`ADMIN`), self-deletion |
| **Flights & Routes** | `/api` | Historical search, live tracking, quickest real multi-hop itinerary, route rankings, daily delay trends, flight CRUD |
| **Airports** | `/api/airports` | Emergency landing lookup, closed-airport alternatives, hub centrality, connection/delay rankings, dual-DB airport CRUD |
| **Airlines** | `/api/airlines` | Airline delay/volume/distance rankings, route-specific rankings, comprehensive efficiency report |
| **Cities** | `/api/cities` | Most trafficked cities, hybrid city departure/arrival stats, city CRUD |

See [`docs/api.md`](docs/api.md) for the complete endpoint table, query parameters, enums, and role requirements.

---

## Documentation

- [Architecture & Database Design](docs/architecture.md) — Data models, CAP theorem analysis, consistency protocol, sharding strategy, and indexing benchmarks
- [REST API Reference](docs/api.md) — Full endpoint catalog and RBAC matrix
- [Full Technical Report (PDF)](docs/SkyGraph_Report.pdf) — Complete academic report (46 pages)
- [Presentation Slides (PDF)](docs/SkyGraph_Presentation.pdf) — Final project design presentation

---

## Authors

- **Luca Granucci**
- **Lorenzo Marranini**
- **Paolo Walsh**

---

## License

This project is licensed under the MIT License — see the [LICENSE](LICENSE) file for details.
