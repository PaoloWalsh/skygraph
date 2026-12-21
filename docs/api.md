# SkyGraph — REST API Reference

Interactive OpenAPI 3.1 documentation is served automatically when the application is running:

- **Swagger UI**: `http://localhost:8080/swagger-ui.html`
- **OpenAPI Spec**: `http://localhost:8080/v3/api-docs`

---

## Authentication & Role Hierarchy

SkyGraph uses stateless **JWT Bearer authentication** (`Authorization: Bearer <token>`). Tokens expire after **2 hours**.

Spring Security enforces the following **Role Hierarchy**:

```text
ROLE_ADMIN
 ├── ROLE_TRAFFIC_CONTROLLER ──▶ ROLE_REGISTERED_USER
 └── ROLE_AIRLINE_REPRESENTATIVE ──▶ ROLE_REGISTERED_USER
```

---

## Common Enum Parameters

| Enum | Accepted Values |
| :--- | :--- |
| `TimeInterval` (`range`) | `LAST_DAY`, `LAST_WEEK` (default), `LAST_MONTH`, `LAST_YEAR` |
| `AirlineSort` | `DELAY`, `FLIGHTS`, `TOT_DISTANCE`, `AVG_DISTANCE` |
| `AirlineRouteSort` | `DELAY`, `FLIGHTS` |
| `AirportSort` | `DELAY` |
| `RouteSort` | `FREQUENT`, `CANCELLED`, `DIVERTED` |
| `Role` | `REGISTERED_USER`, `TRAFFIC_CONTROLLER`, `AIRLINE_REPRESENTATIVE`, `ADMIN` |

---

## Endpoints

### 1. Authentication (`/api/auth`)

| Method | Endpoint | Access | Description |
| :--- | :--- | :--- | :--- |
| `POST` | `/api/auth/register` | Public | Register a new account (`REGISTERED_USER`) |
| `POST` | `/api/auth/login` | Public | Authenticate with email & password; returns a signed JWT |

---

### 2. Users (`/api/users`)

| Method | Endpoint | Access | Query / Path Parameters | Description |
| :--- | :--- | :--- | :--- | :--- |
| `GET` | `/api/users` | `ADMIN` | `username` (optional), `page` (0), `size` (10, max 100) | Search users with pagination |
| `GET` | `/api/users/{userId}` | Authenticated | `userId` | Retrieve user profile (excluding password) |
| `PUT` | `/api/users/assign-role` | `ADMIN` | `email`, `roleName` | Promote or demote a user's role |
| `DELETE` | `/api/users/me` | Authenticated | — | Delete the authenticated user's own account |

---

### 3. Flights & Routes (`/api`)

| Method | Endpoint | Access | Query / Path Parameters | Description |
| :--- | :--- | :--- | :--- | :--- |
| `GET` | `/api/flights/search` | Authenticated* | `origin`, `destination`, `date` (`YYYY-MM-DD`) | Search scheduled/historical flights by route and date |
| `GET` | `/api/flights/live` | Authenticated* | `page` (0), `size` (20) | Retrieve paginated currently active flights with live telemetry |
| `GET` | `/api/routes/rankings` | `AIRLINE_REPRESENTATIVE` | `sort` (`RouteSort`), `range` (`LAST_WEEK`), `limit` (10) | Rank routes by frequency, cancellations, or diversions |
| `GET` | `/api/routes/stats/daily-delay` | `AIRLINE_REPRESENTATIVE` | `range` (`LAST_WEEK`) | Average flight delay grouped by day of the week |
| `GET` | `/api/routes/quickest-real` | `AIRLINE_REPRESENTATIVE` | `origin`, `dest`, `date` (`YYYY-MM-DD`), `maxHops` (2) | Hybrid Neo4j + MongoDB quickest real itinerary (45-min min layover) |
| `POST` | `/api/flights` | `ADMIN` | Body: `FlightCreateDTO` | Create a flight in MongoDB and upsert its `ROUTE` in Neo4j |
| `PUT` | `/api/{flightKey}` | `ADMIN` | `flightKey`, Body: `FlightCreateDTO` | Update an existing flight and synchronize Neo4j `ROUTE` stats |
| `DELETE` | `/api/flights/{id}` | `ADMIN` | `id` (`flightKey`) | Delete a flight and decrement/remove its Neo4j `ROUTE` |

*\*Note: In `SecurityConfig`, `/flights/search` and `/flights/live` are configured as public matchers, while `FlightController` maps them under `/api/flights/*`.*

---

### 4. Airports (`/api/airports`)

| Method | Endpoint | Access | Query / Path Parameters | Description |
| :--- | :--- | :--- | :--- | :--- |
| `GET` | `/api/airports/rankings/connections` | `TRAFFIC_CONTROLLER` | `limit` (10) | Rank airports by total number of outgoing routes (Neo4j) |
| `GET` | `/api/airports/emergency` | `TRAFFIC_CONTROLLER` | `flightKey` | Find the 5 nearest emergency landing airports for a live flight (MongoDB `$geoNear`) |
| `GET` | `/api/airports/{iata}/alternative` | `TRAFFIC_CONTROLLER` | `iata` | Find top 5 alternative airports within 200 km for a closed airport (Neo4j) |
| `GET` | `/api/airports/rankings/hubs` | `AIRLINE_REPRESENTATIVE` | `limit` (10) | Rank top airport hubs by weighted 2-hop centrality score (Neo4j) |
| `GET` | `/api/airports/rankings` | `AIRLINE_REPRESENTATIVE` | `sort` (`AirportSort`), `range` (`LAST_WEEK`), `limit` (10) | Rank airports by average departure delay (MongoDB) |
| `GET` | `/api/airports` | `ADMIN` | `page` (0), `size` (20) | List all airports with pagination |
| `GET` | `/api/airports/{iata}` | Authenticated | `iata` | Retrieve airport details by IATA code |
| `POST` | `/api/airports/` | `ADMIN` | Body: `AirportUpdateDTO` | Create an airport in Neo4j (linked to `City`) and MongoDB |
| `PUT` | `/api/airports/{iataCode}` | `ADMIN` | `iataCode`, Body: `AirportUpdateDTO` | Update an airport synchronously across Neo4j and MongoDB |
| `DELETE` | `/api/airports/{iata}` | `ADMIN` | `iata` | Delete an airport from Neo4j and MongoDB |

---

### 5. Airlines (`/api/airlines`)

All endpoints under `/api/airlines/**` require `TRAFFIC_CONTROLLER` (or `ADMIN`).

| Method | Endpoint | Query / Path Parameters | Description |
| :--- | :--- | :--- | :--- |
| `GET` | `/api/airlines/rankings` | `sort` (`AirlineSort`), `range` (`LAST_WEEK`), `limit` (10) | Rank airlines by average delay, flight count, total distance, or average route distance |
| `GET` | `/api/airlines/rankings/by-route` | `originIata`, `destIata`, `sort` (`AirlineRouteSort`), `range` (`LAST_WEEK`), `limit` (10) | Rank airlines on a specific route by average delay or flight count |
| `GET` | `/api/airlines/{airlineIata}/report` | `airlineIata`, `range` (`LAST_WEEK`) | Generate an aggregated performance report (total/avg km, flights, avg delay, km/min efficiency) |

---

### 6. Cities (`/api/cities`)

All endpoints under `/api/cities/**` require `AIRLINE_REPRESENTATIVE` (or `ADMIN`).

| Method | Endpoint | Query / Path Parameters | Description |
| :--- | :--- | :--- | :--- |
| `GET` | `/api/cities/rankings/traffic` | `limit` (10) | Rank cities by total air traffic volume (Neo4j) |
| `GET` | `/api/cities/{city}/stats` | `city`, `range` (`LAST_WEEK`) | Hybrid Neo4j + MongoDB total flights, departures, arrivals, and airport count |
| `GET` | `/api/cities` | `page` (0), `size` (20) | List all cities with pagination |
| `GET` | `/api/cities/{cityState}` | `cityState` | Retrieve a city by its `city_state` identifier |
| `POST` | `/api/cities` | Body: `City` | Create or update a city node in Neo4j |
| `DELETE` | `/api/cities/{cityState}` | `cityState` | Delete a city node from Neo4j |
