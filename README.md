# GenXTools.jl

[![Documentation, latest version](https://img.shields.io/badge/docs-stable-blue.svg)](https://acorn-model.github.io/GenXTools.jl/stable/)
[![Documentation, main branch](https://img.shields.io/badge/docs-dev-blue.svg)](https://acorn-model.github.io/GenXTools.jl/dev/)
[![Tests](https://github.com/acorn-model/GenXTools.jl/actions/workflows/tests.yml/badge.svg?branch=main)](https://github.com/acorn-model/GenXTools.jl/actions/workflows/tests.yml)
[![Coverage](https://codecov.io/gh/acorn-model/GenXTools.jl/branch/main/graph/badge.svg)](https://codecov.io/gh/acorn-model/GenXTools.jl)

GenXTools turns a [GenX](https://github.com/GenXProject/GenX.jl) solution for New York into the input tables of
[ACORN](https://github.com/acorn-model/ACORN.jl), an hourly production-cost model of the state's grid. GenX, a
capacity-expansion model, chooses how much of each technology to build in each zone. ACORN needs individual units, each
at a bus of its network. GenXTools makes that translation. Use it if you have a GenX solution for New York and want to
see how it operates hour by hour in ACORN.

## Inputs and outputs

| You give it | It writes |
|---|---|
| GenX's capacity by zone and technology, and its nuclear costs | the run's generators and storage units: name, bus and size, and for thermal units heat rate, ramp limits and cost |
| a table of sites for new wind and solar (optional; GenX itself doesn't write it) | those units at the buses nearest the sites |
| GenX's new transmission lines (optional) | the run's limits on interfaces (groups of lines between New York's zones) and ties (lines to other regions) |
| GenX's hourly flows to other regions (optional) | hourly import and export limits on New York's ties |
| GenX's capacity outside New York (optional) | the generators of New England, PJM and Ontario, and how each region's load is split over its buses |
| an existing ACORN run, such as its `runs/test_run` | copies of its network, load tables and options |

The solution must use the GenX zones that this package knows: eight in New York (A, B, C&E, D, F, G-I, J and K) and
five outside it ([Inputs](docs/inputs.md#zones)).

## How `build` makes a run

`build` makes a new run folder from a GenX solution and an existing run, the *reference run*. For each kind of
resource it decides which units the new run has, how large they are and where they connect:

- **Natural gas**: it starts from New York's 111 existing gas units. In each GenX zone it retires whole units, oldest
  first, or copies some, as long as each step brings the zone's gas capacity closer to GenX's. It leaves out every
  existing oil, kerosene and coal unit.
- **Nuclear**: existing reactors are kept or retired by the same rule. New nuclear becomes one unit in each zone, or
  several whose sizes are drawn from existing reactors.
- **Wind and solar**: each site for new capacity goes to the nearest bus in its zone. Existing capacity, and
  new capacity without a table of sites, is spread like the reference run's wind and solar.
- **Offshore wind**: it goes to the lease sites of the projects that connect to New York City and Long Island.
- **Storage, distributed solar and hydrogen**: each zone's capacity is spread over its buses in proportion to load.
- **Biomass**: each zone's capacity becomes one steam unit in each of its NYISO zones, at the bus with the most load.
- **Hydro and pumped storage**: the reference run's plants, scaled to GenX's capacity.

A table, `capacity_check.csv`, compares the run's capacity with GenX's in each zone. GenX's flexible demand is left out
of the run, and the table says so.

GenXTools makes no weather or load data. Hourly wind and solar output can come from
[GridWeather.jl](https://github.com/acorn-model/GridWeather.jl) and load from
[NYLoadModel.jl](https://github.com/acorn-model/NYLoadModel.jl), or from any other source in ACORN's format. To try a
run before you have those series, `series` copies the wind and solar series of the reference run's nearest units.

## Installation

GenXTools needs Julia 1.12 or later.

```
git clone https://github.com/acorn-model/GenXTools.jl.git
cd GenXTools.jl
julia --project=. -e 'using Pkg; Pkg.instantiate()'
```

## Example

The tests include a small synthetic GenX case and a matching reference run. Its numbers are made up. These commands
write both to `example/` and build a run from them:

```
julia --project=. -e 'include("test/parity/fixture.jl"); Fixture.write_fixture("example", "test/data")'
julia --project=. -m GenXTools build --genx example/genx --run example/reference --out example/run
```

The new tables are in `example/run/config/gen/`. `build` also prints how the existing gas units were matched in each
zone, and where the capacity written differs from GenX's. [How units are placed](docs/placement.md) explains the rules.

With your own GenX solution, start from the example run of an ACORN.jl checkout:

```
julia --project=. -m GenXTools build --genx <GenX case> --run <ACORN.jl>/runs/test_run --out <ACORN.jl>/runs/<name>

julia --project=. -m GenXTools series --run <ACORN.jl>/runs/<name> --reference <ACORN.jl>/runs/test_run \
    --timeseries <ACORN.jl>/time_series/historical --year 1983 --out-dir <ACORN.jl>/runs/<name>/time_series
```

Then, in the ACORN.jl checkout, run the first week with the free solver HiGHS:

```
julia --project=. scripts/run.jl runs/<name> 1983 --series runs/<name>/time_series solver=highs max_steps=7
```

[From a GenX solution to an ACORN run](docs/running.md) covers the optional steps and the ACORN options to set.

## Commands

Each command runs as `julia --project=. -m GenXTools <command>`. [Commands](docs/commands.md) describes the options.

| Command | What it writes |
|---|---|
| `build` | a new run folder, with its generators and storage |
| `gas` | only the table of gas units |
| `series` | stand-in wind and solar series for a new run |
| `ties` | hourly limits on New York's ties, from GenX's flows |
| `neighbors` | the generators and load shares of New England, PJM and Ontario |
| `goldbook` | the in-service dates of New York's units, from the text of NYISO's Gold Book |

## GenXTools and ACORN

GenX is one possible source of an ACORN run. ACORN reads CSV tables, so another model, a script or a person can write
them instead. GenXTools doesn't need ACORN.jl to be installed: it reads and writes ACORN's files, and only needs a run
folder to start from.

## Documentation

The [documentation site](https://acorn-model.github.io/GenXTools.jl/stable/) has these pages and an [API
reference](https://acorn-model.github.io/GenXTools.jl/stable/api/) for the functions you can call from Julia.

- [Tutorial](notebooks/tutorial.ipynb): a notebook that builds a run from a small synthetic case and checks it.
- [From a GenX solution to an ACORN run](docs/running.md): the steps, and the ACORN options to set.
- [Commands](docs/commands.md): what each command reads and writes, its options and an example.
- [Inputs](docs/inputs.md): the GenX files and columns, the reference run and the package's own tables.
- [How units are placed](docs/placement.md): which units a run gets, their size and their bus.
- [Modeled neighbors](docs/neighbors.md): generators and load for New England, PJM and Ontario.
- [Outputs](docs/outputs.md): every file the commands write, with its columns.
- [Reference tables](src/data/README.md): the tables that the package ships, with their sources.
- Design notes, in `docs/design/`: the reasoning behind the [placement of units](docs/design/siting.md), the [corrected
  heat rates](docs/design/heat-rates.md), the [ties and interface limits](docs/design/transmission.md) and the [modeled
  neighbors](docs/design/neighbors.md), and the [checks against the earlier Python version](docs/design/parity.md).

## Sources and license

The existing thermal units come from [nygrid2sienna](https://github.com/NatLabRockies/nygrid2sienna). Unit ages,
interface limits, offshore wind sites and other tables come from NYISO, the U.S. Energy Information Administration,
NYSERDA and the Bureau of Ocean Energy Management. [Reference tables](src/data/README.md) lists every source.

To report a bug or propose a change, open an issue or a pull request at https://github.com/acorn-model/GenXTools.jl.

GenXTools.jl is licensed under the MIT License (`LICENSE`). The files in `src/data/` keep the licenses listed there.
