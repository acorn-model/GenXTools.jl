# From a GenX solution to an ACORN run

This page builds an ACORN run from a GenX solution and runs it. Steps 1, 2, 5 and 6 are enough for a first run. The
others are optional. The [tutorial](../notebooks/tutorial.ipynb) goes through most of the same steps from Julia, with a
small synthetic GenX case.

You need:

- a GenX case directory, or the combined tables of a study with many GenX solutions ([Inputs](inputs.md));
- a checkout of [ACORN.jl](https://github.com/acorn-model/ACORN.jl). Its example, `runs/test_run`, is the *reference
  run* here: the run that a new run starts from.

In the commands, `<GenX case>` and `<ACORN.jl>` are the paths of those two folders and `<name>` is a name for the new
run. Run the commands of GenXTools from its repository root.

## 1. Build the run folder

```
julia --project=. -m GenXTools build --genx <GenX case> --run <ACORN.jl>/runs/test_run --out <ACORN.jl>/runs/<name>
```

This writes the generators and storage units to `<ACORN.jl>/runs/<name>/config/gen/`. It copies the reference run's
network, load tables and `simulation.json` if the new folder has none.

If you have a table of sites for GenX's new wind and solar, add `--cpa <table>`
([Inputs](inputs.md#sites-for-new-wind-and-solar)). GenX itself doesn't write this table. Each site then goes to the
nearest bus. Without the table, new wind and solar goes to the buses where the reference run has them.

`build` prints two things to look at:

- how the existing gas units were matched to GenX's gas capacity in each zone;
- where the capacity written differs from GenX's by more than 1 MW, and what was left out of the run.

`config/gen/capacity_check.csv` holds the full comparison. [How units are placed](placement.md) explains the rules.

## 2. Supply the hourly series

ACORN reads the hourly output of each wind, solar and hydro unit from files with one column per unit. The new wind and
solar units have new names, so the reference run's files don't fit them.

To test the run, copy the series of the reference run's nearest units:

```
julia --project=. -m GenXTools series --run <ACORN.jl>/runs/<name> --reference <ACORN.jl>/runs/test_run \
    --timeseries <ACORN.jl>/time_series/historical --year 1983 --out-dir <ACORN.jl>/runs/<name>/time_series
```

The copied series are for another site, in many cases in another part of the zone. Use them to check that a run works.

For a study, compute the series from weather:

- **Wind and solar**: `config/gen/sites.csv` lists each unit with its coordinates and size.
  [GridWeather.jl](https://github.com/acorn-model/GridWeather.jl) turns an hourly weather table for each site into
  capacity factors.
- **Load**: [NYLoadModel.jl](https://github.com/acorn-model/NYLoadModel.jl) can write load by zone; any other source
  works too.
- **Hydro**: the units keep the names of the reference run's plants, so its hydro series still fit.

The weather can come from any observed dataset or climate model. ACORN's
[inputs page](https://acorn-model.github.io/ACORN.jl/stable/inputs/) gives the name and columns of each file.

## 3. Add GenX's new transmission lines (optional)

Add `--transmission <GenX case>` to the `build` command. GenX's new lines to other regions then raise the ties' limits
in `external_interconnects.csv`. ACORN always uses those limits for Hydro-Québec's ties. It uses them for the other ties
only with fixed-price trade and the hourly limits of step 4. Do this before you run `ties`, which keeps every hourly
limit within these.

GenX's new lines inside New York do not change the interface limits by default, because NYISO's limits already include
the lines it expects to be in service. `--interface-limits` and `--add-genx-builds` change that
([Transmission](placement.md#transmission)).

`build` prints the value that ACORN's option `interface_limits` needs.

## 4. Limit the ties to GenX's flows (optional)

By default, ACORN may trade over each tie up to its limit. `ties` writes hourly limits from GenX's flows instead:

```
julia --project=. -m GenXTools ties --genx <GenX case> --run <ACORN.jl>/runs/<name> \
    --timeseries <ACORN.jl>/runs/<name>/time_series --year 1983 --out-dir <ACORN.jl>/runs/<name>/time_series
```

It matches each day of the year to one of GenX's representative days. If you run several years, give `--norm-peak` the
same value for all of them ([`ties`](commands.md#ties)).

## 5. Set ACORN's options

Edit `simulation.json` in the new run folder, or give an option on ACORN's command line as `option=value`. The names
are those of ACORN 1.6.0.

| Option | Set it to | When |
|---|---|---|
| `ny_nuclear_floor` | `1.0` | you want New York's nuclear units at full output, as in ACORN's own example. `build` writes a minimum of 60% (`floor_practice` = 0.6), which lets them run below full output |
| `tie_limits` | `"tie_limits_{year}.csv"` | you ran `ties` |
| `interface_limits` | the value that `build` printed | you gave `build` `--transmission` |
| `neighbors` | `"modeled"` | you ran `neighbors` (step 7) |
| `sim_years` | the years that have series | you start ACORN without naming the years |

Other options can stay at their defaults. In particular, the default `thermal_formulation`, `"full_load_dispatch"`, lets
each gas unit produce anything from zero to its capacity.

`simulation.json` comes from the reference run. If that run was set up for an older ACORN, it may hold options under
their old names. ACORN 1.6.0 still reads them, and prints a warning with each new name.

## 6. Check the run and run it

In the ACORN.jl checkout, check that the options are valid and no file is missing:

```
julia --project=. scripts/run.jl runs/<name> 1983 --series runs/<name>/time_series --check
```

Then run the first seven days with the free solver HiGHS:

```
julia --project=. scripts/run.jl runs/<name> 1983 --series runs/<name>/time_series solver=highs max_steps=7
```

Without `max_steps`, the whole year runs. Without `solver`, ACORN uses Gurobi, which needs a license. From Julia, the
same run is:

```julia
import ACORN
results = ACORN.run_year("runs/<name>", 1983; series_dir="runs/<name>/time_series", solver="highs", max_steps=7)
```

## 7. Give the neighbors their own generators (optional)

By default, ACORN trades with New England, PJM and Ontario at fixed prices (`neighbors: "fixed_price"`). With
`neighbors: "modeled"`, each has its own load and generators. The command `neighbors` writes those from GenX's zones
outside New York:

```
julia --project=. -m GenXTools neighbors --genx <GenX case> --run <ACORN.jl>/runs/<name> \
    --load-dir <ACORN.jl>/runs/<name>/time_series --years 1983
```

ACORN then also needs the neighbors' hourly load and the hourly output of their wind, solar and hydro units.
[Modeled neighbors](neighbors.md) covers the command and these files.

## Build a run from one of many solutions

A study that explores alternatives to GenX's least-cost solution (modeling to generate alternatives, MGA) has a
combined table with many solutions. Give the table to `--genx` and choose a solution. For example, for the `Min`
solution of iteration 7:

```
julia --project=. -m GenXTools build --genx <combined capacity table> \
    --mga Min --iter 7 --case <GenX case> --run <ACORN.jl>/runs/test_run --out <ACORN.jl>/runs/<name>
```

The table has no costs, so `--case` names a GenX case of the same study, for the nuclear units' cost.

For transmission, add the study's table of new lines and the case that holds `Network.csv`:

```
    --transmission <combined table of new lines> --network <GenX case>
```

`--mga` and `--iter` choose the solution in both tables. `ties` needs a full GenX case with hourly results, so it can't
read a combined table.
