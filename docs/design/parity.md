# Design: checks against the Python version

An earlier version of this package was written in Python. The Julia version was written to give the same files, so that
runs built before the change could be built again. This note says how that was checked, what differs on purpose, and
what to do when a parity test fails. Users of the package don't need it.

## The checks

For 26 files, the tests compare with recorded output of the Julia version, because the rules changed
([below](#differences-on-purpose)). Everything else is compared with the last Python version (`src/genx_tools/`, which
commit 5a3e20e removed, with numpy 2.5.5 and pandas 3.1.2), on macOS with Apple silicon.

**In `Pkg.test()`**: seven cases, in eleven commands, on a small synthetic GenX case and reference run
(`test/parity/fixture.jl` and `test/parity/cases.txt`). They cover random retirement, split zones, `--within-zone
anchor`, plant heat rates and fixed tie limits, and write 69 files and 10 links. `test/parity/python/manifest.txt` has
the SHA-256 hash of each file and the target of each link. The outputs under 64 kB are in `test/parity/python/` too, to
show what differs when a test fails.

**By hand**: `test/parity/genx_lc.sh` builds a run from a full-size GenX case with weather year 1983, and
`test/parity/compare.jl` compares its 37 files and links with a Python build. It needs files that are not in this
repository:

```
test/parity/genx_lc.sh <ACORN.jl checkout> <genx_lc simulation.json> <GenX case dir> <CPA table> \
    <load series dir> <python run> <out>
```

All files were the same, byte for byte, apart from the differences below.

## Options that restore the Python version's inputs

The checks give the commands four options, so that both versions start from the same tables:

| Option | Why |
|---|---|
| `build --offshore-sites none` | the Python version had no lease sites |
| `build --fleet test/parity/existing_thermal_fleet_python.csv` | the package's table has corrected heat rates and capacities for ten units ([design note](heat-rates.md)) |
| `ties --tie-map test/parity/genx_tie_map_python.csv --genx-first-day 2001-01-01` | the Python version had other limits for PJM's ties and dated GenX's days on a year of 365 days |

## Differences on purpose

| Output | Difference |
|---|---|
| `thermal_config.csv` | keeps the fitted no-load terms `HeatRateLM_0`, which the Python version set to 0 |
| `nuclear_config.csv` | has `COST_1`, `floor_practice` and `floor_engineering` |
| `thermal_config.csv`, `nuclear_config.csv`, `hydrogen_config.csv` | have `summer_mw` and `winter_mw` |
| `rating_temperatures.csv` | is new |
| the gas and nuclear tables and reports, `capacity_check.csv` | a unit is retired or copied only if that brings its pool closer to GenX's capacity. The Python version retired units until the excess was covered, and copied units until the shortfall was |
| `hydrogen_config.csv`, `hydrogen_report.csv` | where the matched gas units are retired units, they follow that change |
| `thermal_config.csv`, `capacity_check.csv` | have New York's biomass, which the Python version left out |
| the notes in `capacity_check.csv` | say why flexible demand is left out of the run |

The manifest and the copies hold the Julia version's output for the 26 files that the new retirement and copying rules
change. Four of them also have the biomass units. The tests remove the rating columns and `rating_temperatures.csv`
before they compare; `test/test_ratings.jl` tests those. `genx_lc.sh` does not remove them, and reports the files as
different.

With one seed, the two versions draw the same gas units until a pool draws a different number of times. The pools after
it can then draw other units.

## How the outputs match byte for byte

- **Random draws**: `src/nprandom.jl` implements numpy's `default_rng(seed)`: the PCG64 generator, its seeding, and the
  methods `permutation` and `integers`.
- **Sums** are taken in numpy's and pandas' order, which can change the last bit of a result and so a rounded number in
  a file. A column's sum is pairwise. A sum by group is the group's first value plus the pairwise sum of the rest if the
  rows are sorted by group and no value is missing, and a Kahan sum otherwise. This is pandas 3.1.2's choice, and other
  versions may differ in the last digits.
- **Distances** call the C library's `sin`, `cos` and `asin`, as numpy does on macOS. Julia's own differ in the last bit
  for 3 to 4% of the arguments in the range used here (`sin` and `cos`) and for 0.8% (`asin`).
- **Numbers** are written in Python's shortest form (`1e-05`), or with the fixed decimals that the Python version used
  (`%.1f`, `%.2f`, `%.4f`).

The recorded outputs hold for macOS on Apple silicon. A build on Linux has not been compared, so the parity tests may
fail there.

## When a parity test fails

A parity test fails when a change alters any output of the parity cases. If you meant to change the output, replace the
entries in the manifest and the copies with the new output, and say in the pull request which files changed and why.
`test/parity/record_python.sh` would put the Python version's files back instead.

## The `neighbors` command

The Python version had no `neighbors` command, so these checks don't cover it. `test/test_neighbors.jl` tests it.
