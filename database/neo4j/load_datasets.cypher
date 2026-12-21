// Constraints and Indexes for SkyGraph Neo4j Graph Database
CREATE CONSTRAINT city_state_unique IF NOT EXISTS
FOR (c:City) REQUIRE c.city_state IS UNIQUE;

CREATE CONSTRAINT airport_iata_unique IF NOT EXISTS
FOR (a:Airport) REQUIRE a.iata_code IS UNIQUE;

CREATE INDEX city_name_index IF NOT EXISTS
FOR (c:City) ON (c.name);

// Load City nodes
LOAD CSV WITH HEADERS FROM 'file:///neo4j_cities.csv' AS row
WITH row WHERE row.city_state IS NOT NULL
MERGE (c:City {city_state: row.city_state})
SET
    c.name = row.city,
    c.state_id = row.state_id,
    c.state_name = row.state_name,
    c.population = toInteger(row.population),
    c.density = toFloat(row.density),
    c.timezone = row.timezone,
    c.country = row.country;

// Load Airport nodes and connect each Airport to its City via LOCATED_IN
LOAD CSV WITH HEADERS FROM 'file:///neo4j_airports.csv' AS row
WITH row WHERE row.iata_code IS NOT NULL
MERGE (a:Airport {iata_code: row.iata_code})
SET
    a.name = row.airport,
    a.latitude = toFloat(row.latitude),
    a.longitude = toFloat(row.longitude)
WITH a, row
MATCH (c:City {city_state: row.city_state})
MERGE (a)-[:LOCATED_IN]->(c);
