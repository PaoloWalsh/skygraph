// MongoDB Index Initialization Script for SkyGraph
// Executed automatically by docker-compose on first startup, or manually via:
//   mongosh SkyGraph database/mongodb/indexes.js

db = db.getSiblingDB("SkyGraph");

// Flights collection indexes
// 1. Temporal range queries (reduces full-collection scan on 4.7M+ docs from ~49s to ~618ms)
db.flights.createIndex(
  { "flight_info.schedule.departure_datetime": 1 },
  { name: "idx_flights_departure_datetime" }
);

// 2. Unique flight_key for O(1) lookups and data integrity
db.flights.createIndex(
  { "flight_info.flight_key": 1 },
  { unique: true, name: "idx_flights_flight_key_unique" }
);

// Airports collection indexes
// 3. 2dsphere geospatial index for $geoNear emergency landing queries
db.airports.createIndex(
  { location: "2dsphere" },
  { name: "idx_airports_location_2dsphere" }
);

// Users collection indexes
db.users.createIndex(
  { username: 1 },
  { unique: true, name: "idx_users_username_unique" }
);

db.users.createIndex(
  { email: 1 },
  { unique: true, name: "idx_users_email_unique" }
);
