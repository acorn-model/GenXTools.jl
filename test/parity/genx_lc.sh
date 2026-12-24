#!/usr/bin/env bash
# Build the genx_lc run with GenXTools and compare every file with a build of the Python package genx_tools.
#
# The steps are those of a full run: build, then the load series and configs from NYLoadModel.jl, then series and
# ties, then the run's simulation.json, which is copied from <genx_lc simulation.json>. The Python build is made with
# the same steps by this repository's last Python version (src/genx_tools/, which commit 5a3e20e removed) and passed in
# as <python run>; compare.jl then reports each file as identical or not. genx_lc is the least-cost solution of the
# GenX case.
#
# Usage: test/parity/genx_lc.sh <ACORN.jl checkout> <genx_lc simulation.json> <GenX case dir> <CPA table>
#                               <load series dir> <python run> <out> [year]
#   <ACORN.jl checkout>     reference run runs/test_run, fuel prices and the historical series
#   <genx_lc simulation.json>  the options file to give the run
#   <load series dir>       NYLoadModel.jl's series for the year (load_<component>_<year>.csv), with the matching
#                           load_<component>_config.csv files in <load series dir>/../config
#   <out>                   run directory to write; outside this repository
# JULIA sets the Julia command (default julia), e.g. JULIA="julia +1.12" with juliaup.
set -euo pipefail
[ $# -ge 7 ] || { sed -n 10,17p "$0"; exit 2; }
ACORN=$1; SIMULATION=$2; GENX=$3; CPA=$4; LOAD=$5; PYTHON_RUN=$6; OUT=$7; YEAR=${8:-1983}
REPO=$(cd "$(dirname "$0")/../.." && pwd)
LOAD=$(cd "$LOAD" && pwd); LOAD_CONFIG=$(cd "$LOAD/../config" && pwd)
gx() { ${JULIA:-julia} --startup-file=no --project="$REPO" -m GenXTools "$@"; }

# --offshore-sites none: the Python package spread offshore wind like the other wind; --fleet: its fleet, before the
# heat rates of ten units were corrected
gx build --genx "$GENX" --cpa "$CPA" --run "$ACORN/runs/test_run" --out "$OUT" \
    --fuel-prices "$ACORN/time_series/fuelPriceWeekly_2023.csv" --offshore-sites none \
    --fleet "$REPO/test/parity/existing_thermal_fleet_python.csv"
mkdir -p "$OUT/time_series"
for c in baseline resstock comstock; do
    cp "$LOAD_CONFIG/load_${c}_config.csv" "$OUT/config/load/"
    ln -sfn "$LOAD/load_${c}_$YEAR.csv" "$OUT/time_series/load_${c}_$YEAR.csv"
done
gx series --run "$OUT" --reference "$ACORN/runs/test_run" --timeseries "$ACORN/time_series/historical" \
    --year "$YEAR" --out-dir "$OUT/time_series"
# --tie-map: the Python package's tie map (no fixed limits; the PJM_Rest lines split over three Sources);
# --genx-first-day: the Python package dated GenX's days on a 365-day year
gx ties --genx "$GENX" --run "$OUT" --timeseries "$OUT/time_series" --year "$YEAR" --norm-peak 31500 \
    --tie-map "$REPO/test/parity/genx_tie_map_python.csv" --genx-first-day 2001-01-01 --out-dir "$OUT/time_series"
cp "$SIMULATION" "$OUT/simulation.json"
${JULIA:-julia} --startup-file=no --project="$REPO" "$REPO/test/parity/compare.jl" "$PYTHON_RUN" "$OUT"
