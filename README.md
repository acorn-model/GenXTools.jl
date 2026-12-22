# GenXTools.jl

GenXTools turns a GenX capacity-expansion solution for New York into the inputs of an
[ACORN](https://github.com/acorn-model/ACORN.jl) production-cost run.

## Purpose

GenX plans capacity for eight New York zones; ACORN dispatches individual units at the buses of a reduced network of New
York. From a GenX solution and a reference ACORN run (the run a new run starts from, such as ACORN's `test_run`), it
decides which units a run has, their size and their bus: it retires or copies gas units to match GenX's gas capacity,
and places GenX's wind, solar, offshore wind, storage, nuclear and hydrogen capacity at buses. It also writes hourly
limits on the ties to the neighboring systems from GenX's flows. For ACORN's option to represent ISO-NE, PJM and IESO by
their own load and generators, it writes those regions' units, load shares and monthly load factors. Hourly series that
depend on weather (wind, solar, hydro and load) come from other packages; `series` only copies stand-in wind and solar
series from the reference run.

## Journal reference

None yet.

## Data reference

GenXTools reads a GenX solution and an ACORN run, neither of which is in this repository:

- GenX results: a GenX case directory, or the combined tables of a modeling-to-generate-alternatives (MGA) study.
  [ny-energy-transition](https://github.com/vsrikrish/ny-energy-transition)'s `workflow/get_genx.sh` copies the
  least-cost Current Policy case and the study's MGA tables from two shared Google Drive folders, which need read
  access.
- An ACORN run: a run directory of [ACORN.jl](https://github.com/acorn-model/ACORN.jl), such as
  `runs/test_run`, and ACORN's weekly fuel prices.

`src/data/` holds the reference tables: New York's existing thermal fleet from
[nygrid2sienna](https://github.com/NatLabRockies/nygrid2sienna), New York's interface limits from NYISO's 2026 and 2020
Reliability Needs Assessments, unit in-service dates from NYISO's 2026 Gold Book, nuclear output floors, offshore wind
lease sites, and the maps from GenX's lines to ACORN's ties and interfaces.
[src/data/README.md](src/data/README.md) gives each table's sources and license.

## Installation

### Dependencies

The package needs Julia 1.12 or later. The versions below are those in `Manifest.toml`.

| Package | Version | Repository Link | DOI |
|---|---|---|---|
| ArgParse.jl | 1.2.0 | [carlobaldassi/ArgParse.jl](https://github.com/carlobaldassi/ArgParse.jl) | -- |
| CSV.jl | 1.3.0 | [JuliaData/CSV.jl](https://github.com/JuliaData/CSV.jl) | -- |
| DataFrames.jl | 1.8.3 | [JuliaData/DataFrames.jl](https://github.com/JuliaData/DataFrames.jl) | [10.18637/jss.v107.i04](https://doi.org/10.18637/jss.v107.i04) |
| JSON.jl | 1.13.4 | [JuliaIO/JSON.jl](https://github.com/JuliaIO/JSON.jl) | -- |
| XLSX.jl (optional) | 0.13.5 | [JuliaData/XLSX.jl](https://github.com/JuliaData/XLSX.jl) | -- |

XLSX.jl reads acorn-julia's `.xlsx` workbooks. It is a weak dependency, so `Pkg.instantiate()` does not install it;
install it in your default environment with `julia -e 'using Pkg; Pkg.add("XLSX")'`. Rebuilding the Gold Book table
also needs `pdftotext`, which comes with Poppler.

### Instructions

```
git clone https://github.com/acorn-model/GenXTools.jl.git
cd GenXTools.jl
julia --project=. -e 'using Pkg; Pkg.instantiate(); Pkg.test()'
```

To use a release, check out its tag, such as `v0.5.0`. As a submodule of another project, add the repository and
instantiate it from that project's root:

```
git submodule add https://github.com/acorn-model/GenXTools.jl.git GenXTools.jl
julia --project=GenXTools.jl -e 'using Pkg; Pkg.instantiate()'
```

## Getting Started

From this repository's root, the commands run as `julia --project=. -m GenXTools <command>` (from another project's
root, `--project=GenXTools.jl`), and each one's `--help` lists its options.

| Command | What it writes |
|---|---|
| `build` | a new run's generators and storage (`config/gen/`); with `--transmission`, also its interface and interconnect limits with GenX's transmission builds |
| `gas` | only the gas fleet (`thermal_config.csv`), matched to GenX's gas capacity |
| `series` | stand-in wind and solar series for a new run, copied from the nearest units of the reference run, with links to the year's other series |
| `ties` | hourly import and export limits for ACORN's ties, from GenX's flows |
| `neighbors` | the units, load shares and monthly load factors of ISO-NE, PJM_East, PJM_Rest and IESO (`config/neighbors/`), for ACORN's `"neighbors": "nodes"` |
| `goldbook` | the table of in-service dates, from NYISO's Gold Book |

These commands build a run from a GenX solution, starting from ACORN's `test_run`. `<ACORN.jl>` is the path to an
ACORN.jl checkout, `<run>` the new run's name and `<study>` an MGA study directory.

```
julia --project=. -m GenXTools build --genx <GenX case dir> \
    --cpa <study>/MGA_Combined_Results/CPA_downscaled_capacity_p3.csv \
    --run <ACORN.jl>/runs/test_run --out <ACORN.jl>/runs/<run> \
    --fuel-prices <ACORN.jl>/time_series/fuelPriceWeekly_2023.csv

julia --project=. -m GenXTools series --run <ACORN.jl>/runs/<run> --reference <ACORN.jl>/runs/test_run \
    --timeseries <ACORN.jl>/time_series/historical --year 1983 --out-dir <ACORN.jl>/runs/<run>/time_series

julia --project=. -m GenXTools ties --genx <GenX case dir> --run <ACORN.jl>/runs/<run> \
    --timeseries <ACORN.jl>/runs/<run>/time_series --year 1983 --norm-peak 31500 \
    --out-dir <ACORN.jl>/runs/<run>/time_series
```

`--norm-peak` is New York's reference load peak in MW, the median annual peak of the historical years' gross load.

`build` copies the reference run's `simulation.json` into the new run if it has none. Before running ACORN, set these
keys in it:

- `"sim_years"` to the year given to `series` and `ties` (1983 above), since they write series for that year only;
- `"tie_limits"` to `"tie_limits_{year}.csv"`, so that ACORN reads the hourly limits that `ties` writes (with
  `"neighbors": "nodes"`, it applies them to the Hydro-Québec ties only), or leave it at ACORN's default, `"rna2026"`,
  NYISO's limits;
- `"interface_limits"`, when `build` was given `--transmission`, to the value it prints: `"interfaceflow_limits.csv"`
  with `--interface-limits genx`, a CSV file or `--add-genx-builds`, so that ACORN reads the limits `build` wrote, and
  otherwise the table's name. Without `--transmission`, as in the commands above, leave it at ACORN's default,
  `"rna2026"`, which has `test_run`'s limits;
- `"thermal_formulation"` to one that lets units turn off, such as `"dispatch_no_min"` or `"basic_uc"`. Under the
  default, `"basic_dispatch"`, every gas unit that the GenX solution keeps would run in every hour.

Then set `RUN_NAME=<run>` and `TIMESERIES_DIR=<ACORN.jl>/runs/<run>/time_series` in ACORN.jl's `config.env` and run
`./run_simulation.sh`.

### Further documentation

- [docs/usage.md](docs/usage.md): the inputs, the main commands' methods and options, and the code layout;
- [docs/design.md](docs/design.md): how the siting and matching rules were chosen, and how they differ from
  acorn-julia's;
- [docs/parity.md](docs/parity.md): the checks against the package's earlier Python version;
- [src/data/README.md](src/data/README.md): the reference tables and their sources.

## Contribution Guidelines

Please report bugs in the repository's [GitHub issues](https://github.com/acorn-model/GenXTools.jl/issues), and
propose changes as pull requests. `julia --project=. -e 'using Pkg; Pkg.test()'` runs the tests. The parity tests fail
when a change alters any output of the parity cases; the pull request should then say why
([docs/parity.md](docs/parity.md)). The recorded outputs come from macOS on Apple silicon, so on another platform the
parity tests can also fail.

## API Reference

There is no documentation site yet. The main functions' docstrings give their method, inputs and outputs (in the Julia
REPL, `using GenXTools` and then `?GenXTools.build_run`); [docs/usage.md](docs/usage.md) lists the main functions by
file.

## License

The code is under the MIT license (`LICENSE`). Files in `src/data/` keep the licenses listed in that directory's
README.
