# LA Reproductive Health Accessibility

A spatial analysis of reproductive health facility accessibility in Los Angeles, CA, using multimodal routing (transit and driving) and historical transit data.

## Overview

This project evaluates the accessibility of reproductive health facilities in Los Angeles using the `r5r` routing engine and historical GTFS (General Transit Feed Specification) data. It analyzes temporal changes (2021 vs. 2023) and spatial disparities across demographic groups.

### Key Features
- **Multimodal Routing**: Compares travel times via personal vehicle and public transit.
- **Year-Matched GTFS**: Uses historically accurate transit schedules for study years (2021, 2023).
- **Spatial Disparity Analysis**: Integrates ACS (American Community Survey) data to assess access by race, ethnicity, and socioeconomic status.
- **High-Fidelity Visualizations**: JAMA-style cumulative population percentage plots and high-resolution spatial maps.

## Prerequisites

- **R (>= 4.0.0)**
- **Java JDK (>= 21)** (Required for `r5r`)
- **R Libraries**: `r5r`, `sf`, `tidyverse`, `tidytransit`, `tigris`, `tidycensus`, `tmap`, `patchwork`, `interp`, `rJava`.

## Project Structure

```text
la-repro-accessibility/
├── scripts/
│   └── main_analysis.R    # Primary analysis workflow (Year-matched GTFS rerun)
├── data/                  # Placeholder for input data (OSM, GTFS, GeoJSONs)
├── outputs/               # Directory for generated maps and tables
├── DESCRIPTION            # Metadata and dependencies
├── .gitignore             # Files excluded from version control
└── README.md              # Project documentation
```

## Data Requirements

To run the analysis, you will need to place the following in the `data/` or project directory:
- **OSM Data**: `la_city_clipped.osm.pbf`
- **Elevation**: `la_elevation.tif`
- **GTFS Feeds**: Historical bus and rail feeds for 2021 and 2023.
- **Facilities**: GeoJSON lists of reproductive health facilities for study years.
- **MVI Index**: `Ohio State University_gMVI_2024_tract_themes_index_2024.xlsx`

## Usage

1. Clone the repository.
2. Ensure Java JDK 21 is installed and accessible.
3. Open `scripts/main_analysis.R` and adjust the `base_path` if necessary.
4. Run the script to generate analysis checkpoints, outputs, and visualizations.

## License

This project is licensed under the MIT License.
