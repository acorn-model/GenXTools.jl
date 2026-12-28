# Commands

Each command runs from the repository root as `julia --project=. -m GenXTools <command>`. `--help` after a command
lists its options. From another folder, give the path of the repository: `--project=<GenXTools.jl>`.

| Command | What it does |
|---|---|
| [`build`](#build) | writes a new run folder from a GenX solution |
| [`gas`](#gas) | writes only the table of gas units |
| [`series`](#series) | copies stand-in wind and solar series for a new run |
| [`ties`](#ties) | writes hourly limits on New York's ties from GenX's flows |
| [`neighbors`](#neighbors) | writes the generators and load shares of New England, PJM and Ontario |
| [`goldbook`](#goldbook) | writes the table of in-service dates from NYISO's Gold Book |

In the examples, `<GenX case>` is a GenX case directory, `<ACORN.jl>` a checkout of ACORN.jl and `<name>` the new run.
[Inputs](inputs.md) describes the files the commands read, and [Outputs](outputs.md) those they write.

`build`, `gas` and `neighbors` share four options that choose the GenX solution:

| Option | Default | What it sets |
|---|---|---|
| `--genx` | required | a GenX case directory, or a combined table of many solutions |
| `--case-id` | none | in a combined table, the solution's `case id` |
| `--iter` | none | in a combined table, the solution's `Iter` |
| `--mga` | none; in `neighbors`, `Results` | in a combined table, `Min`, `Max` or `Results` (the least-cost solution) |

## build

Writes a run folder from a GenX solution and a reference run. [How units are placed](placement.md) gives the rules.

**Reads** the GenX solution, the reference run and the package's reference tables. A solution with nuclear also needs
the GenX case, for the units' cost.

**Writes** the tables of `<out>/config/gen/`. If the folder has none, it also copies the reference run's `config/grid/`,
`config/load/` and `simulation.json`. With `--transmission`, it writes the limits in `<out>/config/grid/` too.

```
julia --project=. -m GenXTools build --genx <GenX case> --cpa <table of sites> \
    --run <ACORN.jl>/runs/test_run --out <ACORN.jl>/runs/<name>
```

The folders:

| Option | Default | What it sets |
|---|---|---|
| `--run` | required | the reference run |
| `--out` | required | the run folder to write |
| `--case` | `--genx`, if that is a case directory | the GenX case with the nuclear units' costs |
| `--cpa` | none | a table of sites for GenX's new wind and solar |

Gas units:

| Option | Default | What it sets |
|---|---|---|
| `--gas-method` | `oldest_first` | the order in which gas units are retired: `oldest_first`, `highest_cost_first`, `lowest_cost_first`, `largest_first`, `smallest_first` or `random` |
| `--gas-scale` | `1.0` | a multiplier on GenX's gas capacity; 0 retires every gas unit |
| `--fuel-prices` | none | ACORN's weekly fuel prices, for ranking units by cost |
| `--pre-retire` | none | a CSV file with the column `PTID`: gas units to remove before the matching |
| `--split-combined` | off | matches zones C and E, and G, H and I, one at a time instead of together |
| `--fleet` | the package's table | the existing thermal units |

Nuclear and hydrogen units:

| Option | Default | What it sets |
|---|---|---|
| `--nuclear-units` | `pool` | `pool`: the new nuclear of each GenX zone is one unit. `sampled`: one or more units, with sizes drawn from existing reactors |
| `--nuclear-unit-sizes` | the 96 US reactors operating in 2019 | for `sampled`, a CSV file of reactors with the columns `plant`, `unit` and `mw` |
| `--nuclear-bus` | the bus of the zone's oldest kept reactor, else its bus with the most load | `<zone>=<bus>`, such as `G-I=73`. Repeat it for more zones |
| `--hydrogen-heat-rate` | `6.08` | the heat rate of every hydrogen unit, in MMBtu/MWh, or `plant` for that of the gas units it is matched to |
| `--hydrogen-fuel-price` | `29.26` | the price of hydrogen, in $/MMBtu |

Where units go:

| Option | Default | What it sets |
|---|---|---|
| `--within-zone` | `load` | `load`: storage, distributed solar and hydrogen are spread over a zone's buses by load. `anchor`: storage and distributed solar go to the bus with the most load in each NYISO zone, and hydrogen to the buses of the gas units it is matched to. Hydrogen matched to units outside its zone goes to the same buses as storage |
| `--offshore-sites` | the package's table | the lease sites for offshore wind; `none` spreads offshore wind like the other wind |

Transmission:

| Option | Default | What it sets |
|---|---|---|
| `--transmission` | none | GenX's new lines: a case directory, its `network_expansion.csv`, or a combined table |
| `--network` | `--transmission`, if that is a case directory | GenX's `Network.csv`, or the case that holds it |
| `--interface-limits` | `rna2026` | with `--transmission`, the limits on New York's interfaces: `rna2026`, `rna2020`, `genx` or a CSV file |
| `--add-genx-builds` | off | with `--transmission`, widens those limits by the lines GenX builds; not with `genx` |

Random draws:

| Option | Default | What it sets |
|---|---|---|
| `--seed` | `0` | the seed for copied gas units, `--gas-method random`, the gas units matched to hydrogen, and `--nuclear-units sampled` |

The same inputs, options and seed give the same files.

## gas

Writes only the table of gas units, by the same rules as `build`. Use it to replace the gas units of a run you already
have.

**Reads** GenX's gas capacity in each New York zone, and the package's table of existing units.

**Writes** `thermal_config.csv` at the path you give, and two reports beside it: `thermal_config_matching.csv` and
`thermal_config_retired.csv`.

```
julia --project=. -m GenXTools gas --genx <GenX case> --out <ACORN.jl>/runs/<name>/config/gen/thermal_config.csv
```

| Option | Default | What it sets |
|---|---|---|
| `--out` | required | the table to write |
| `--method` | `oldest_first` | as `--gas-method` in `build` |
| `--scale` | `1.0` | as `--gas-scale` in `build` |
| `--fuel-prices`, `--pre-retire`, `--split-combined`, `--fleet`, `--seed` | as in `build` | as in `build` |

`gas` doesn't change the run's hydrogen units. If the run was built with `--hydrogen-heat-rate plant` or `--within-zone
anchor`, those units depend on which gas units are retired, so run `build` again instead.

`gas` writes no biomass units. If the run has any, run `build` again, or copy their rows into the new table.

## series

Copies wind and solar series for the units of a new run, so that it can run before you have series computed from
weather. Each unit takes the series of the reference run's nearest unit of the same kind: wind, utility solar or
distributed solar. It looks in the unit's own GenX zone first. The copied series are not those of the unit's site, so
use them only to test a run.

**Reads** `sites.csv` in the new run, the reference run's unit tables, and its series.

**Writes** `wind_<year>.csv`, `solar_<year>.csv` and `borrowed_series.csv` in the output folder. It links every other
file of the series folder into the output folder, so the load and hydro series are found there too. The links point to
the original files: keep those where they are.

```
julia --project=. -m GenXTools series --run <ACORN.jl>/runs/<name> --reference <ACORN.jl>/runs/test_run \
    --timeseries <ACORN.jl>/time_series/historical --year 1983 --out-dir <ACORN.jl>/runs/<name>/time_series
```

| Option | Default | What it sets |
|---|---|---|
| `--run` | required | a run written by `build` |
| `--reference` | required | the reference run, whose units have series |
| `--timeseries` | required | the folder with the reference run's series |
| `--year` | required | the years, such as `1983` or `1983 1984` |
| `--out-dir` | required | the folder to write. Give it to ACORN as `--series` |

## ties

Writes hourly import and export limits for a run's ties, from the flows in a GenX solution or from fixed limits.

GenX solves a set of representative days. For each day of the weather year, `ties` picks the representative day whose
hourly load in New York is most similar, among those at most 45 calendar days away. If there is none, the window grows
by 15 days at a time. Both loads are first divided by a peak load. The run's load is taken after distributed solar and
small hydro. That day's hourly flow on a tie becomes the limit: the import limit when GenX imports, the export limit
when it exports, and 0 the other way. Every limit stays within the tie's limit in the run's
`external_interconnects.csv`.

GenX's network has no line for three of the ties between PJM and New York: the Hudson Transmission Project, the Linden
VFT and the Ramapo tie. They get the same limit in every hour, from the package's table of ties:

| ACORN's tie | Import limit | Export limit |
|---|---|---|
| `Source_PJM_HTP_VFT_81` (Hudson Transmission Project and Linden VFT) | 1,230 MW | 315 MW |
| `Source_PJM_75` (Ramapo) | 1,000 MW | 1,000 MW |

Hydro-Québec's ties to New England and Ontario, which ACORN's reference run doesn't have, also get fixed limits. [The
design note](design/transmission.md#hydro-québecs-ties-to-new-england-and-ontario) gives them.

**Reads** the GenX case's flows, power balance, network and demand; the run's ties (`external_interconnects.csv`), load
tables, distributed solar and small hydro; and the year's load, solar and hydro series.

**Writes** `tie_limits_<label>.csv`, `genx_day_map_<label>.csv` (the GenX day chosen for each day) and
`tie_limits_<label>_summary.csv`. To use the limits, set ACORN's option `tie_limits` to `"tie_limits_{year}.csv"`. With
`neighbors: "modeled"`, ACORN applies them to the ties with Hydro-Québec only.

```
julia --project=. -m GenXTools ties --genx <GenX case> --run <ACORN.jl>/runs/<name> \
    --timeseries <ACORN.jl>/runs/<name>/time_series --year 1983 --out-dir <ACORN.jl>/runs/<name>/time_series
```

| Option | Default | What it sets |
|---|---|---|
| `--genx` | required | a GenX case directory |
| `--run` | required | the run |
| `--timeseries` | required | the folder with the run's series |
| `--year` | required | the weather year |
| `--out-dir` | required | the folder to write |
| `--label` | the year | the label in the file names |
| `--norm-peak` | the year's own peak | the peak load, in MW, that New York's load is divided by before it is compared with GenX's |
| `--window-days` | `45` | how many calendar days away a GenX day may be. If there is none, the window grows by 15 days at a time |
| `--fixed-cap` | none | `<tie>=<MW>`: the same limit in every hour and both directions for one tie, such as `Source_PJM_75=1500`. Repeat it for more ties |
| `--tie-map` | the package's table | the GenX lines behind each tie |
| `--genx-utc-offset` | `-5` | GenX's local time minus UTC, in hours |
| `--genx-first-day` | `2012-01-01` | the date of GenX's first hour |

When you run several years, give `--norm-peak` the same value for all of them, such as the median annual peak of the
historical years. A year with higher load then matches GenX's days of higher load. Without it, each year is divided by
its own peak and `ties` prints that value.

`ties` also prints the hour of lowest average load in GenX and in the run. They should agree within an hour or so. If
they don't, check `--genx-utc-offset`.

## neighbors

Writes the tables that ACORN's option `neighbors: "modeled"` needs: the generators, storage and load shares of New
England, PJM and Ontario, and monthly factors for their load. [Modeled neighbors](neighbors.md) explains the choices.

**Reads** GenX's capacity in zones 1, 10, 11 and 13; the run's `config/grid/` and `simulation.json`; and New York's
load series for the monthly factors.

**Writes** the six tables of `<run>/config/neighbors/`. It doesn't write the neighbors' hourly series.

```
julia --project=. -m GenXTools neighbors --genx <GenX case> --run <ACORN.jl>/runs/<name> \
    --load-dir <ACORN.jl>/runs/<name>/time_series --years 1983
```

| Option | Default | What it sets |
|---|---|---|
| `--run` | required | the run, whose `config/neighbors/` is written |
| `--load-dir` | required | the folder with New York's load series; not used with `--growth genx` |
| `--years` | required | the years of those series, as `1983` or `1982-2019`; not used with `--growth genx` |
| `--case` | `--genx`, if that is a case directory | the GenX case with the heat rates and costs of nuclear and hydrogen units |
| `--bus-shares` | none | a table (`region`, `bus_id`, `share`) that sets how a region's load and units are split over its buses |
| `--growth` | `ny` | how the neighbors' load grows: `ny` (as New York's), `efs` (as in the Electrification Futures Study, EFS) or `genx` (to GenX's demand) |
| `--efs-dir` | none; required with `efs` | the folder with the hourly EFS profiles of each state |
| `--efs-electrification` | `High` | the electrification level of the EFS scenario |
| `--efs-technology` | `Moderate` | the technology level of the EFS scenario |
| `--efs-year` | `2040` | the EFS year; growth is measured from 2018 |
| `--neighbor-load` | none; required with `genx` | the neighbors' load in 2012 weather |
| `--additive-growth` | none | with `genx`, regions whose growth is a constant MW in each month |
| `--thermal` | `units` | `units`: one unit for each technology and bus. `type`: one for each fuel and unit type at a bus |
| `--storage` | `units` | `units`: one unit for each technology and bus. `bus`: one for each bus |
| `--restore-retired` | none | regions that keep the capacity GenX retired |
| `--firm` | none | a JSON file with the capacity each region must have |

Lists of regions are separated by commas, such as `ISONE,IESO`.

## goldbook

Rebuilds the table of in-service dates from the Gold Book, NYISO's yearly Load & Capacity Data report. You need it only
for a new edition of the book: the package has the table of the 2026 edition. The command `pdftotext` comes with
Poppler.

**Reads** the text of the book, written by `pdftotext -layout`.

**Writes** a table with each unit's zone, PTID (NYISO's number for the unit), name and in-service date.

```
pdftotext -layout 2026-Gold-Book-Public.pdf goldbook.txt
julia --project=. -m GenXTools goldbook goldbook.txt --out src/data/goldbook_2026_in_service.csv
```

| Argument | Default | What it sets |
|---|---|---|
| `text` | required | the text of the Gold Book |
| `--out` | required | the table to write |
