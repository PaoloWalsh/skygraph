package it.unipi.SkyGraph.dto;

import lombok.AllArgsConstructor;
import lombok.Data;
import lombok.NoArgsConstructor;

@Data
@AllArgsConstructor
@NoArgsConstructor
public class AirlineReportDTO {
    private String airlineIata;
    private double totalKm;       // Total distance flown (km)
    private double avgKm;         // Average distance per flight (km)
    private double avgDelay;      // Average delay (minutes)
    private double efficiency;    // Commercial speed efficiency (km/min)
    private long totalFlights;    // Total number of flights
}
