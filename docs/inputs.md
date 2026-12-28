# Inputs

GenXTools reads three things: a GenX solution, an existing ACORN run, and its own reference tables. This page lists the
main files and their columns. [Commands](commands.md) covers the files that single options take.

## GenX's files and ACORN's tables

| GenX file | ACORN table | Command |
|---|---|---|
| `results/capacity.csv`, New York's zones | the tables of `config/gen/` | `build`, `gas` |
| `resources/Thermal.csv`, `system/Fuels_data.csv` | the cost of nuclear units in `nuclear_config.csv` | `build` |
| the table of sites for new wind and solar | `wind_config.csv`, `solar_upv_config.csv` | `build --cpa` |
| `results/network_expansion.csv`, `system/Network.csv` | `interfaceflow_limits.csv` and `external_interconnects.csv` in `config/grid/` | `build --transmission` |
| `results/flow.csv`, `results/power_balance.csv`, `system/Network.csv`, `system/Demand_data.csv` | `tie_limits_<year>.csv` | `ties` |
| `results/capacity.csv`, the zones outside New York | the tables of `config/neighbors/` | `neighbors` |

ACORN does not need GenX. It reads these tables whatever wrote them.

## The GenX solution

`--genx` takes one of two forms:

- a **case directory** with one solution, with the folders `results/`, `system/` and `resources/`;
- a **combined table** of many solutions, from a study that uses modeling to generate alternatives (MGA).

### Files of a case directory

Power is in MW and energy in MWh. Heat rates are in MMBtu/MWh.

| File | Columns read | Read by |
|---|---|---|
| `results/capacity.csv` | `Resource`, `Zone`, `EndCap` (MW), `EndEnergyCap` (MWh, for storage) | `build`, `gas`, `neighbors` |
| | `RetCap`, `RetEnergyCap` | `neighbors --restore-retired` |
| `resources/Thermal.csv` | `Resource`, `Zone`, `Fuel`, `Heat_Rate_MMBTU_per_MWh`, `Var_OM_Cost_per_MWh` ($/MWh) | `build` for nuclear units, `neighbors` for nuclear and hydrogen units |
| `system/Fuels_data.csv` | `Time_Index` and a column for each fuel ($/MMBtu). The row with `Time_Index` 0 holds CO2 intensities, and is skipped | same |
| `system/Network.csv` | `Network_Lines`, `z1`, `z2`, ..., `Line_Max_Flow_MW`, `transmission_path_name` | `ties`, `build --transmission` |
| `results/network_expansion.csv` | `Line`, `New_Trans_Capacity` (MW) | `build --transmission` |
| `results/flow.csv` | a column for each line and a row for each hour, `t1`, `t2`, ... (MW) | `ties` |
| `results/power_balance.csv` | the `Demand` column of each zone, in the same rows | `ties` |
| `system/Demand_data.csv` | `Demand_MW_z1`, `Demand_MW_z2`, ... for every hour of the year | `ties`, `neighbors --growth genx` |

### Zones

The zone numbers and names are fixed in the package, so a GenX model with other zones needs changes to the code.

| Number | In GenX's names | Covers | In ACORN's files |
|---|---|---|---|
| 1 | `NENG_Rest` | New England | `ISONE` |
| 2 | `NY_Z_A` | NYISO zone A | A |
| 3 | `NY_Z_B` | zone B | B |
| 4 | `NY_Z_C&E` | zones C and E | C and E |
| 5 | `NY_Z_D` | zone D | D |
| 6 | `NY_Z_F` | zone F | F |
| 7 | `NY_Z_G-I` | zones G, H and I | G, H and I |
| 8 | `NY_Z_J` | zone J, New York City | J |
| 9 | `NY_Z_K` | zone K, Long Island | K |
| 10 | `PJM_East` | eastern PJM | `PJM_East` |
| 11 | `PJM_Rest` | the rest of PJM | `PJM_Rest` |
| 12 | `HQ` | Hydro-Québec | only its ties to New York |
| 13 | `IESO` | Ontario | `IESO` |

The output files call a GenX zone in New York a *pool*: the pool C&E is NYISO's zones C and E.

### Resource names

A resource in New York is named `NY_Z_<zone>_<technology>`, such as `NY_Z_A_utilitypv_class1_moderate_1`. The technology
sets how it is written:

| Technology in GenX | Written as |
|---|---|
| `natural_gas_fired_combined_cycle_<n>`, `natural_gas_fired_combustion_turbine_<n>`, `natural_gas_steam_turbine_<n>`, `naturalgas_...` | natural gas |
| `nuclear_<n>` | existing nuclear |
| `nuclear_nuclear_moderate_<n>` | new nuclear |
| `hydrogen_...` | hydrogen |
| `battery_moderate_<n>`, `battery_8hour_moderate_<n>` | storage |
| `hydroelectric_pumped_storage_<n>` | pumped storage |
| `conventional_hydroelectric_<n>`, `small_hydroelectric_<n>` | hydro |
| `onshore_wind_turbine_<n>` | existing onshore wind |
| `landbasedwind_...` | new onshore wind |
| `offshorewind_...` | offshore wind |
| `solar_photovoltaic_<n>` | existing utility solar |
| `utilitypv_...` | new utility solar |
| `distributed_generation_<n>`, `respv_...`, `commpv_...` | distributed solar |
| `biomass_<n>` | biomass |
| `res_space_heat_cool_<n>`, `comm_space_heat_cool_<n>`, `res_water_heat_<n>`, `comm_water_heat_<n>`, `trans_light_duty_<n>` | flexible demand, left out of the run |

A technology that fits none of these stops the command with an error, so that no capacity is left out by accident.

### Combined tables of many solutions

A combined capacity table has the columns of `results/capacity.csv` plus `case id`, `Iter` and `MGA`. Choose the
solution with one of:

- `--case-id <id>`;
- `--mga Min --iter <n>` or `--mga Max --iter <n>`;
- `--mga Results --iter 0` for the least-cost solution.

`neighbors` takes the least-cost solution if you give neither `--case-id` nor `--mga`. In `build` and `gas`, a choice
that fits no solution, or more than one, is an error that lists the solutions.

The table can be a `.csv` file or an `.xlsx` workbook. Workbooks need the package XLSX.jl:
`julia -e 'using Pkg; Pkg.add("XLSX")'` installs it where GenXTools finds it.

### Sites for new wind and solar

`build --cpa` reads a table of the candidate project areas (CPAs) that make up each new wind and solar resource. GenX
doesn't write it. It comes from a separate step that assigns GenX's capacity to sites. It has one row per area:

| Column | Holds |
|---|---|
| `iter` | which solution the row belongs to |
| `Resource` | the GenX resource |
| `EndCap` | the resource's capacity, MW, the same on each of its rows |
| `CPA_ID` | the area's identifier |
| `latitude`, `longitude` | in degrees |
| `state` | areas outside `New York` are dropped |
| `cpa_mw` | the area's capacity, MW |

`build` finds the value of `iter` whose capacities match the chosen solution. It is an error if none does.

### New lines

`build --transmission` takes a case directory, its `network_expansion.csv`, or a study's combined table of new lines.
`--case-id`, `--mga` and `--iter` choose the solution there too. If it is a file, `--network` must give GenX's
`Network.csv` or the case that holds it.

## The reference run

`--run` takes an existing ACORN run folder. ACORN's `runs/test_run` works. The new run gets copies of its
`config/grid/`, `config/load/` and `simulation.json`. `build` also reads:

| File | Columns | Used for |
|---|---|---|
| `config/grid/bus_config.csv` | `busIdx`, `name`, `zone`, `xcoord`, `ycoord` | the buses, their zones and coordinates |
| `config/load/load_baseline_config.csv` | `bus_id`, `load_MW` | each bus's share of new storage, distributed solar and hydrogen |
| `config/gen/wind_config.csv`, `solar_upv_config.csv` | `bus_id`, `Pmax` | each bus's share of wind and utility solar without a site |
| `config/gen/hydro_config.csv` | all | the hydro plants |
| `config/grid/interfaceflow_limits.csv` | `index`, `zones` | with `--transmission`: finding each interface by its zones, such as `A-B` |
| `config/grid/external_interconnects.csv`, `interfaceflow_mapping.csv` | all | with `--transmission`: the ties and the interfaces |

The reference run must use ACORN's network. The package's tables name its buses by number, for the existing units, the
pumped storage plants, the offshore wind connections and the neighbors' buses.

The other commands read more of a run:

- `ties` reads `external_interconnects.csv`, `load_scaling` in `simulation.json`, the four load tables,
  `solar_dpv_config.csv` and `hydro_config.csv`, and the year's load, solar and hydro series.
- `neighbors` reads `load_scaling`, the buses, `branch_config.csv` and `hvdc_config.csv`.
- `series` reads the new run's `sites.csv`, and the reference run's wind and solar unit tables and series.

## Fuel prices

`--fuel-prices` takes ACORN's file of weekly fuel prices, such as `time_series/fuelPriceWeekly_2023.csv`. It has the
column `TimeStamp` and a price for each fuel and region in $/MMBtu.

GenXTools uses the prices to rank gas units by cost, for `--gas-method highest_cost_first` and `lowest_cost_first`, and
to fill the column `COST_1` of `thermal_config.csv`. Without the file, it ranks the units by heat rate. ACORN prices
gas units from the fuel price file that its own options name, and reads `COST_1` only for biomass units.

## The package's reference tables

`src/data/` holds the tables that GenXTools needs and GenX does not provide. The last column names the option that
replaces a table, where there is one. [Reference tables](../src/data/README.md) gives their columns and sources.

| Table | Holds | Replace it with |
|---|---|---|
| `existing_thermal_fleet.csv` | New York's 227 existing thermal units, with heat rates, ramp limits and buses | `--fleet` |
| `goldbook_2026_in_service.csv` | in-service dates | rebuilt by `goldbook` |
| `retired_generators_2025.csv` | units already retired | used only if given to `--pre-retire` |
| `existing_nuclear.csv` | the four existing nuclear units | |
| `eia860_nuclear_units_2019.csv` | sizes of US reactors | `--nuclear-unit-sizes` |
| `nuclear_output_floors.csv` | the lowest output of nuclear units, by region | |
| `seasonal_ratings.csv`, `rating_temperatures.csv` | summer and winter capacity, and the temperatures they hold at | |
| `offshore_sites.csv` | offshore wind lease sites and their buses | `--offshore-sites` |
| `interface_limits_rna2026.csv`, `interface_limits_rna2020.csv` | NYISO's interface limits | `--interface-limits` |
| `genx_line_map.csv`, `genx_interface_map.csv` | the ACORN limits that each GenX line changes | |
| `genx_tie_map.csv` | the GenX lines behind each ACORN tie | `--tie-map` |

The three GenX maps were made for one GenX network, with the zones above and 23 lines. Check them before you use another
network.
