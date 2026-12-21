package it.unipi.SkyGraph.model;

import lombok.Data;
import lombok.NoArgsConstructor;
import lombok.AllArgsConstructor;
import org.springframework.data.neo4j.core.schema.Id;
import org.springframework.data.neo4j.core.schema.Node;
import org.springframework.data.neo4j.core.schema.Property;

@Node("City")
@Data
@NoArgsConstructor
@AllArgsConstructor
public class City {

    @Id
    @Property("city_state")
    private String cityState;

    @Property("name")
    private String name;

    @Property("state_id")
    private String stateId;

    @Property("population")
    private Integer population;

    @Property("density")
    private Double density;

    @Property("timezone")
    private String timezone;

}