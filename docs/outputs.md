# Outputs

This page lists the files that each command writes and their columns. Power is in MW, energy in MWh, heat rates are in
MMBtu/MWh, and latitude and longitude in degrees, unless a column's name says otherwise. A `pool` is one of GenX's zones
in New York, and a `zone` one of NYISO's.

ACORN's [inputs page](https://acorn-model.github.io/ACORN.jl/stable/inputs/) says how ACORN uses each table.

## config/gen

`build` writes these tables to the run's `config/gen/`. ACORN reads the first group. The second group is for you, and
for the package that makes the weather series.

### Tables that ACORN reads

**`thermal_config.csv`**, one row per gas or biomass unit:

| Column | Holds |
|---|---|
| `Name`, `PTID` | the unit's name, and NYISO's number for it. A copied unit is `<Name>_DUP_<n>` |
| `zone`, `bus_id` | NYISO zone and ACORN bus |
| `UnitType`, `FuelType` | such as `Combined Cycle` and `Natural Gas` |
| `Latitude`, `Longitude` | the plant's coordinates |
| `Pmax`, `Pmin` | capacity and lowest output |
| `maxRampAgc`, `maxRamp10`, `maxRamp30`, `maxRamp60` | how far the output can change in 1, 10, 30 and 60 minutes |
| `HeatRateLM_1`, `HeatRateLM_0` | the straight line fitted to the unit's fuel use: `HeatRateLM_1` × output + `HeatRateLM_0`, in MMBtu/h |
| `heat_rate` | the slope `HeatRateLM_1`. ACORN doesn't read it |
| `COST_1` | for a biomass unit, its cost in $/MWh. For a gas unit, `heat_rate` times the mean gas price (or `heat_rate` alone without `--fuel-prices`). ACORN reads it only for biomass units |
| `summer_mw`, `winter_mw` | summer and winter ratings |

The other columns (`HeatRateLM_R2`, `HeatRateQM_...`, `useQM`, `fid`, `HubDist`, `starttime`) are copied from the
source of the existing units.

A biomass unit is named `Biomass_<bus>` and has its bus's coordinates. Its heat rate is an assumption, its `PTID` is
-1, and it has no data in these other columns.

**`nuclear_config.csv`**, one row per nuclear unit: `Name`, `bus_id`, `zone`, `Pmax`, `Pmin`, `maxRampAgc`, `maxRamp10`
and `maxRamp30`, and:

| Column | Holds |
|---|---|
| `COST_1` | marginal cost, $/MWh |
| `floor_practice`, `floor_engineering` | lowest output, as a fraction of available capacity |
| `summer_mw`, `winter_mw` | summer and winter ratings |

The remaining columns, from `PG` to `APF`, are copied from ACORN's table of the existing units.

**`hydrogen_config.csv`**, one row per bus: `name`, `bus_id`, `zone`, `type`, `pmax`, `pmin`, `hydrogen_heat_rate`,
`hydrogen_fuel_price` ($/MMBtu), `summer_mw` and `winter_mw`.

**`storage_config.csv`**, one row per storage technology and bus: `Name`, `bus_id`, `zone`, `EndCap` (power),
`EndEnergyCap` (energy), `latitude` and `longitude`.

**`pumped_config.csv`**, one row per plant: `name`, `bus_id`, `zone`, `power_mw` and `energy_mwh`.

**`wind_config.csv`**, **`solar_upv_config.csv`** (utility solar) and **`solar_dpv_config.csv`** (distributed solar),
one row per unit: `Name`, `bus_id`, `zone`, `latitude`, `longitude` and `Pmax`.

**`hydro_config.csv`**, one row per plant, with the columns of the reference run's table: `plant`, `latitude`,
`longitude`, `zone`, `bus_id`, `Name`, `Pmax` and `is_small`.

**`rating_temperatures.csv`**, one row per zone or region: `region`, `summer_c` and `winter_c`, the temperatures in °C
at which the summer and winter ratings hold.

### Tables for you to check

**`sites.csv`**, one row per unit that needs an hourly series (wind, solar and hydro):

| Column | Holds |
|---|---|
| `Name`, `config` | the unit, and the table it is in |
| `cls` | the kind of resource, such as `onshore_wind_new` |
| `resource` | the GenX resource, for wind and utility solar |
| `pool`, `zone`, `bus_id` | where it is |
| `latitude`, `longitude` | where to take the weather from |
| `Pmax` | capacity |
| `source` | how it was placed: `cpa` (from GenX's sites), `lease` (offshore lease site), `reference` (like the reference run's units), `even` (evenly over the pool's buses), `bus load` (by load), `bus` (at the zone's bus with the most load) or `reference plant` (a hydro plant) |
| `cpas`, `max_km` | for `cpa`: the number of sites, and the largest distance from a site to the bus, km |

**`capacity_check.csv`**, one row per pool and kind of resource: `pool`, `group`, `genx_mw`, `written_mw`,
`difference_mw` and `note`, which says why a kind was left out.

**`thermal_config_matching.csv`**, one row per pool:

| Column | Holds |
|---|---|
| `existing_mw`, `target_mw`, `kept_mw` | the existing gas capacity, GenX's, and that of the new run |
| `error_mw` | `kept_mw` minus `target_mw` |
| `units_existing`, `units_retired`, `units_duplicated` | numbers of units |
| `no_units_to_duplicate` | `True` if GenX has gas in a pool without gas units |
| `kept_mw_by_zone` | the kept capacity in each NYISO zone |

**`thermal_config_retired.csv`**, one row per retired gas unit: `Name`, `PTID`, `zone`, `bus_id`, `Pmax`, `heat_rate`,
`in_service` (date) and `COST_1`.

**`nuclear_report.csv`**, one row per pool with existing nuclear: `pool`, `genx_existing_mw`, `fleet_mw`, `kept_mw` and
the names of the `retired` units.

**`nuclear_drawn_units.csv`**, with `--nuclear-units sampled`, one row per new nuclear unit: `pool`, `Name`, `bus_id`,
`Pmax`, and the reactor its size came from (`plant`, `unit` and `unit_mw`).

**`hydrogen_report.csv`**, one row per pool and hydrogen technology: `pool`, `technology`, `hydrogen_mw`, `sited_at`
(how it was placed and matched), and the matched gas units (`plants`, `plant_mw` and `plant_heat_rate`).

## config/grid

`build --transmission` writes:

- **`interfaceflow_limits.csv`**: `index`, `rating_lb`, `rating_ub` and `zones`. The limits hold in the direction that
  `zones` names (`rating_ub`) and the opposite one (`rating_lb`, negative). An absolute value of 9,999 means no limit.
- **`external_interconnects.csv`**: the reference run's table, with `if_min_mw` (exports, negative) and `if_max_mw`
  (imports) widened by GenX's new lines.
- **`interfaceflow_mapping.csv`**: a copy of the reference run's table, which defines the interfaces.
- **`transmission_expansion.csv`**: one row for each new line and each limit it concerns. The columns are `line` and
  `genx_line` (its number and name in GenX), `new_mw`, `table` (`interface`, `interconnect` or `none`), `target` (the
  interface or tie), `change_mw` (the change in the upper limit) and `note`.

## config/neighbors

`neighbors` writes six tables. Each has a `region` column, except `monthly_factors.csv` with `--growth ny`.

| File | One row per | Columns |
|---|---|---|
| `loads.csv` | bus | `region`, `bus_id`, `share` (of the region's load) |
| `monthly_factors.csv` | month, or region and month | `month` and `factor`; `region` with `--growth efs` and `genx`; `add_mw` with `--additive-growth` |
| `thermal_config.csv` | thermal unit | those of `config/gen/thermal_config.csv`, and `region`, `fuel_price_column`, `floor_practice`, `floor_engineering` |
| `renewable_config.csv` | wind or solar unit | `Name`, `bus_id`, `zone`, `latitude`, `longitude`, `Pmax`, `region`, `kind` (`wind` or `solar`), `technology` |
| `hydro_config.csv` | hydro unit | those of `config/gen/hydro_config.csv`, and `region` |
| `storage_config.csv` | storage unit | those of `config/gen/storage_config.csv`, and `region` |

In `thermal_config.csv`, a gas or coal unit names a column of ACORN's fuel price file in `fuel_price_column`. Other
units leave it empty and cost `COST_1` $/MWh. A table without units has one empty line and no header.

## Hourly series

`series` writes to its `--out-dir`:

- **`wind_<year>.csv`** and **`solar_<year>.csv`**: the first column is the time, and each other column is a unit's
  output as a fraction of its capacity. Each has 8,760 rows, with the dates of 2019 and times in UTC, like all of
  ACORN's series.
- **`borrowed_series.csv`**: one row per unit, with `Name`, `file` (`wind` or `solar`), `config`, `borrowed` (the
  reference unit whose series it has) and `km` (the distance to that unit).
- links to the other files of the series folder.

`ties` writes three files, with the year or `--label` in their names:

- **`tie_limits_<label>.csv`**: `datetime`, then `<tie>_import` and `<tie>_export` for each tie, in MW.
- **`genx_day_map_<label>.csv`**, one row per day of the year:

| Column | Holds |
|---|---|
| `local_date`, `season` | the day, as month and day, and its season (`DJF`, `MAM`, `JJA` or `SON`) |
| `genx_rep`, `genx_date` | the GenX day chosen: its number and its date |
| `days_apart` | calendar days between the two |
| `rms_distance` | how much the two days' hourly loads differ: the root mean square of the difference, as a fraction of the peak |
| `peak_norm`, `genx_peak_norm` | each day's highest load, as a fraction of the peak |

- **`tie_limits_<label>_summary.csv`**, one row per tie:

| Column | Holds |
|---|---|
| `source`, `area`, `bus`, `zone` | the tie's name in ACORN, the neighbor, and where it connects |
| `import_mw`, `export_mw` | its limits in the run's `external_interconnects.csv` |
| `import_cap_mean`, `import_cap_max`, `hours_import_cap_0` | the mean and highest hourly import limit, and the hours with a limit of 0 |
| `export_cap_mean`, `export_cap_max`, `hours_export_cap_0` | the same for exports |

## The Gold Book table

`goldbook` writes one row per generating unit: `zone`, `PTID`, `goldbook_name` and `in_service` (date).
