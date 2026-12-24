# Modeled neighbors

ACORN can represent New England, PJM and Ontario by their own load, generators and storage
(`neighbors: "modeled"`). The command `neighbors` writes the tables for this from GenX's zones outside New York. ACORN's
[page on neighbors](https://acorn-model.github.io/ACORN.jl/stable/neighbors/) explains when to use this instead of
trade at fixed prices.

The run folder must exist before you start, for example from [`build`](commands.md#build):

```
julia --project=. -m GenXTools neighbors --genx <GenX case> --run <ACORN.jl>/runs/<name> \
    --load-dir <ACORN.jl>/time_series/historical --years 1983
```

This writes six tables to the run's `config/neighbors/` ([Outputs](outputs.md#configneighbors)). To use them:

1. Set ACORN's option `neighbors` to `"modeled"`.
2. Put the neighbors' hourly series in the run's series folder:

| File | Can be made with |
|---|---|
| `neighbor_load_<year>.csv` | [NYLoadModel.jl](https://github.com/acorn-model/NYLoadModel.jl) |
| `neighbor_wind_<year>.csv`, `neighbor_solar_<year>.csv` | [GridWeather.jl](https://github.com/acorn-model/GridWeather.jl), at the units' coordinates in `renewable_config.csv` |
| `neighbor_hydro_<year>.csv` | another source: an hourly capacity factor for each unit of `hydro_config.csv` |

Wind, solar and hydro series are needed only if the table has units of that kind.

Hydro-Québec has no generators in either representation. ACORN trades with it at a fixed price or on a schedule.

## Regions and buses

| Region | GenX zone | ACORN's buses |
|---|---|---|
| `ISONE` | 1, `NENG_Rest` | 21, 29, 35 |
| `IESO` | 13 | 100, 102, 103 |
| `PJM_East` | 10 | 124, 125 |
| `PJM_Rest` | 11 | 132, 134, 138 |

In the run's `bus_config.csv`, each of these buses must have its region as its zone. ACORN's `runs/test_run` has this.

A region's load and units are split over its buses in proportion to the ratings of their lines to New York. A bus
without a line to New York, such as 132, gets nothing. To set the split yourself, give `--bus-shares` a table:

```
region,bus_id,share
PJM_Rest,132,0.2
PJM_Rest,134,0.4
PJM_Rest,138,0.4
```

The shares of each region in the table must sum to 1. Regions that are not in it keep the default. The numbers here
are only an example.

## Units

GenX's technologies become ACORN's units as follows. Capacity of 0.5 MW or less is dropped.

| Technology in GenX | Heat rate, MMBtu/MWh | Cost |
|---|---|---|
| existing gas combined cycle | 7.2 | the region's gas price times the heat rate |
| new gas combined cycle | 6.4 | the region's gas price times the heat rate |
| new gas combined cycle with carbon capture | 7.5 | the region's gas price times the heat rate |
| existing gas combustion turbine or steam turbine | 10.5 | the region's gas price times the heat rate |
| new gas combustion turbine | 9.7 | the region's gas price times the heat rate |
| coal | 10.2 | New York's coal price times the heat rate |
| biomass | 13.5 | 35 $/MWh |
| nuclear | GenX's | GenX's fuel price times the heat rate, plus variable operating and maintenance cost |
| hydrogen | GenX's | GenX's hydrogen price times the heat rate |

- The heat rates that aren't GenX's, and biomass's cost, are assumptions of the package without a published source.
- The gas price is a column of ACORN's fuel price file: `NG_K` (Long Island) for New England and `NG_A2E` (zones A to E)
  for the other regions. From Julia, `build_neighbors` takes other columns with the argument `fuel_columns`.
- Thermal units have no minimum output in `Pmin`, and can go from zero to full output in 10 minutes.
- Nuclear units have the minimum outputs `floor_practice` and `floor_engineering`. New England's and PJM's are 0.6 and
  0.5. Ontario's are 0.6 for engineering, and for practice an average, weighted by capacity, of 0.6 for 6,300 MW and
  0.97 for the rest.
- Storage keeps GenX's power and energy. If GenX gives no energy, pumped storage gets 8 hours and batteries 4.
- Rooftop solar and flexible demand are left out, and the command prints how much.

A solution with nuclear or hydrogen outside New York needs `--case <GenX case>` if `--genx` is a combined table, because
the table has no heat rates or prices.

A region can have many units, one for each technology at each bus. Two options make the model smaller:

- `--thermal type` merges the units of one fuel and type at a bus. Capacity is summed, and heat rates and costs are
  averaged by capacity. Gas steam turbines are merged with the combustion turbines. The new units are named like
  `ISONE_gas_cc_21`.
- `--storage bus` merges all storage at a bus into one unit, named like `PJM_Rest_storage_134`.

## Load growth

ACORN reads the neighbors' hourly load at the level of 2019 and multiplies it by a factor for each month, from
`monthly_factors.csv`. `--growth` sets where the factors come from:

| Value | Each region's factors | Needs |
|---|---|---|
| `ny` (default) | New York's: its load in the run over its baseline load, by month | `--load-dir`, `--years` |
| `efs` | New York's, scaled by the region's growth relative to New York's in a scenario of the Electrification Futures Study (EFS). Ontario, which EFS does not cover, keeps New York's | the same, and `--efs-dir` |
| `genx` | the region's demand in GenX over its load in 2012 weather, by month | `--case` or a case directory, and `--neighbor-load` |

New York's factors leave out electric vehicles in both `ny` and `efs`. ACORN can add the neighbors' vehicles as a series
of their own, with its option `neighbor_ev`.

`efs` reads files named `efs_<electrification>_<technology>_<state>.csv`, which NYLoadModel.jl's command `download-efs`
writes. The states are Connecticut, Massachusetts, Maine, New Hampshire, Rhode Island and Vermont for New England; New
Jersey, Delaware and Maryland for `PJM_East`; and Pennsylvania, Ohio, West Virginia, Virginia and Illinois for
`PJM_Rest`. New York's file is needed too.

`genx` needs:

- GenX's demand for all 8,760 hours of the year, in `system/Demand_data.csv`;
- the neighbors' load in 2012 weather, `neighbor_load_2012.csv`, because 2012 is the weather year of GenX's demand.

With `genx`, the neighbors' load in 2012 weather has GenX's energy in every month. Other weather years get the same
factors, and so keep their own variation with temperature. GenX's demand already includes charging of electric vehicles,
so leave `neighbor_ev` off.

A factor also scales the difference between high and low hours. If the growth is steady through the day, such as that of
industry or data centers, name the region in `--additive-growth`. Its growth then becomes a constant MW in each month,
in the column `add_mw`:

```
    --growth genx --case <GenX case> --neighbor-load <folder>/neighbor_load_2012.csv --additive-growth IESO
```

`--load-dir` and `--years` must still be given with `genx`, although they are not used.

## Capacity in a region

Two options change a region's capacity from GenX's solution.

**`--restore-retired IESO`** gives a region's resources back the capacity that GenX retired. Use it when GenX could
retire units in a region but not build new ones, so that solutions differ only in what they retire.

**`--firm <file>`** adds combustion turbines to a region until its capacity meets a requirement. The file is JSON, with
an entry for each region and these keys:

| Key | Holds |
|---|---|
| `requirement_mw` | the capacity credit the region needs in every season, MW |
| `credit` | for each season, the credit of each kind of resource, as a fraction of its capacity |
| `credit_mw` (optional) | for each season, a fixed credit in MW: for a kind of resource in place of its fraction, or for something outside the solution, such as imports |
| `fuel` (optional) | the turbines' fuel: `gas` (default), `hydrogen` or `rng` (renewable natural gas) |
| `fuel_price` | $/MMBtu; required for `rng`. For `hydrogen` the default is the GenX case's price. Not allowed for `gas` |

The kinds are `nuclear`, `gas`, `hydrogen`, `biomass`, `coal`, `wind`, `solar`, `hydro` and `storage`. Every season
needs a credit for `gas`, and a `credit` or `credit_mw` for each kind that the region has in GenX's solution. This
example has made-up numbers:

```json
{"IESO": {"requirement_mw": 20000,
          "fuel": "gas",
          "credit": {"summer": {"nuclear": 0.9, "gas": 0.9, "wind": 0.1, "solar": 0.3, "storage": 0.5},
                     "winter": {"nuclear": 0.9, "gas": 0.9, "wind": 0.3, "solar": 0.0, "storage": 0.5}},
          "credit_mw": {"summer": {"hydro": 5000}, "winter": {"hydro": 5500}}}}
```

The turbines cover the largest shortfall of any season, rounded up to a whole MW. They are split over the region's buses
like its load, have a heat rate of 9.7 MMBtu/MWh and are named like `IESO_added_gas_ct_102`. `--thermal type` doesn't
merge them.

The [design notes](design/neighbors.md) give the reasons for these choices.
