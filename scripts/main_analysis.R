Sys.setenv(JAVA_HOME = "C:/Program Files/Eclipse Adoptium/jdk-21.0.10.7-hotspot")
Sys.setenv(PATH = paste0(
  "C:/Program Files/Eclipse Adoptium/jdk-21.0.10.7-hotspot/bin;",
  Sys.getenv("PATH")
))
options(java.parameters = "-Xmx8G")
library(rJava)
.jinit(homedir = "C:/Program Files/Eclipse Adoptium/jdk-21.0.10.7-hotspot")

# ── CREATE NEW PROJECT DIRECTORY ──────────────────────────────────────────────
new_base <- "C:/Users/barboza-salerno.1/Downloads/ED injury/la_accessibility_matched"
dir.create(new_base, showWarnings = FALSE)

ed_path <- "C:/Users/barboza-salerno.1/Downloads/ED injury"
old_base <- "C:/Users/barboza-salerno.1/.gemini/antigravity/scratch/la_accessibility"

# ── COPY NEW YEAR-MATCHED GTFS FEEDS ─────────────────────────────────────────
file.copy(file.path(ed_path, "gtfs2021.zip"),
  file.path(new_base, "gtfs2021.zip"),
  overwrite = TRUE
)
file.copy(file.path(ed_path, "gtfs2023.zip"),
  file.path(new_base, "gtfs2023.zip"),
  overwrite = TRUE
)
file.copy(file.path(ed_path, "gtfsrail2021.zip"),
  file.path(new_base, "gtfsrail2021.zip"),
  overwrite = TRUE
)
file.copy(file.path(ed_path, "gtfsrail2023.zip"),
  file.path(new_base, "gtfsrail2023.zip"),
  overwrite = TRUE
)

# ── COPY OSM + ELEVATION + FACILITY FILES FROM OLD PROJECT ───────────────────
files_to_copy <- c(
  "la_city_clipped.osm.pbf",
  "la_elevation.tif",
  "2021-repro-health-final-list.geojson",
  "2023-repro-health-final-list.geojson",
  "abortion_facilities25.geojson"
)

for (f in files_to_copy) {
  src <- file.path(old_base, f)
  dst <- file.path(new_base, f)
  if (file.exists(src)) {
    file.copy(src, dst, overwrite = TRUE)
    cat("✅ Copied:", f, "\n")
  } else {
    cat("❌ NOT FOUND:", f, "\n")
  }
}

# ── CONFIRM EVERYTHING IS THERE ───────────────────────────────────────────────
cat("\n── Files in new directory ──\n")
print(list.files(new_base))

file.copy(
  "C:/Users/barboza-salerno.1/Downloads/ED injury/Ohio State University_gMVI_2024_tract_themes_index_2024.xlsx",
  file.path(new_base, "Ohio State University_gMVI_2024_tract_themes_index_2024.xlsx"),
  overwrite = TRUE
)
cat("✅ MVI file copied\n")
print(list.files(new_base))

###############################################################
# ==============================================================================
# LA REPRODUCTIVE HEALTH ACCESSIBILITY — YEAR-MATCHED GTFS RERUN
# Uses historically correct GTFS feeds for each study year:
#   2021 bus:  gtfs2021.zip     (service: Jun 27 – Sep 11, 2021)
#   2021 rail: gtfsrail2021.zip (service: Jun 26 – Jul 10, 2021)
#   2023 bus:  gtfs2023.zip     (service: Jun 25 – Dec 9,  2023)
#   2023 rail: gtfsrail2023.zip (service: Jun 27 – Jul 11, 2023)
#
# Departure times chosen to fall within each feed's service calendar:
#   2021 mon_pm: Monday    July 12 2021 16:00
#   2021 fri_am: Friday    July 16 2021 08:00
#   2023 mon_pm: Monday    July 10 2023 16:00
#   2023 fri_am: Friday    July 14 2023 08:00
#
# Outputs saved to: new_base/outputs/
# RDS checkpoints saved to: new_base/checkpoints/
# ==============================================================================

# ==============================================================================
# STAGE 0: INITIALIZATION
# ==============================================================================


libs <- c(
  "dplyr", "sf", "tidytransit", "tidyverse", "hexbin", "tigris", "tidycensus",
  "purrr", "r5r", "akima", "tmap", "data.table", "readxl", "patchwork",
  "stringr", "scales", "classInt", "gt", "ggridges", "ggrepel",
  "forcats", "broom", "tibble", "interp"
)
new_libs <- libs[!(libs %in% installed.packages()[, "Package"])]
if (length(new_libs)) install.packages(new_libs, repos = "https://cloud.r-project.org")
invisible(lapply(libs, library, character.only = TRUE))

sf_use_s2(FALSE)
options(tigris_use_cache = TRUE)

# ── PATHS ─────────────────────────────────────────────────────────────────────
new_base <- "C:/Users/barboza-salerno.1/Downloads/ED injury/la_accessibility_matched"
out_dir <- file.path(new_base, "outputs")
dir.create(out_dir, showWarnings = FALSE)
chk_dir <- file.path(new_base, "checkpoints")
dir.create(chk_dir, showWarnings = FALSE)
net_2021 <- file.path(new_base, "network_2021")
dir.create(net_2021, showWarnings = FALSE)
net_2023 <- file.path(new_base, "network_2023")
dir.create(net_2023, showWarnings = FALSE)

mvi_path <- file.path(
  new_base,
  "Ohio State University_gMVI_2024_tract_themes_index_2024.xlsx"
)

projected_crs <- 2229

# ── RDS CHECKPOINT PATHS ──────────────────────────────────────────────────────
rds_hex_counts <- file.path(chk_dir, "hex_grid_with_counts.rds")
rds_hex_demo <- file.path(chk_dir, "hex_grid_demographics.rds")
rds_access_2021 <- file.path(chk_dir, "accessibility_results_2021.rds")
rds_access_2023 <- file.path(chk_dir, "accessibility_results_2023.rds")
rds_ttm_2021 <- file.path(chk_dir, "ttm_results_2021.rds")
rds_ttm_2023 <- file.path(chk_dir, "ttm_results_2023.rds")

# ==============================================================================
# UTILITIES
# ==============================================================================

erase_water <- function(sf_obj, year = 2020) {
  cat("Erasing water...\n")
  sf_obj <- sf_obj %>%
    sf::st_make_valid() %>%
    sf::st_collection_extract("POLYGON")
  water <- tryCatch(
    {
      tigris::area_water("06", "037", year = year, class = "sf") %>%
        sf::st_transform(sf::st_crs(sf_obj)) %>%
        sf::st_make_valid() %>%
        sf::st_collection_extract("POLYGON") %>%
        sf::st_union()
    },
    error = function(e) NULL
  )
  if (is.null(water) || any(sf::st_is_empty(water))) {
    return(sf_obj)
  }
  sf::st_difference(sf_obj, water) %>%
    sf::st_make_valid() %>%
    sf::st_collection_extract("POLYGON") %>%
    {
      .[!sf::st_is_empty(.), , drop = FALSE]
    }
}

normalize_tract11 <- function(x) {
  x <- stringr::str_replace_all(as.character(x), "[^0-9]", "")
  x <- ifelse(nchar(x) >= 11, substr(x, 1, 11), x)
  stringr::str_pad(x, 11, "left", "0")
}

make_destinations <- function(provider_sf) {
  provider_sf <- sf::st_make_valid(sf::st_transform(provider_sf, 4326))
  coords <- sf::st_coordinates(provider_sf)
  data.frame(
    id = as.character(seq_len(nrow(provider_sf))),
    lon = coords[, 1], lat = coords[, 2], opportunity = 1
  )
}

make_origins <- function(hex_sf) {
  hex_sf <- sf::st_make_valid(sf::st_transform(hex_sf, 4326))
  cent <- sf::st_centroid(hex_sf)
  coords <- sf::st_coordinates(cent)
  data.frame(
    id = as.character(hex_sf$id),
    lon = coords[, 1], lat = coords[, 2]
  )
}

# ==============================================================================
# STAGE 1: STUDY AREA BOUNDARY
# ==============================================================================
cat("\n--- STAGE 1: BOUNDARY ---\n")

la_bounds <- tigris::places(state = "CA", cb = TRUE, year = 2020) %>%
  dplyr::filter(NAME == "Los Angeles") %>%
  sf::st_transform(4326) %>%
  sf::st_make_valid()

# ==============================================================================
# STAGE 2: BUILD TWO SEPARATE NETWORK DIRECTORIES
# One for 2021 GTFS, one for 2023 GTFS
# ==============================================================================
cat("\n--- STAGE 2: NETWORK DIRECTORIES ---\n")

osm_pbf <- file.path(new_base, "la_city_clipped.osm.pbf")
elev_file <- file.path(new_base, "la_elevation.tif")

setup_network_dir <- function(net_dir, bus_gtfs, rail_gtfs) {
  file.copy(osm_pbf, file.path(net_dir, basename(osm_pbf)), overwrite = TRUE)
  if (file.exists(elev_file)) {
    file.copy(elev_file, file.path(net_dir, basename(elev_file)), overwrite = TRUE)
  }
  file.copy(bus_gtfs, file.path(net_dir, "la_bus_gtfs.zip"), overwrite = TRUE)
  file.copy(rail_gtfs, file.path(net_dir, "la_rail_gtfs.zip"), overwrite = TRUE)
  cat("✅ Network dir ready:", net_dir, "\n")
}

setup_network_dir(
  net_2021,
  file.path(new_base, "gtfs2021.zip"),
  file.path(new_base, "gtfsrail2021.zip")
)

setup_network_dir(
  net_2023,
  file.path(new_base, "gtfs2023.zip"),
  file.path(new_base, "gtfsrail2023.zip")
)

# ==============================================================================
# STAGE 3: LOAD FACILITIES
# ==============================================================================
cat("\n--- STAGE 3: FACILITIES ---\n")

load_and_clip <- function(file_path) {
  sf::st_read(file_path, quiet = TRUE) %>%
    sf::st_transform(4326) %>%
    sf::st_make_valid() %>%
    sf::st_intersection(la_bounds) %>%
    sf::st_make_valid() %>%
    sf::st_collection_extract("POINT")
}

providers_2021_sf <- load_and_clip(file.path(new_base, "2021-repro-health-final-list.geojson"))
providers_2023_sf <- load_and_clip(file.path(new_base, "2023-repro-health-final-list.geojson"))
providers_2025_sf <- load_and_clip(file.path(new_base, "abortion_facilities25.geojson"))

cat(
  "Providers — 2021:", nrow(providers_2021_sf),
  "| 2023:", nrow(providers_2023_sf),
  "| 2025:", nrow(providers_2025_sf), "\n"
)

# ==============================================================================
# STAGE 4: HEX GRID
# ==============================================================================
cat("\n--- STAGE 4: HEX GRID ---\n")

if (file.exists(rds_hex_counts)) {
  cat("✓ CHECKPOINT: Loading hex grid\n")
  hex_grid <- readRDS(rds_hex_counts)
} else {
  hex_grid <- sf::st_make_grid(
    sf::st_transform(la_bounds, projected_crs),
    cellsize = 3280.84, square = FALSE
  ) %>%
    sf::st_as_sf() %>%
    dplyr::mutate(id = as.character(dplyr::row_number())) %>%
    sf::st_intersection(sf::st_transform(la_bounds, projected_crs)) %>%
    sf::st_make_valid() %>%
    sf::st_collection_extract("POLYGON") %>%
    erase_water(year = 2020) %>%
    sf::st_make_valid()

  hex_wgs84 <- sf::st_transform(hex_grid, 4326)
  hex_grid$providers_2021 <- lengths(sf::st_intersects(hex_wgs84, providers_2021_sf))
  hex_grid$providers_2023 <- lengths(sf::st_intersects(hex_wgs84, providers_2023_sf))
  hex_grid$providers_2025 <- lengths(sf::st_intersects(hex_wgs84, providers_2025_sf))
  hex_grid$change_21_23 <- hex_grid$providers_2023 - hex_grid$providers_2021

  saveRDS(hex_grid, rds_hex_counts)
  cat("✓ Saved hex grid checkpoint\n")
}

origins <- make_origins(hex_grid) %>% data.table::as.data.table()
cat("Origins:", nrow(origins), "\n")

# ==============================================================================
# STAGE 5: DEMOGRAPHICS & MVI
# ==============================================================================
cat("\n--- STAGE 5: DEMOGRAPHICS ---\n")

if (file.exists(rds_hex_demo)) {
  cat("✓ CHECKPOINT: Loading demographics\n")
  hex_grid <- readRDS(rds_hex_demo)
} else {
  acs_data <- tidycensus::get_acs(
    geography = "block group",
    variables = c(
      total_pop = "B01001_001", white = "B03002_003",
      black = "B03002_004", hispanic = "B03002_012",
      women = "B01001_026", pov_under50 = "C17002_002",
      pov_50_99 = "C17002_003", pov_denom = "C17002_001",
      no_car_one = "B25044_003", no_car_two = "B25044_010",
      car_total = "B25044_001"
    ),
    state = "CA", county = "Los Angeles", year = 2020,
    geometry = TRUE, output = "wide"
  ) %>%
    sf::st_transform(projected_crs) %>%
    sf::st_make_valid() %>%
    sf::st_intersection(sf::st_transform(la_bounds, projected_crs)) %>%
    sf::st_make_valid() %>%
    sf::st_collection_extract("POLYGON") %>%
    dplyr::mutate(
      bg_geoid = as.character(GEOID),
      area_bg = as.numeric(sf::st_area(.))
    )

  intersections <- sf::st_intersection(
    sf::st_make_valid(hex_grid %>% dplyr::select(id)),
    sf::st_make_valid(acs_data %>%
      dplyr::select(
        bg_geoid, area_bg,
        dplyr::matches("E$"), geometry
      ))
  ) %>%
    sf::st_make_valid() %>%
    sf::st_collection_extract("POLYGON") %>%
    dplyr::mutate(
      area_int     = as.numeric(sf::st_area(.)),
      prop         = pmin(area_int / area_bg, 1),
      num_black    = prop * blackE,
      num_white    = prop * whiteE,
      num_hispanic = prop * hispanicE,
      num_women    = prop * womenE,
      total_pop    = prop * total_popE,
      num_pov      = prop * (pov_under50E + pov_50_99E),
      denom_pov    = prop * pov_denomE,
      num_no_car   = prop * (no_car_oneE + no_car_twoE),
      denom_no_car = prop * car_totalE
    )

  hex_agg <- intersections %>%
    sf::st_drop_geometry() %>%
    dplyr::group_by(id) %>%
    dplyr::summarise(
      num_black = sum(num_black, na.rm = TRUE),
      num_white = sum(num_white, na.rm = TRUE),
      num_hispanic = sum(num_hispanic, na.rm = TRUE),
      num_women = sum(num_women, na.rm = TRUE),
      total_pop = sum(total_pop, na.rm = TRUE),
      num_pov = sum(num_pov, na.rm = TRUE),
      denom_pov = sum(denom_pov, na.rm = TRUE),
      num_no_car = sum(num_no_car, na.rm = TRUE),
      denom_no_car = sum(denom_no_car, na.rm = TRUE),
      tract_id_raw = bg_geoid[which.max(area_int)],
      .groups = "drop"
    ) %>%
    dplyr::mutate(tract_id = normalize_tract11(tract_id_raw))

  hex_grid <- hex_grid %>%
    dplyr::left_join(hex_agg, by = "id") %>%
    dplyr::mutate(
      black_pct    = dplyr::if_else(total_pop > 0, 100 * num_black / total_pop, 0),
      white_pct    = dplyr::if_else(total_pop > 0, 100 * num_white / total_pop, 0),
      hispanic_pct = dplyr::if_else(total_pop > 0, 100 * num_hispanic / total_pop, 0),
      poverty_pct  = dplyr::if_else(denom_pov > 0, 100 * num_pov / denom_pov, 0),
      no_car_pct   = dplyr::if_else(denom_no_car > 0, 100 * num_no_car / denom_no_car, 0),
      area_km2     = as.numeric(sf::st_area(.)) / 1e6
    )

  if (file.exists(mvi_path)) {
    mvi_data <- readxl::read_excel(mvi_path) %>%
      dplyr::rename(tract_id = tractFIPS) %>%
      dplyr::mutate(tract_id = normalize_tract11(tract_id))
    hex_grid <- hex_grid %>% dplyr::left_join(mvi_data, by = "tract_id")
    cat("✓ MVI joined\n")
  }

  saveRDS(hex_grid, rds_hex_demo)
  cat("✓ Saved demographics checkpoint\n")
}

# ==============================================================================
# STAGE 6: ROUTING FUNCTION
# Initialises r5r for a given network dir, runs accessibility + TTM,
# saves checkpoints, stops r5r, returns results
# ==============================================================================

run_routing_for_year <- function(net_dir, providers_sf, yr_label,
                                 rds_access, rds_ttm,
                                 mon_pm_datetime, fri_am_datetime) {
  # ── ACCESSIBILITY ────────────────────────────────────────────────────────────
  if (file.exists(rds_access)) {
    cat("✓ CHECKPOINT: Loading accessibility", yr_label, "\n")
    acc_wide <- readRDS(rds_access)
  } else {
    cat("\n▶ Initialising r5r for", yr_label, "...\n")
    r5r_core <- r5r::setup_r5(net_dir, verbose = FALSE, overwrite = TRUE)

    dest <- make_destinations(providers_sf) %>% data.table::as.data.table()
    orig_dt <- origins

    scenarios <- list(mon_pm = mon_pm_datetime, fri_am = fri_am_datetime)
    all_acc <- list()

    for (s_name in names(scenarios)) {
      d_time <- scenarios[[s_name]]
      cat("  Accessibility:", s_name, yr_label, "\n")

      acc_transit <- r5r::accessibility(
        r5r_core,
        origins = orig_dt, destinations = dest,
        opportunities_colnames = "opportunity",
        mode = c("WALK", "TRANSIT"),
        departure_datetime = d_time,
        decay_function = "step", cutoffs = 60, progress = FALSE
      ) %>% dplyr::mutate(scenario = s_name, mode = "Transit", year = yr_label)

      acc_car <- r5r::accessibility(
        r5r_core,
        origins = orig_dt, destinations = dest,
        opportunities_colnames = "opportunity",
        mode = "CAR",
        departure_datetime = d_time,
        decay_function = "step", cutoffs = 30, progress = FALSE
      ) %>% dplyr::mutate(scenario = s_name, mode = "Driving", year = yr_label)

      all_acc[[s_name]] <- dplyr::bind_rows(acc_transit, acc_car)
    }

    acc_wide <- dplyr::bind_rows(all_acc) %>%
      tidyr::pivot_wider(
        id_cols     = id,
        names_from  = c(mode, scenario, year),
        values_from = accessibility,
        names_glue  = "{mode}_{scenario}_{year}_access"
      )

    saveRDS(acc_wide, rds_access)
    cat("✓ Saved accessibility checkpoint:", yr_label, "\n")

    # ── TTM ──────────────────────────────────────────────────────────────────
    cat("  TTM:", yr_label, "\n")
    ttm_list <- list()

    for (s_name in names(scenarios)) {
      d_time <- scenarios[[s_name]]

      ttm_transit <- r5r::travel_time_matrix(
        r5r_core,
        origins = orig_dt, destinations = dest,
        mode = c("WALK", "TRANSIT"),
        departure_datetime = d_time,
        max_trip_duration = 120, progress = FALSE
      ) %>%
        dplyr::group_by(from_id) %>%
        dplyr::summarise(
          !!paste0("transit_min_", s_name, "_p", yr_label) :=
            min(travel_time_p50, na.rm = TRUE),
          .groups = "drop"
        )

      ttm_car <- r5r::travel_time_matrix(
        r5r_core,
        origins = orig_dt, destinations = dest,
        mode = "CAR",
        departure_datetime = d_time,
        max_trip_duration = 60, progress = FALSE
      ) %>%
        dplyr::group_by(from_id) %>%
        dplyr::summarise(
          !!paste0("car_min_", s_name, "_p", yr_label) :=
            min(travel_time_p50, na.rm = TRUE),
          .groups = "drop"
        )

      ttm_list[[paste0("transit_", s_name)]] <- ttm_transit
      ttm_list[[paste0("car_", s_name)]] <- ttm_car
    }

    ttm_wide <- purrr::reduce(ttm_list, dplyr::left_join, by = "from_id")
    saveRDS(ttm_wide, rds_ttm)
    cat("✓ Saved TTM checkpoint:", yr_label, "\n")

    r5r::stop_r5(r5r_core)
    rJava::.jgc()
    cat("✓ r5r stopped for", yr_label, "\n")
  }

  # Load TTM if checkpoint exists but we skipped routing above
  ttm_wide <- if (file.exists(rds_ttm)) readRDS(rds_ttm) else NULL

  list(acc_wide = acc_wide, ttm_wide = ttm_wide)
}
