# Parity with the Python version

GenXTools was first a Python package.

The Julia version was checked against the last Python version (`src/genx_tools/` at commit 92ee7df, with numpy 2.5.5
and pandas 3.1.2) on macOS on Apple silicon. On the cases below it writes the same bytes, not just numbers within a
tolerance, because it repeats the Python version's random draws, sums, trigonometric functions and number formats:
- random draws (gas retirement with `build --gas-method random` or `gas --method random`, duplicated gas units and the
  gas units sampled for hydrogen) are numpy's `default_rng(seed)` draws: `src/nprandom.jl` implements numpy's PCG64
  generator, its SeedSequence seeding and the `permutation` and `integers` methods, so with the same seed the Julia
  version picks the units the Python version picked until a pool's gas duplication draws a different number of times
  (below);
- sums are taken in the order numpy and pandas take them: a column's sum is pairwise, a row's sum adds the columns in
  order, and a sum by group is its first value plus the pairwise sum of the rest when the rows are sorted by group and
  hold no NaN, and a Kahan sum otherwise, as pandas 3.1.2 chooses;
- great-circle distances call the C library's `sin`, `cos` and `asin`, as numpy does on macOS; for arguments in the
  range of the genx_lc build's distance computations, Julia's own `sin` and `cos` differ from them in the last bit for
  3 to 4% of arguments, and `asin` for 0.8%;
- tables are written as pandas' `to_csv` writes them, with floats in Python's shortest-repr notation or in the
  fixed-decimal formats (`%.1f`, `%.2f`, `%.4f`) the Python version gave some files.

Two sets of checks back this up:
- `Pkg.test()` runs seven cases, in eleven commands, on a small synthetic GenX case and reference run
  (`test/parity/fixture.jl` and `cases.txt`), including random retirement, split combined zones, anchor siting, plant
  heat rates and fixed tie caps. They write 69 files and 10 links. Each file has the SHA-256 of the Python version's
  file, apart from the files that the departures below change, and each link the same target
  (`test/parity/python/manifest.txt`, written by `test/parity/record_python.sh`, which also copies the outputs under
  64 kB into `test/parity/python/`, to show what differs when a test fails).
- `test/parity/genx_lc.sh` builds the genx_lc run (the least-cost Current Policy solution with its CPA table, weather
  year 1983) as ny-energy-transition's `workflow/build_run.sh` does, and `test/parity/compare.jl` compares it file by
  file with a Python build. All 37 files and links are identical, apart from the files that the departures below
  change: the 15 files of `config/gen/`, 6 of `config/grid/` and 4 of `config/load/`, `simulation.json`, the wind,
  solar, tie-limit, tie-limit summary, day-map and borrowed-series files in `time_series/`, and the run's five links
  to hydro and load series (two in ACORN.jl, three from NYLoadModel.jl). `genx_lc.sh` takes, in order, an ACORN.jl
  checkout, ny-energy-transition's `runs/genx_lc/simulation.json`, the GenX case directory, the CPA table,
  NYLoadModel.jl's series directory, the Python build and the directory to write:

```
test/parity/genx_lc.sh <ACORN.jl checkout> <genx_lc simulation.json> <GenX case dir> <CPA table> \
    <load series dir> <python run> <out>
```

Both checks build with `--offshore-sites none`, because the Python version had no lease sites and spread offshore wind
over each pool's buses like the other wind. They run `ties` with `--tie-map test/parity/genx_tie_map_python.csv`, the
Python version's tie map, which caps HTP and Linden VFT at 0 and splits the PJM_Rest lines over three PJM Sources,
Ramapo's included, and with `--genx-first-day 2001-01-01`, since the Python version dated GenX's days on a 365-day
year; GenX's year is 2012, the default.

Both checks also build with `--fleet test/parity/existing_thermal_fleet_python.csv`, the fleet table as the Python version had
it. The package's own table has corrected heat rates for ten units (`src/data/README.md`), so a build without the option
gives those units different heat rates from the Python version's. `test/test_gas.jl` checks the package's table against the Python version's, and the
corrected combined cycles against their EIA-923 heat rates.

Two files depart from the Python version on purpose. `thermal_config.csv` keeps the fleet's fitted no-load terms
(`HeatRateLM_0`), which the Python version set to 0, and `nuclear_config.csv` has `COST_1`, `floor_practice` and
`floor_engineering` columns, which the Python version did not write. The parity manifest and the copies in
`test/parity/python/` hold the Julia version's six `thermal_config.csv` files and two `nuclear_config.csv` files, with
those columns, and `genx_lc.sh` reports `config/gen/thermal_config.csv` and `config/gen/nuclear_config.csv` as
different. The fixture's GenX case has the `resources/Thermal.csv` and `system/Fuels_data.csv` that `build` reads for
the nuclear costs.

`build` also writes some things that the Python version did not: the columns `summer_mw` and `winter_mw`, the last two
of `thermal_config.csv`, `nuclear_config.csv` and `hydrogen_config.csv`, and the file `rating_temperatures.csv`.
`test/test_parity.jl` removes them before it compares the files, and `test/test_ratings.jl` tests them. `genx_lc.sh`
does not remove them, so it also reports `hydrogen_config.csv` as different and `rating_temperatures.csv` as extra.

Gas retirement, gas duplication and nuclear retirement differ from the Python version's (`docs/design.md`, "Rules added
while implementing"). A gas or nuclear unit is retired, or a drawn gas unit copied, only if that brings its pool closer
to GenX's capacity; the Python version retired units until the excess was covered and copied drawn units until the
shortfall was covered. With a given seed the draws are the Python version's until a pool first draws a different number
of times, more where a drawn unit is not copied and fewer where copying stops before the Python version's last draw, and
the pools after it can then draw other units. The parity manifest and the copies in `test/parity/python/` hold the Julia
version's outputs for the 26 files these change: `thermal_config.csv`, `thermal_config_matching.csv` and
`thermal_config_retired.csv` in the six cases that match gas, `capacity_check.csv`, `nuclear_config.csv` and
`nuclear_report.csv` in `default` and `variant`, and `hydrogen_config.csv` and `hydrogen_report.csv` in `variant`, whose
hydrogen units take the heat rate of the retired gas units. They were written by running the cases of `cases.txt` with
this version and replacing those entries and copies; `record_python.sh` would put the Python version's back. In genx_lc
the changes alter the three thermal files, `capacity_check.csv` and `hydrogen_report.csv`.

`capacity_check.csv`'s notes also differ. The Python version wrote "not modeled in sienna_ny" for both biomass and
flexible demand. The Julia version writes "left out because it is small" for biomass and "ACORN can shift EV and
heat-pump load instead" for flexible demand, since ACORN's `flexible_demand` option lets the model shift part of the EV
and residential heat-pump load in place of GenX's flexible-demand capacity. The copies of the two `capacity_check.csv`
files in `test/parity/python/` hold these notes, and the parity manifest holds their hashes.

On macOS on Apple silicon, numpy's `sin`, `cos` and `asin` give the C library's results, which the Julia version calls,
so the recorded outputs hold for that platform; a build on Linux has not been compared. The Julia version's sums by
group follow pandas 3.1.2, so a Python build with another pandas version can differ from the recorded outputs in the
last digits.

`neighbors` does not come from the Python package. It ports `neighbors.py`, a script written for a set of 61 test runs
(the least-cost solution and the Min and Max solutions at Iter 1 to 30 of the inputs_p3 base study). On those runs, with
load series from 1982 to 2019, it wrote the same six files as the script, byte for byte. Two rules in `docs/design.md`
("PJM_East and PJM_Rest" and "Neighbors' hydrogen") make its output differ from the script's: PJM_East and PJM_Rest are
separate regions, where the script summed them as PJM, and hydrogen units take their heat rates and costs from the GenX
case. The script and the comparison are not in this repository.
