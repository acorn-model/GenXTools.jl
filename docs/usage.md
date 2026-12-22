# Using GenXTools

Each command runs as `julia --project=<GenXTools.jl> -m GenXTools <command>`. Its `--help` lists its options and names
the function whose docstring gives the method and outputs. The README's Getting Started section builds a run from
ACORN's `test_run` with `build`, `series` and `ties`.

## Inputs

### GenX results

`build`, `gas` and `neighbors` take `--genx`, either

- a GenX case directory, whose `results/capacity.csv` holds one solution (e.g. the least-cost run), or
- an MGA study's combined table (`MGA_Combined_Results/combined_capacity_multIter_p3.csv`, or one of acorn-julia's
  `Combined_Capacity_*.xlsx` workbooks, which need XLSX.jl; see the README's Dependencies), with the solution chosen by
  `--case-id`, or by `--iter` and `--mga` (`Min`, `Max`, or `Results` for the least-cost run at `--iter 0`). Given
  neither `--mga` nor `--case-id`, `neighbors` takes the least-cost run.

`build --cpa` takes GenX's CPA downscaling table (`MGA_Combined_Results/CPA_downscaled_capacity_<p>.csv`, or
acorn-julia's `Selected_CPA_*.csv`). The table holds several solutions under an undocumented `iter` column; `build`
uses the iter whose cluster capacities match the chosen solution.

`ties` takes a GenX case directory and reads its `results/flow.csv`, `results/power_balance.csv`,
`system/Network.csv` and `system/Demand_data.csv`.

`build --transmission` takes GenX's transmission builds: a case directory (`results/network_expansion.csv`), that
file, or an MGA study's `MGA_Combined_Results/combined_network_expansion_multIter_p3.csv`, with the solution chosen by
the same options as `--genx`. When `--transmission` is a file rather than a case directory, `--network` gives GenX's
`Network.csv` or the case directory that holds it.

In [ny-energy-transition](https://github.com/vsrikrish/ny-energy-transition), the repository of experiments
that use the package, `workflow/get_genx.sh` copies the least-cost Current Policy case and the study's MGA tables from
two shared Google Drive folders.

### ACORN run

`build`, `series`, `ties` and `neighbors` read an ACORN run directory, which holds `simulation.json` and
`config/{gen,grid,load}/`. A run's hourly series are in a separate directory (ACORN's `time_series/<climate>/`, or
the one `series` writes), one file per series and year (`load_baseline_1983.csv`, `hydro_1983.csv`, ...), 8760 rows
on the 2019 calendar in UTC. `build` and `gas` read ACORN's weekly fuel prices
(`time_series/fuelPriceWeekly_2023.csv`) with `--fuel-prices`. `neighbors` reads New York's baseline, ResStock and
ComStock load series for each year of `--years` from `--load-dir`, for its monthly load factors. `build
--transmission` finds interfaces by the `zones` column of the reference run's `config/grid/interfaceflow_limits.csv`,
a column that ACORN's `test_run` table, taken from nygrid2sienna, has.

## build

`build` writes a new run's `config/gen/` (every generator and storage file, `sites.csv` and
`capacity_check.csv`) from a GenX solution and a reference run.

### Nuclear costs and output floors

`build` gives each nuclear unit in `nuclear_config.csv` a marginal cost, `COST_1` in $/MWh, from GenX's costs for the
nuclear resources it stands for: the resource's heat rate in `resources/Thermal.csv` times its fuel's price, averaged
over the hours of the case's `system/Fuels_data.csv`, plus its variable O&M. In the inputs_p3 base study uranium costs
0.82 $/MMBtu in every hour and every nuclear resource has a heat rate of 10.45 MMBtu/MWh; with variable O&M of
2.47 $/MWh for existing nuclear and 2.86 $/MWh for new nuclear, existing nuclear costs about 11.04 $/MWh and new
nuclear about 11.43 $/MWh. The case is `--case <GenX case dir>`, or `--genx` when that is a case directory.

Each nuclear unit also gets two output floors, as fractions of its available capacity, for ACORN's `output_floor` key in
`simulation.json` (`practice`, `engineering` or `none`): `floor_practice`, taken from how nuclear stations are run, and
`floor_engineering`, set by reactor design. New York's units, and the neighbors' in ISO-NE and PJM, take 0.6 (as Bruce,
Ontario's load-following station, runs) and 0.5 (the European Utility Requirements' minimum for continuous operation).
Ontario's take 0.6 for engineering (the CANDU poison-out limit), and for practice the mean of Bruce's 0.6 and the other
stations' 0.97 weighted by capacity, about 0.79 in the inputs_p3 base study. `src/data/nuclear_output_floors.csv` holds
the values, and `src/data/README.md` gives their sources.

### New nuclear units

By default, `build` writes each pool's new nuclear (a pool is named by its GenX zone and covers that zone's NYISO load
zones) as one unit, `NewNuclear_<bus>`, whose Pmax is the pool's whole new nuclear. In the GenX cases this package has
been used with, a new nuclear unit is 2,000 MW (`Cap_Size` in `resources/Thermal.csv`), and a pool's new nuclear can be
several times that. With `--nuclear-units sampled`, `build` instead writes one or more units, `NewNuclear_<bus>_<k>`,
whose sizes are drawn at random from existing reactors and then scaled by one factor so that they add up to the pool's
new nuclear. The reactors are those of `--nuclear-unit-sizes` (columns `plant`, `unit` and `mw`), by default the 96
operating US reactors in EIA-860 for 2019, from 519 to 1,401 MW of summer capacity
(`src/data/eia860_nuclear_units_2019.csv`). The first draw is always kept; after it, a draw is kept if it brings the
pool's total at least as close to its new nuclear, and drawing stops at the first draw that would not, or once the total
reaches the pool's new nuclear. A pool with less new nuclear than one and a half times the table's smallest reactor
(778.5 MW by default) always gets one unit. With a given `--nuclear-unit-sizes`, each pool's draws depend only on
`--seed`, the pool and its new nuclear, so two portfolios with the same new nuclear in a pool get the same unit sizes
there. `config/gen/nuclear_drawn_units.csv` lists each unit, its pool, bus and Pmax, and the reactor its size was drawn
from. Each unit's Pmin and ramp limits are the same fractions of its own Pmax as the single unit's are of the pool's, so
a dispatch without unit commitment treats the units as it treats one; their sizes matter where units fail one at a time.

### Offshore wind

Offshore wind goes to the lease sites in `src/data/offshore_sites.csv`: the offshore wind projects whose points of
interconnection are in zone J or K and that have a contract or are operating. GenX's capacity sets each pool's total.
Each GenX offshore wind cluster in a pool is split over the pool's sites in proportion to the table's `mw`, one unit per
cluster and site. A site's units sit at the bus of its point of interconnection and take the lease area's centroid as
their coordinates for the weather series. Zone J has one site, Empire Wind 1 at bus 81, so in the least-cost solution of
the inputs_p3 base study all 6,048.7 MW of J's offshore wind goes there. `--offshore-sites` gives another table, and
`--offshore-sites none` spreads offshore wind over the pool's buses like the other wind. `build` stops with an error if
GenX has offshore wind in a pool with no lease site in the table.

### Transmission

Without `--transmission`, a run keeps the reference run's interface and interconnect limits (in `test_run`, NYISO's
limits for 2030 to 2034 from its 2026 Reliability Needs Assessment). With it, `build` writes the run's interface
limits from `--interface-limits`:

- `rna2026` (default): `test_run`'s limits, with `PJM_East-PJM_Rest` at GenX's existing 9,980 MW;
- `rna2020`: NYISO's limits for 2024 to 2030 from its 2020 assessment;
- `genx`: GenX's own limits, as below;
- a CSV file that lists the reference run's interfaces (`index` and `zones`).

`src/data/README.md` gives the tables' sources. NYISO's limits include the transmission it expects in service in the
years each table covers, and GenX's builds on the same paths may duplicate it. By default, then, the solution's builds
leave New York's interfaces at the limits of `--interface-limits`. With `--add-genx-builds` (for a table or a file;
with `genx` it is an error), each line's new capacity widens the interfaces it crosses in both directions. The rules
are in `add_transmission`'s docstring and the line map in `src/data/genx_line_map.csv`.

Whatever `--interface-limits` and `--add-genx-builds` are, the builds on lines to neighbors widen the interconnects, and
GenX's line from PJM_East to PJM_Rest sets ACORN's interface between them (`IF_14`, `PJM_East-PJM_Rest`) to its
existing plus new capacity, 10,778 MW in the least-cost solution. ACORN applies the interconnects' limits to the
Hydro-Québec ties in every run. With `"neighbors": "sources"` and a `tie_limits` file such as the one `ties` writes,
they also cap the other ties; otherwise ACORN sets the ties to ISO-NE, PJM and IESO to NYISO's limits.

For the least-cost solution, pass `--transmission <GenX case dir>`; for an MGA solution, pass `--transmission
<study>/MGA_Combined_Results/combined_network_expansion_multIter_p3.csv --network <GenX case dir>` with the same
`--mga` and `--iter` as `--genx`. The run's `config/grid/transmission_expansion.csv` lists the limits changed. `build`
also copies the reference run's `interfaceflow_mapping.csv`, which defines the interfaces, so a run rebuilt after the
reference run's interfaces change gets the mapping that matches its limits.

With `--interface-limits genx`, `build` uses GenX's own limits for the interfaces that GenX has lines for
(`src/data/genx_interface_map.csv`). Each is set to GenX's existing plus new capacity, the same in both directions, so
some limits end up below NYISO's. GenX's lines from C&E to F (0 MW in inputs_p3) and to G-I together set ACORN's
interface `E-F+E-G`. The interfaces not in `src/data/genx_interface_map.csv` take their limits from `rna2026`,
whatever the reference run's are: `E-F` and `E-G` on their own, the interfaces inside one GenX zone (`C-E`, `G-H` and
`H-I`), and the groups UPNY-SENY and ConEd-LIPA. In the least-cost Current Policy solution this gives `A-B` 1,800,
`B-C` 1,050, `D-E` 1,526, `F-G` 3,475, `I-J` 5,400, `I-K` 460, `K-J` 800, `E-F+E-G` 2,600 and `PJM_East-PJM_Rest`
10,778 MW. The interconnects' limits widen by the builds, as with the tables.

`build` prints the value to give ACORN's option `interface_limits` for the run: the table's name for `rna2026` or
`rna2020` without `--add-genx-builds`, and otherwise `interfaceflow_limits.csv`, which has ACORN read the limits that
`build` wrote. `GenXTools.acorn_interface_limits` returns the same value.

## ties

`ties` writes hourly import and export limits for ACORN's ties (its interconnect Sources) from a GenX solution's flows
(`tie_limits_<label>.csv`, with `genx_day_map_<label>.csv` and `tie_limits_<label>_summary.csv`).

GenX's network has no line for three of the ties between PJM and New York: the Hudson Transmission Project (HTP) and the
Linden VFT into J, and the Ramapo tie into G-I. `ties` gives their Sources fixed limits in every hour instead of GenX's
flows, from the columns `fixed_import_mw` and `fixed_export_mw` of `src/data/genx_tie_map.csv` (`docs/design.md`, "PJM
ties"). `PJM_HTP_VFT` at bus 81 imports up to 1,230 MW (HTP's 915 MW, imports only, and Linden VFT's 315 MW) and exports
up to 315 MW. `PJM` at bus 75 (Ramapo) carries up to 1,000 MW each way. The flows on GenX's two lines to PJM_Rest, from
A and C&E, go to ACORN's two western PJM Sources, at buses 66 and 67, in proportion to their static limits (315 and 660
MW). For a sensitivity run, `--fixed-cap SOURCE=MW` sets one Source's cap in both directions in every hour, in place of
GenX's flows or the tie map's fixed limits.

## neighbors

For ACORN's `"neighbors": "nodes"` option, `neighbors` writes the run's `config/neighbors/` from GenX's neighbor zones.
The command below takes them from the least-cost solution in an MGA study's combined table; `--mga Min --iter 7` would
take the Min solution at Iter 7 instead. `--load-dir` holds New York's load series, and `--years` gives the years whose
hours enter the monthly load factors (with `--growth` `ny` or `efs`):

```
julia --project=. -m GenXTools neighbors --genx <study>/MGA_Combined_Results/combined_capacity_multIter_p3.csv \
    --run <ACORN.jl>/runs/<run> --load-dir <load series dir> --years 1982-2019 --case <GenX case dir>
```

### Regions and buses

The regions are ISONE, PJM_East, PJM_Rest and IESO, with GenX's PJM_East zone on ACORN's buses 124 and 125 and its
PJM_Rest zone on 132, 134 and 138. The run's `bus_config.csv` must give each external bus its region as its zone, as
ACORN.jl's `test_run` does; `neighbors` stops with an error otherwise. Each region's load and capacity are split over
its buses in proportion to their ties' ratings, so a bus without a tie to New York, such as Juniata (132), gets none.
`--bus-shares <table>` sets the shares of the regions the table lists instead: its columns are region, bus_id and share,
and each listed region's shares must sum to 1 over its own buses. Set `"neighbors"` to `"nodes"` and `"zonal_shedding"`
to `true` in the run's `simulation.json`. ACORN also reads the neighbors' hourly load (`neighbor_load_<year>.csv`, with
columns ISONE, PJM_East, PJM_Rest and IESO, as in acorn-model/NYLoadModel.jl's release `data-2026-12-14`) and
capacity factors (`neighbor_wind_<year>.csv`, `neighbor_solar_<year>.csv`, `neighbor_hydro_<year>.csv`) from
`TIMESERIES_DIR`; this package does not write them.

### Load growth

`--growth` sets how the neighbors' load grows from its 2019 level, through `monthly_factors.csv`. With `ny`, the
default, every region takes New York's monthly factors, and the file has columns month and factor. With `efs`, each
region's factors scale New York's growth in other load, ResStock and ComStock by the region's growth in an EFS
scenario relative to New York's (`--efs-electrification`, `--efs-technology` and `--efs-year`; High, Moderate and
2040 by default), and the file has columns region, month and factor. `--efs-dir` holds the scenario's profiles of New
York and of the regions' states (`EFS_STATES` in `src/efs.jl`), as acorn-model/NYLoadModel.jl's
`download_efs` writes them. IESO, which EFS does not cover, takes New York's factors. With `genx`, each region's
factors scale its network load (NYLoadModel.jl's `neighbor_load_<year>.csv`, which ACORN reads) to the GenX case's
demand month by month, so that in 2012 weather the load in each month equals GenX's demand in the region's zone; other
weather years keep the network's variation with temperature. `genx` needs the case (`--case`, or `--genx` as a case
directory), whose `system/Demand_data.csv` must have all 8760 hours, and the network load in 2012 weather
(`--neighbor-load <neighbor_load_2012.csv>`); it ignores `--load-dir` and `--years`, which the command still
requires. Like New York's fitted load, GenX's demand is gross of distributed PV. It also includes the regions' EV
charging, so a run with these factors should not add the neighbors' EV load. As with `efs`, the file has columns
region, month and factor. ACORN reads the region column from acorn-model/ACORN.jl#48 on; earlier versions
need the default. With `genx`, `--additive-growth` lists regions (separated by commas) whose growth to GenX's demand
is added to their network load as a constant MW in each month instead of scaling it: their factor is 1, and the file
gains a column add_mw with the month's growth (0 for the other regions), which ACORN adds to every hour of the month
from acorn-model/ACORN.jl#70 on. In 2012 weather the month's energy is the same either way, but the
load's hourly variation stays as large as in the network load.

### Thermal and storage units

`--thermal` sets the neighbors' thermal units. With `units`, the default, `thermal_config.csv` has one unit per GenX
technology and bus. With `type`, it has one unit per region, bus, fuel and unit type, named like `ISONE_gas_cc_21`
(`merge_thermal`): capacity and ramps are summed and heat rates and costs averaged weighted by capacity, so a bus's gas
combined cycles become one unit and its gas combustion turbines another. Gas steam units join the combustion turbines.

`--storage` sets the neighbors' storage units. With `units`, the default, `storage_config.csv` has one unit per GenX
technology and bus. With `bus`, it has one unit per bus, named like `PJM_Rest_storage_134` (`merge_storage`), with the
bus's summed power and energy.

### Restored capacity

`--restore-retired` lists regions (separated by commas) whose resources keep the capacity GenX retired: each takes
EndCap + RetCap from the combined table, and storage EndEnergyCap + RetEnergyCap. GenX can retire IESO's gas but build
nothing in IESO, so its solutions differ in how much Ontario gas they retire; restored, every solution has the same
Ontario fleet.

### Firm capacity

`--firm <file.json>` adds combustion turbines to regions whose capacity credit falls short of a requirement
(`FirmCapacity`). The file maps each region to a table with these keys:
- requirement_mw: the capacity credit (MW) the region needs in every season;
- credit: each season's credit for each kind of resource (nuclear, gas, hydrogen, biomass, coal, wind, solar, hydro or
  storage), as a fraction of its capacity;
- credit_mw (optional): kinds credited with a fixed MW in a season instead, such as hydro, whose output ACORN takes
  from observed generation, or imports, which the solution does not hold;
- fuel (optional): gas (the default), hydrogen or rng;
- fuel_price (optional): in $/MMBtu, for hydrogen or rng.

```json
{"IESO": {"requirement_mw": 35000, "fuel": "gas",
          "credit": {"summer": {"nuclear": 0.94, "gas": 0.94, "hydrogen": 0.94, "biomass": 0.98, "wind": 0.13,
                                "solar": 0.24, "storage": 0.5},
                     "winter": {"nuclear": 0.94, "gas": 0.94, "hydrogen": 0.94, "biomass": 0.98, "wind": 0.27,
                                "solar": 0, "storage": 0.5}},
          "credit_mw": {"summer": {"hydro": 6500, "imports": 300}, "winter": {"hydro": 7200, "imports": 60}}}}
```

The region gets enough turbines, whatever their fuel, to cover each season's shortfall at that season's gas credit,
rounded up to a whole MW. They are split over its buses like its load, named like `IESO_added_gas_ct_102` and given
the heat rate of a new F-frame gas turbine (9.7 MMBtu/MWh). Gas turbines take the region's gas price column. Hydrogen
turbines have a constant cost of the heat rate times fuel_price, or times the GenX case's hydrogen price without it;
rng turbines (renewable natural gas) need fuel_price. From acorn-model/ACORN.jl#71 on, ACORN
counts the rng turbines' CO2 as biogenic. It counts the hydrogen turbines' fuel as it does GenX's hydrogen units': as
hydrogen, with no CO2, or as rng when ACORN's option hydrogen_fuel is "rng". `--thermal type` does not merge the added
turbines, and the summary's added_mw gives their MW.

### Hydrogen and nuclear units

The regions' hydrogen units are priced as New York's are, at heat rate times hydrogen price with no variable O&M, but
with their GenX resources' heat rates (`resources/Thermal.csv`) and the GenX case's hydrogen price
(`system/Fuels_data.csv`); New York's units all take 6.08 MMBtu/MWh. The regions' nuclear units are priced as `build`
prices New York's, and take their region's output floors (see above). A solution with hydrogen or nuclear in a neighbor
zone therefore needs `--case <GenX case dir>` when `--genx` is an MGA table.

## gas

To replace only a run's gas fleet, run `gas` on its own; it writes `thermal_config.csv` and its two reports.

## goldbook

To rebuild the Gold Book table from the PDF (here the 2026 edition):

```
pdftotext -layout 2026-Gold-Book-Public.pdf goldbook.txt
julia --project=. -m GenXTools goldbook goldbook.txt --out src/data/goldbook_2026_in_service.csv
```

## Code layout

The code is in `src/`:

| File | Main functions | Writes |
|---|---|---|
| `build.jl` | `build_run` | a run's `config/gen/`: every generator and storage file, `sites.csv` and `capacity_check.csv` |
| `gas.jl` | `build_gas`, `match_gas` | `config/gen/thermal_config.csv`, with a matching report and a list of retired units |
| `siting.jl` | `nuclear`, `hydrogen`, `storage`, `wind_solar`, ... | (rules) nuclear, hydrogen, pumped hydro, storage, wind, utility and distributed solar, hydro |
| `floors.jl` | `nuclear_floors` | (reader) a region's nuclear output floors, from `src/data/nuclear_output_floors.csv` |
| `cpa.jl` | `read_cpas` | (reader) CPAs in New York for one GenX solution, scaled to each cluster's capacity |
| `buses.jl` | `read_buses`, `nearest` | (reader) a run's NY buses with baseline load; nearest bus and proportional splits |
| `series.jl` | `borrow_series` | stand-in `wind_<year>.csv` and `solar_<year>.csv` for a new run, copied from the nearest reference units |
| `ties.jl` | `build_ties` | `tie_limits_<label>.csv` (hourly import and export caps per interconnect Source), `genx_day_map_<label>.csv` and `tie_limits_<label>_summary.csv`; `--label` defaults to `--year` |
| `transmission.jl` | `add_transmission`, `acorn_interface_limits`, `read_expansion` | a run's `config/grid/interfaceflow_limits.csv` (from a table, a file or GenX's limits) and `external_interconnects.csv`, with a GenX solution's builds widening the interconnects, and `transmission_expansion.csv`; the value of ACORN's `interface_limits` for the run |
| `neighbors.jl` | `build_neighbors` | a run's `config/neighbors/`: the load shares of the external buses of ISO-NE, PJM_East, PJM_Rest and IESO, monthly load factors, and the regions' thermal, wind and solar, hydro and storage units |
| `efs.jl` | `efs_growth` | (reader) EFS's growth from 2018 by component for New York and each neighbor region (whole states), from NYLoadModel.jl's state files |
| `genx.jl` | `read_capacity` | (reader) one table of NY resources with class and capacity |
| `zones.jl` | | (constants) GenX zones and the NYISO zones each covers |
| `goldbook.jl` | `write_goldbook` | `goldbook_<year>_in_service.csv` from the Gold Book's Table III-2 |
| `acorn.jl` | `sources`, `net_load` | (reader) Sources and net load of an ACORN run |
| `tables.jl` | `read_table`, `write_table` | (helpers) CSV files read and written as pandas reads and writes them, and numpy's and pandas' sums |
| `nprandom.jl` | `NPRandom.default_rng` | (helpers) numpy's random draws |
| `cli.jl` | `run_command` | (command line) the six commands |

The docstrings of the functions in the table give their method, inputs and outputs (in the Julia REPL,
`using GenXTools` and then `?GenXTools.build_run`). The siting rules are in the header comment of `siting.jl`;
`docs/design.md` records how they were chosen.
