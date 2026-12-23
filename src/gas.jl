# Write an ACORN run's thermal_config.csv: the existing NY gas units, retired or duplicated within each GenX zone until
# its gas capacity matches a GenX solution. The method is in the docstring of `build_gas`.

const ACORN_COLUMNS = ["Name", "PTID", "zone", "UnitType", "FuelType", "Latitude", "Longitude", "Pmax", "Pmin",
                        "maxRampAgc", "maxRamp10", "maxRamp30", "maxRamp60", "HeatRateLM_1", "HeatRateLM_0",
                        "HeatRateLM_R2", "HeatRateQM_2", "HeatRateQM_1", "HeatRateQM_0", "HeatRateQM_R2", "useQM",
                        "fid", "bus_id", "HubDist", "starttime", "heat_rate", "COST_1"]
const METHODS = ("oldest_first", "highest_cost_first", "lowest_cost_first", "largest_first", "smallest_first",
                 "random")

"""nygrid2sienna's mapping from NYISO zone to gas-price column (ACORN's parsing_utils.jl `_fuel_price_column`)."""
function gas_price_column(zone::AbstractString)
    zone in ("F", "G", "H", "I") && return "NG_F2I"
    return get(Dict("J" => "NG_J", "K" => "NG_K"), zone, "NG_A2E")
end

"""
    read_fleet(path=nothing; fuel_prices=nothing)

The existing thermal fleet (default: the package's src/data/existing_thermal_fleet.csv), with zone and bus_id columns,
unique names (a duplicated name gets _<PTID>), heat_rate = HeatRateLM_1, and COST_1 (\$/MWh) = HeatRateLM_1 x the mean
weekly gas price of the unit's zone in `fuel_prices` (NaN for units on other fuels), or the heat rate without
`fuel_prices`. HeatRateLM_0, the no-load term of the fitted heat-rate curve (MMBtu/h), is kept as the table gives it;
38 of the default fleet's 227 are negative.
"""
function read_fleet(path=nothing; fuel_prices=nothing)
    f = read_table(something(path, joinpath(DATA, "existing_thermal_fleet.csv")); types=Dict("Zone" => String))
    rename!(f, "Zone" => "zone", "BusId" => "bus_id")
    f.zone = String.(strip.(pystr.(f.zone)))
    f.Name = String.(pystr.(f.Name))
    counts = Dict{String, Int}()
    foreach(n -> counts[n] = get(counts, n, 0) + 1, f.Name)
    f.Name = [counts[n] > 1 ? "$(n)_$(p)" : n for (n, p) in zip(f.Name, f.PTID)]
    allunique(f.Name) || error("unit names must be unique")
    f.heat_rate = f.HeatRateLM_1
    if fuel_prices !== nothing
        p = read_table(fuel_prices)
        price = Dict(c => np_mean(p[!, c]) for c in names(p) if c != "TimeStamp")
        f.COST_1 = [ft == "Natural Gas" ? hr * price[gas_price_column(z)] : NaN
                    for (ft, hr, z) in zip(f.FuelType, f.HeatRateLM_1, f.zone)]
    else
        f.COST_1 = Float64.(f.HeatRateLM_1)
    end
    return f
end

# Python's difflib.SequenceMatcher(None, a, b).ratio(), for strings shorter than 200 characters (where difflib's
# "popular element" heuristic does not apply and no element is junk).
function longest_match(a, b, b2j, alo, ahi, blo, bhi)
    besti, bestj, bestsize = alo, blo, 0
    j2len = Dict{Int, Int}()
    for i in alo:(ahi - 1)
        newj2len = Dict{Int, Int}()
        for j in get(b2j, a[i + 1], Int[])
            j < blo && continue
            j >= bhi && break
            k = newj2len[j] = get(j2len, j - 1, 0) + 1
            k > bestsize && ((besti, bestj, bestsize) = (i - k + 1, j - k + 1, k))
        end
        j2len = newj2len
    end
    return besti, bestj, bestsize
end

"""The similarity of two strings as Python's `difflib.SequenceMatcher(None, a, b).ratio()` computes it."""
function sequence_ratio(a::AbstractString, b::AbstractString)
    a, b = collect(a), collect(b)
    length(b) >= 200 && error("sequence_ratio follows difflib only for strings shorter than 200 characters")
    b2j = Dict{Char, Vector{Int}}()
    for (j, c) in enumerate(b)
        push!(get!(b2j, c, Int[]), j - 1)
    end
    matched, queue = 0, [(0, length(a), 0, length(b))]
    while !isempty(queue)
        alo, ahi, blo, bhi = pop!(queue)
        i, j, k = longest_match(a, b, b2j, alo, ahi, blo, bhi)
        k == 0 && continue
        matched += k
        alo < i && blo < j && push!(queue, (alo, i, blo, j))
        i + k < ahi && j + k < bhi && push!(queue, (i + k, ahi, j + k, bhi))
    end
    total = length(a) + length(b)
    return total == 0 ? 1.0 : 2.0 * matched / total
end

"""
    add_in_service(fleet; dates_path=nothing, aliases_path=nothing)

A copy of `fleet` with each unit's in-service date (column in_service) from the 2026 Gold Book, or `missing` where
neither the unit's PTID nor its alias is in the table. Where one PTID covers units with different dates, the unit
takes the date of the Gold Book unit whose name is most similar (difflib's ratio, the first on ties).
"""
function add_in_service(fleet::AbstractDataFrame; dates_path=nothing, aliases_path=nothing)
    gb = read_table(something(dates_path, joinpath(DATA, "goldbook_2026_in_service.csv"));
                    types=Dict("in_service" => Date))
    aliases = read_table(something(aliases_path, joinpath(DATA, "goldbook_ptid_aliases.csv")))
    alias = Dict(zip(aliases.fleet_PTID, aliases.goldbook_PTID))
    by_ptid = Dict(k => gb[gb.PTID .== k, :] for k in unique(gb.PTID))
    dates = Union{Missing, Date}[]
    for (name, ptid) in zip(fleet.Name, fleet.PTID)
        g = get(by_ptid, ptid, nothing)
        g === nothing && haskey(alias, ptid) && (g = get(by_ptid, alias[ptid], nothing))
        if g === nothing
            push!(dates, missing)
        elseif length(unique(skipmissing(g.in_service))) == 1
            push!(dates, g.in_service[1])
        else
            similarity = [sequence_ratio(lowercase(string(name)), lowercase(u)) for u in g.goldbook_name]
            push!(dates, g.in_service[argmax(similarity)])
        end
    end
    out = copy(fleet)
    out.in_service = dates
    return out
end

"""Gas capacity (MW) per GenX zone in one GenX solution, times `scale`."""
function genx_gas_targets(genx::AbstractString; scale::Real=1.0, case_id=nothing, iteration=nothing, mga=nothing)
    cap = read_capacity(genx; case_id, iteration, mga)
    return Dict(z => scale * mw for (z, mw) in capacity_by_zone(cap, "natural_gas"))
end

"""acorn-julia's split_combined_zones: share a combined zone's target by existing gas capacity."""
function split_combined_zones(targets::AbstractDict, fleet::AbstractDataFrame)
    gas = fleet[fleet.FuelType .== "Natural Gas", :]
    existing_by_zone = group_sum_dict(gas.zone, gas.Pmax)
    out = Dict{String, Float64}()
    for (z, cap) in targets
        parts = get(COMBINED, z, [z])
        existing = [Float64(get(existing_by_zone, p, 0.0)) for p in parts]
        share = np_sum(existing) > 0 ? existing ./ np_sum(existing) : fill(1 / length(parts), length(parts))
        for (p, s) in zip(parts, share)
            out[p] = cap * s
        end
    end
    return out
end

"""Row order in which `match_gas` retires a pool's units."""
function retirement_order(units::AbstractDataFrame, method::AbstractString, rng)
    n = nrow(units)
    method == "random" && return NPRandom.permutation(rng, n) .+ 1
    stable = Base.Sort.DEFAULT_STABLE
    if method == "oldest_first"                     # missing (no Gold Book date) sorts first
        return sortperm(collect(units.in_service); alg=stable, lt=(x, y) -> ismissing(x) ? !ismissing(y) :
                                                                         !ismissing(y) && x < y)
    end
    nan_last(rev) = (x, y) -> isnan(x) ? false : isnan(y) ? true : rev ? x > y : x < y
    method == "highest_cost_first" && return sortperm(Float64.(units.COST_1); alg=stable, lt=nan_last(true))
    method == "lowest_cost_first" && return sortperm(Float64.(units.COST_1); alg=stable, lt=nan_last(false))
    method == "largest_first" && return sortperm(Float64.(units.Pmax); alg=stable, lt=nan_last(true))
    method == "smallest_first" && return sortperm(Float64.(units.Pmax); alg=stable, lt=nan_last(false))
    throw(ArgumentError("method must be one of $(METHODS), not $(repr(method))"))
end

"""
    match_gas(fleet, targets; method="oldest_first", seed=0, tolerance=0.01, pools=nothing)

The kept and duplicated gas units, and a report with one row per pool. `targets` maps each pool to its target gas
capacity (MW); `pools` maps a pool to its NYISO zones (default POOLS, GenX's NY zones). Units are retired and
duplicated within a pool, whichever of its zones they are in. The random draws (duplication, and `method="random"`)
are numpy's `default_rng(seed)` draws (NPRandom), so they pick the units that the Python version picked until a pool
first draws a different number of times (see duplication below).

In a pool with more gas capacity than its target, whole units are retired, never part of one, in the order of
`retirement_order`. The gap is the capacity still to retire: the pool's capacity minus the target, less the Pmax of
the units retired so far. Each unit in turn is retired if its Pmax is less than twice the gap, which is when retiring
it leaves the pool closer to the target (Pmax is positive), and kept otherwise. A unit of exactly twice the gap is
kept, since retiring it would leave the pool no closer and a later unit may still close the gap. Retirement stops when
the gap is within `tolerance` of zero or below zero (the last unit retired overshot the target), or when no units are
left. The Python version retired units in order until the gap was closed, so the last unit retired could take the pool
below its target by up to that unit's size.

Unless it stops within `tolerance` of the target, the rule ends at least as close to the target as retiring the first
k units of the order would, for any k. Every retirement brings the pool closer to the target. Until the rule first
keeps a unit, it has retired the first units of the order, so it is at least as close as any shorter run of them; if
it has overshot, it stops, and any longer run overshoots further; if it has run out of units, there is no longer run.
If it keeps a unit, let g be the gap when it reaches that unit. Runs that end before the unit are no closer than the
rule was then, which is g. Every run that includes the unit overshoots by at least g, since the unit is at least twice
g. The rule ends within g of the target, since its later retirements only bring it closer. The rule does not try
every combination of units: with a 10 MW gap and units of 6, 5 and 5 MW in that order, it retires the first two (1 MW
too many), where the last two would close the gap exactly.

A pool with less gas capacity than its target copies its units by the same rule. Units are drawn at random, with
replacement, and a drawn unit is copied only if its Pmax is above 0 MW and less than twice the shortfall still to
cover, which is when copying it brings the pool closer to the target, above or below; otherwise the next unit is
drawn. A unit of exactly twice the shortfall is not copied. Copying stops when the shortfall is within `tolerance` of
zero or below zero, or when no unit of the pool can be copied. The loop ends with probability one: each copy shrinks
the shortfall by at least the pool's smallest unit above 0 MW, and while copying goes on, at least one of the pool's n
units can be copied, so each draw has probability at least 1/n of being one.

The Python version copied drawn units until the shortfall was covered, so the last copy could take the pool above its
target by up to that unit's size. Given the same draws, the rule ends within `tolerance` of the target or no farther
from it than the Python version did. Every unit the Python version drew before the one that took it to or past the
target is less than twice the shortfall left, so the rule copies those units too, unless it stops within `tolerance`
first. If copying that last unit brings the pool closer, the rule copies it and ends where the Python version did.
Otherwise the unit is at least twice the shortfall, so the Python version ended at least as far above the target as
the pool then is below it; the rule skips the unit, or stops if no unit can help, and its later copies only bring the
pool closer. The draws are the Python version's until a pool first draws a different number of times: more where the
rule skips a drawn unit, fewer where it stops before the Python version's last draw. After that, draws come from other
places in numpy's stream, so the pools after it (in sorted order) can draw other units.
"""
function match_gas(fleet::AbstractDataFrame, targets::AbstractDict; method::AbstractString="oldest_first",
                   seed::Integer=0, tolerance::Real=0.01, pools=nothing)
    pools = something(pools, POOLS)
    rng = NPRandom.default_rng(seed)
    gas = fleet[fleet.FuelType .== "Natural Gas", :]
    covered = Set(z for zs in values(pools) for z in zs)
    outside = sort(collect(setdiff(Set(gas.zone), covered)))
    isempty(outside) || throw(AssertionError("gas units in zones outside every pool: $outside"))
    unknown = sort(collect(setdiff(Set(keys(targets)), Set(keys(pools)))))
    isempty(unknown) || throw(AssertionError("targets for unknown pools: $unknown"))
    kept, report = DataFrame[], DataFrame()
    for pool in sort(collect(keys(pools)))
        zones = pools[pool]
        units = gas[in(zones).(gas.zone), :]
        existing, target = np_sum(units.Pmax), Float64(get(targets, pool, 0.0))
        diff = target - existing
        retired, dups = String[], DataFrame[]
        if diff < -tolerance
            gap = -diff                                 # MW still to retire; negative once retirements overshoot
            for i in retirement_order(units, method, rng)
                gap <= tolerance && break               # within tolerance, or overshot (no unit could then help)
                units.Pmax[i] < 2gap || continue        # retiring it would not bring the pool closer: keep it
                push!(retired, units.Name[i])
                gap -= units.Pmax[i]
            end
        elseif diff > tolerance && nrow(units) > 0
            short, count = diff, Dict{String, Int}()    # MW still to add; negative once a copy overshoots
            helps(mw) = 0 < mw < 2short                 # copying such a unit brings the pool closer to its target
            while short > tolerance && any(helps, units.Pmax)
                i = NPRandom.integers(rng, nrow(units)) + 1
                helps(units.Pmax[i]) || continue        # copying it would not bring the pool closer: draw again
                name = units.Name[i]
                count[name] = get(count, name, 0) + 1
                row = units[i:i, :]
                row.Name = ["$(name)_DUP_$(count[name])"]
                push!(dups, row)
                short -= units.Pmax[i]
            end
        end
        keep = units[.!in(Set(retired)).(units.Name), :]
        isempty(dups) || (keep = vcat(keep, dups...))
        push!(kept, keep)
        by_zone = group_sum_dict(keep.zone, keep.Pmax)
        kept_mw = np_sum(keep.Pmax)
        push!(report, (pool=pool, existing_mw=existing, target_mw=target, kept_mw=kept_mw, error_mw=kept_mw - target,
                       units_existing=nrow(units), units_retired=length(retired), units_duplicated=length(dups),
                       no_units_to_duplicate=diff > tolerance && nrow(units) == 0,
                       kept_mw_by_zone=join(["$z $(pyformat("%.0f", get(by_zone, z, 0.0)))" for z in zones], "; ")))
    end
    return vcat(kept...), report
end

"""The retired units sorted by zone and then in-service date, with undated units first (as the Python version writes
them)."""
function sort_by_zone_and_date(df::AbstractDataFrame)
    key(i) = (df.zone[i], ismissing(df.in_service[i]) ? (0, Date(0)) : (1, df.in_service[i]))
    return df[sort(1:nrow(df); by=key, alg=Base.Sort.DEFAULT_STABLE), :]
end

"""
    build_gas(genx, out; scale=1.0, method="oldest_first", seed=0, fleet_path=nothing, fuel_prices=nothing,
              pre_retire=nothing, split_combined=false, case_id=nothing, iteration=nothing, mga=nothing)

Write an ACORN run's thermal_config.csv: the existing NY gas units, retired or duplicated within each GenX zone until
its gas capacity matches a GenX solution.

Based on acorn-julia `src/python/prepare_inputs.py` (`match_ng_capacity`, `split_combined_zones`,
`retire_generators`, `duplicate_generators`), applied to the existing NY thermal fleet from nygrid2sienna:
  1. Target gas capacity per GenX zone = sum of EndCap over the zone's natural_gas resources (CLASSES), times `scale`.
  2. Each of GenX's eight NY zones names a pool of NYISO zones: C&E covers C and E, G-I covers G, H and I, and each of
     the other six covers one zone. Units are retired or duplicated within a pool, whichever of its zones they are in.
     With `split_combined`, the C&E and G-I targets are split in proportion to each zone's existing gas capacity and
     each NYISO zone is its own pool, as in acorn-julia.
  3. In a pool with more gas capacity than its target, whole units are retired in order (by default oldest first),
     each only if retiring it brings the pool's gas capacity closer to the target, so a large unit can stay while
     units after it in the order are retired (the rule is in `match_gas`'s docstring). acorn-julia retires units until
     the retired capacity reaches the excess, so the last unit it retires can take the pool below its target by up to
     that unit's size. In a pool with less gas capacity than its target, units of the pool are drawn at random, with
     replacement, and a drawn unit is copied (named <Name>_DUP_<n>) only if copying it brings the pool's gas capacity
     closer to the target. acorn-julia copies drawn units until the shortfall is covered. A pool with no gas units
     gets none (no_units_to_duplicate in the report).
  4. Units on other fuels (fuel oil, kerosene, coal) are all retired, as in acorn-julia; the least-cost solution of
     GenX's inputs_p3 base study has none of these in NY.
`scale` multiplies the GenX targets: 1 matches GenX's gas capacity, 0 retires every gas unit, and values in between
keep about that fraction of it.

In-service dates come from NYISO's 2026 Gold Book (src/data/goldbook_2026_in_service.csv, written by `goldbook`). A unit
is matched to the Gold Book by PTID. Where one PTID covers units with different dates, it takes the date of the Gold
Book unit with the most similar name. Plants that the 2026 Gold Book lists under other PTIDs are matched through
src/data/goldbook_ptid_aliases.csv. A unit whose PTID is in neither table gets no date and counts as the oldest. In the
default fleet these are four gas units, all in nygrid2sienna's list of units unavailable in its 2040 cases (see
src/data/README.md).

Fuel cost (COST_1, \$/MWh) = HeatRateLM_1 x the mean of the zone's weekly gas prices in `fuel_prices`, using
nygrid2sienna's mapping from zone to price column; without `fuel_prices`, COST_1 is the heat rate.
highest_cost_first and lowest_cost_first sort by it; ACORN's FULL_SIMULATION.jl does not read it. HeatRateLM_0 keeps
the fleet's fitted no-load term (38 of the 227 are negative); nygrid2sienna sets it to 0 for its 2040 cases. COST_1 uses
only the slope, which is below the heat rate at full output where HeatRateLM_0 is positive.

Writes `out` (thermal_config.csv in ACORN's columns, kept units only), <out stem>_matching.csv (per pool: existing,
target and kept MW, units retired and duplicated, kept MW per zone) and <out stem>_retired.csv (the retired gas units
with zone, bus, Pmax, heat rate, in-service date and cost). The default fleet is nygrid2sienna's
Data/clcpa2040/config/thermal_config.csv (227 units), with ten units corrected (heat rates, capacities, ramp limits); see
src/data/README.md.

ACORN's default thermal formulation (ThermalBasicDispatch) holds every unit at or above Pmin in every hour. With gas
units in the fleet, set "thermal_formulation" in simulation.json to "dispatch_no_min" (continuous, 0 to Pmax) or
"basic_uc" (on/off binaries).

Returns (kept, report, retired).
"""
function build_gas(genx::AbstractString, out::AbstractString; scale::Real=1.0, method::AbstractString="oldest_first",
                   seed::Integer=0, fleet_path=nothing, fuel_prices=nothing, pre_retire=nothing,
                   split_combined::Bool=false, case_id=nothing, iteration=nothing, mga=nothing)
    fleet = add_in_service(read_fleet(fleet_path; fuel_prices))
    if pre_retire !== nothing
        gone = Set(read_table(pre_retire).PTID)
        fleet = fleet[.!in(gone).(fleet.PTID), :]
    end
    targets = genx_gas_targets(genx; scale, case_id, iteration, mga)
    pools = nothing
    if split_combined
        targets = split_combined_zones(targets, fleet)
        pools = Dict(z => [z] for z in keys(targets))
    end
    kept, report = match_gas(fleet, targets; method, seed, pools)
    gas = fleet[fleet.FuelType .== "Natural Gas", :]
    retired = gas[.!in(Set(kept.Name)).(gas.Name),
                  ["Name", "PTID", "zone", "bus_id", "Pmax", "heat_rate", "in_service", "COST_1"]]
    kept = add_ratings!(kept[:, ACORN_COLUMNS], "Pmax", summer_ratio.("NY", kept.UnitType))
    stem = splitext(out)[1]
    write_table(out, kept)
    write_table(stem * "_matching.csv", report; float_format="%.1f")
    write_table(stem * "_retired.csv", sort_by_zone_and_date(retired); float_format="%.2f", date_format="yyyy-mm-dd")
    other = fleet[fleet.FuelType .!= "Natural Gas", :]
    total_target = foldl(+, values(targets); init=0.0)
    println("wrote $out: $(nrow(kept)) gas units, $(pyformat("%.0f", np_sum(kept.Pmax))) MW (GenX target x " *
            "$(pyformat("%g", scale)): $(pyformat("%.0f", total_target)) MW); retired $(nrow(retired)) gas units " *
            "($(pyformat("%.0f", np_sum(retired.Pmax))) MW, $method) and all $(nrow(other)) oil/kerosene/coal " *
            "units ($(pyformat("%.0f", np_sum(other.Pmax))) MW)")
    show(stdout, MIME("text/plain"), rounded(report); summary=false, eltypes=false, show_row_number=false)
    println()
    return kept, report, retired
end
