# Place one GenX solution's New York capacity, other than gas (gas.jl), at the buses of an ACORN run.
#
# Rules (docs/design/siting.md gives the reasons):
#
# - Every unit sits at a bus of the reference run (the ACORN run a new run starts from, such as test_run) and takes the
#   bus's coordinates. There are two exceptions. Each new wind or solar unit placed from GenX's candidate project areas
#   (CPAs) takes, for the weather series, the capacity-weighted centroid of its cluster's CPAs assigned to its bus.
#   Each offshore wind unit at a lease site takes the centroid of the lease area.
# - Offshore wind: each GenX offshore wind cluster in a pool is split over the pool's lease sites in
#   data/offshore_sites.csv (the projects with a contract or in operation), in proportion to the sites' mw column.
#   GenX's capacity sets each pool's total; the sites only say where it goes. Each site's unit sits at the bus of its
#   point of interconnection. GenX offshore wind in a pool with no lease site is an error. Without a sites table,
#   offshore wind is spread like the other wind (the rule for other wind and utility solar, below).
# - Storage, distributed solar (distributed_generation and rooftop PV) and hydrogen, retrofits included, are spread
#   over each pool's buses in proportion to their baseline load (split_by_bus_load). Buses with no baseline load get
#   none. With within_zone="anchor", storage and distributed solar instead go to each
#   zone's bus with the largest baseline load (split_by_zone_load), and hydrogen goes to the buses of its matched gas
#   units (below).
# - New utility solar and onshore wind with CPA output: CPAs in other states are dropped, each cluster's CPAs in New
#   York are scaled to sum to its EndCap (cpa.jl), so the cluster's capacity stays in New York, and each CPA goes to
#   the nearest bus of its pool by great-circle distance.
# - Other wind and utility solar is spread over the pool's buses in proportion to the reference run's capacity of the
#   same kind at each bus (wind_config.csv or solar_upv_config.csv), or evenly if the reference run has none of that
#   kind in the pool: existing wind and solar, offshore wind when no sites table is given (GenX's CPA table has no
#   offshore clusters), clusters with no CPA in New York, and every new cluster when no CPA table is given.
# - Hydrogen: each GenX hydrogen technology in a pool is matched to gas units. A retrofit is matched to the gas units
#   that gas.jl retires in the same pool. New hydrogen, and retrofits in a pool where no gas retires, are matched to gas
#   units sampled at random (with a seed) from the existing fleet: first units of the technology's type (combined
#   cycle, or combustion turbines and jet engines) in the pool, then any gas units in the pool, then units elsewhere in
#   New York (sample_gas). By default the capacity is spread by bus load, as storage is, and the matched units appear
#   only in the report and, with heat_rate="plant", set the heat rate. With within_zone="anchor" the capacity goes to
#   the matched units' buses in proportion to their capacity, or, if the units lie outside the pool, is split by zone
#   load. Every hydrogen unit has the heat rate HYDROGEN_HEAT_RATE unless heat_rate="plant" (build's
#   --hydrogen-heat-rate plant). Then each unit takes the capacity-weighted heat rate of the matched units at its bus
#   when within_zone="anchor" and the units are in the pool, and of all the matched units otherwise.
# - Pumped hydro goes to the existing plants' buses (PUMPED_HYDRO_BUS); GenX pumped hydro in another pool is an error.
# - Existing nuclear: the existing units (src/data/existing_nuclear.csv) are retired oldest first, by Gold Book
#   in-service date, each only if retiring it brings the pool's nuclear closer to GenX's existing nuclear there, as
#   gas.jl retires gas units; a pool can keep a reactor and end above GenX's capacity, by at most half that reactor's
#   size. Where GenX has more existing nuclear than the units, none are added; capacity_check() reports the
#   difference. New nuclear is one unit per pool or, given a table of reactor sizes, one or more units whose sizes are
#   drawn from it (by default the operating US reactors in EIA-860 for 2019, src/data/eia860_nuclear_units_2019.csv).
#   Each new unit has Pmin = NEW_NUCLEAR_PMIN x Pmax and sits at a bus given by the caller, else at the bus of the
#   pool's oldest kept nuclear unit, else at the pool's bus with the largest baseline load.
# - Hydro: the reference run's plants in each pool are scaled to GenX's hydro capacity there (conventional and small
#   hydro together); GenX hydro in a pool with no reference plant is an error.
# - Biomass: one unit per NYISO zone, at the zone's bus with the largest baseline load. Each pool's capacity is split
#   over its zones by load.
# - Flexible demand is not written. ACORN's flexible_demand option (v0.3.0 or later) lets the model shift part of each
#   load bus's EV and residential heat-pump load, in place of GenX's flexible-demand capacity. capacity_check() reports
#   it with its note in NOT_WRITTEN.

const MIN_MW = 0.01
"""NIAGARA W (Lewiston) and NEW SEATHED (Blenheim-Gilboa), as in `test_run`."""
const PUMPED_HYDRO_BUS = Dict("A" => 54, "F" => 40)
"""MMBtu/MWh (docs/design/siting.md): `test_run`'s value, and the value that `FULL_SIMULATION.jl`'s
commented-out parameters cite from GenX's Thermal.csv (`FULL_SIMULATION.jl`'s header comment says 6.38)."""
const HYDROGEN_HEAT_RATE = 6.08
"""\\\$/MMBtu, GenX `Fuels_data.csv` as cited in `FULL_SIMULATION.jl`."""
const HYDROGEN_FUEL_PRICE = 29.26
"""Fraction of Pmax, as in `test_run`'s new nuclear units."""
const NEW_NUCLEAR_PMIN = 0.3
const WIND = ("onshore_wind_existing", "onshore_wind_new", "offshore_wind")
const SOLAR = ("solar_existing", "solar_new")
const DISTRIBUTED = ("distributed_generation", "rooftop_pv")
"""A biomass unit's heat rate (MMBtu/MWh) and cost (\\\$/MWh), in New York and in the neighbors. Both are assumptions
without a published source."""
const BIOMASS_HEAT_RATE = 13.5
const BIOMASS_COST = 35.0
"""The groups that are not written, with the note `capacity_check()` gives each."""
const NOT_WRITTEN = Dict("flexible_demand" => "ACORN can shift EV and heat-pump load instead")
const EXISTING_NUCLEAR = r"nuclear_\d+"
const NEW_NUCLEAR = r"nuclear_nuclear_moderate_\d+"
const NUCLEAR_COLUMNS = ["Name", "bus_id", "PG", "QG", "Qmax", "Qmin", "Vn", "Base_power", "Status", "Pmax", "Pmin",
                         "Pc1", "Pc2", "Qc1min", "Qc1max", "Qc2min", "Qc2max", "maxRampAgc", "maxRamp10", "maxRamp30",
                         "Ramp_Q", "APF", "zone"]
const WITHIN_ZONE = ("load", "anchor")
const HYDROGEN_UNIT_TYPES = Dict("cc" => ["Combined Cycle"], "ct" => ["Combustion Turbine", "Jet Engine"])
const CHECK_GROUP = Dict("distributed_generation" => "distributed_solar", "rooftop_pv" => "distributed_solar",
                         "onshore_wind_existing" => "wind", "onshore_wind_new" => "wind", "offshore_wind" => "wind",
                         "solar_existing" => "utility_solar", "solar_new" => "utility_solar")

"""The row of the bus with the largest baseline load in each NYISO zone (the first listed among equals), by zone."""
function zone_anchors(buses::AbstractDataFrame)
    order = sortperm(buses.load; rev=true, alg=Base.Sort.DEFAULT_STABLE)
    anchors = Dict{String, Int}()
    for i in order
        haskey(anchors, buses.zone[i]) || (anchors[buses.zone[i]] = i)
    end
    return anchors
end

"""Shares of a pool's capacity per NYISO zone, by baseline load, each at the zone's largest-load bus."""
function split_by_zone_load(pool::AbstractString, buses::AbstractDataFrame)
    b = in_pool(buses, pool)
    zones, (load,) = group_sum(b.zone, b.load)
    total = np_sum(load)
    share = total > 0 ? load ./ total : fill(1.0 / length(load), length(load))
    a = zone_anchors(b)
    rows = [a[z] for z in zones]
    return DataFrame(zone=zones, bus_id=b.bus_id[rows], latitude=b.latitude[rows], longitude=b.longitude[rows],
                     share=share)
end

"""Shares of a pool's capacity per bus: each bus's baseline load over the pool's, which splits the capacity across
the pool's NYISO zones by their load and, within each zone, across its buses by the buses' load. Buses with no
baseline load get none; a pool with no load is split evenly over its buses."""
function split_by_bus_load(pool::AbstractString, buses::AbstractDataFrame)
    b = in_pool(buses, pool)
    if np_sum(b.load) > 0
        b = b[b.load .> 0, :]
        share = b.load ./ np_sum(b.load)
    else
        share = fill(1.0 / nrow(b), nrow(b))
    end
    return DataFrame(zone=b.zone, bus_id=b.bus_id, latitude=b.latitude, longitude=b.longitude, share=share)
end

"""`split_by_bus_load` (`within_zone="load"`) or `split_by_zone_load` (`within_zone="anchor"`)."""
function split_new(pool::AbstractString, buses::AbstractDataFrame, within_zone::AbstractString="load")
    within_zone == "load" && return split_by_bus_load(pool, buses)
    within_zone == "anchor" && return split_by_zone_load(pool, buses)
    throw(ArgumentError("within_zone must be one of $(WITHIN_ZONE), not $(repr(within_zone))"))
end

bus_zone(buses::AbstractDataFrame) = Dict(zip(buses.bus_id, buses.zone))

"""`storage_config.csv`: one unit per battery technology and bus, so that each keeps its duration."""
function storage(capacity::AbstractDataFrame, buses::AbstractDataFrame; within_zone::AbstractString="load")
    out = DataFrame(zone=String[], bus_id=Int[], EndCap=Float64[], EndEnergyCap=Float64[], latitude=Float64[],
                    longitude=Float64[], Name=String[])
    for r in eachrow(capacity[(capacity.cls .== "battery") .& (capacity.EndCap .> MIN_MW), :])
        for s in eachrow(split_new(r.genx_zone, buses, within_zone))
            push!(out, (s.zone, s.bus_id, r.EndCap * s.share, r.EndEnergyCap * s.share, s.latitude, s.longitude,
                        "$(r.technology)_$(s.bus_id)"))
        end
    end
    return out
end

"""`solar_dpv_config.csv`: `distributed_generation` and rooftop PV together, one unit per bus."""
function distributed_solar(capacity::AbstractDataFrame, buses::AbstractDataFrame; within_zone::AbstractString="load")
    rows = in(DISTRIBUTED).(capacity.cls)
    pools, (total,) = group_sum(capacity.genx_zone[rows], capacity.EndCap[rows])
    out = DataFrame(Name=String[], bus_id=Int[], zone=String[], latitude=Float64[], longitude=Float64[],
                    Pmax=Float64[])
    for (pool, mw) in zip(pools, total)
        mw > MIN_MW || continue
        for s in eachrow(split_new(pool, buses, within_zone))
            push!(out, ("dpv_$(s.bus_id)", s.bus_id, s.zone, s.latitude, s.longitude, mw * s.share))
        end
    end
    return out
end

"""`pumped_config.csv`: GenX's pumped hydro power and energy per pool, at the existing plant's bus."""
function pumped_hydro(capacity::AbstractDataFrame, buses::AbstractDataFrame)
    rows = capacity.cls .== "pumped_hydro"
    pools, (power, energy) = group_sum(capacity.genx_zone[rows], capacity.EndCap[rows], capacity.EndEnergyCap[rows])
    keep = power .> MIN_MW
    pools, power, energy = pools[keep], power[keep], energy[keep]
    unknown = sort(setdiff(pools, keys(PUMPED_HYDRO_BUS)))
    isempty(unknown) ||
        throw(ArgumentError("GenX has pumped hydro in pools $unknown, which have no pumped hydro plant"))
    zone = bus_zone(buses)
    bus = [PUMPED_HYDRO_BUS[p] for p in pools]
    return DataFrame(bus_id=bus, name=["PumpedHydro_Zone$(zone[b])" for b in bus], power_mw=power,
                     zone=[zone[b] for b in bus], energy_mwh=energy)
end

"""The biomass units of `thermal_config.csv`: each pool's GenX biomass, split over its NYISO zones by baseline load, as
one steam unit at the bus with the largest load of each zone. The heat rate and cost are those of the neighbors' biomass
(`BIOMASS_HEAT_RATE`, `BIOMASS_COST`)."""
function biomass(capacity::AbstractDataFrame, buses::AbstractDataFrame)
    rows = capacity.cls .== "biomass"
    pools, (mw,) = group_sum(capacity.genx_zone[rows], capacity.EndCap[rows])
    units = [thermal_row("Biomass_$(s.bus_id)", "NY", s.zone, s.bus_id, s.latitude, s.longitude, "Steam Turbine",
                         "Biomass", P * s.share, BIOMASS_HEAT_RATE, BIOMASS_COST, nothing)
             for (pool, P) in zip(pools, mw) if P > MIN_MW for s in eachrow(split_by_zone_load(pool, buses))]
    columns = [ACORN_COLUMNS; "summer_mw"; "winter_mw"]
    return isempty(units) ? DataFrame([c => [] for c in columns]) : DataFrame(units)[:, columns]
end

"""`hydro_config.csv`: the reference run's plants, scaled per pool to GenX's hydro capacity."""
function hydro(capacity::AbstractDataFrame, reference_hydro::AbstractDataFrame)
    ref = copy(reference_hydro)
    ref.bus_id = Int.(ref.bus_id)
    pools = pool_of.(string.(ref.zone))
    rows = capacity.cls .== "hydro"
    target = group_sum_dict(capacity.genx_zone[rows], capacity.EndCap[rows])
    missing_pools = sort([p for (p, mw) in target if mw > MIN_MW && !(p in pools)])
    isempty(missing_pools) || throw(ArgumentError("GenX has hydro in pools $missing_pools, where the reference run " *
                                                  "has no hydro plant"))
    ref.Pmax = ref.Pmax .* [get(target, p, 0.0) for p in pools] ./ group_transform_sum(pools, ref.Pmax)
    return ref[ref.Pmax .> MIN_MW, :]
end

"""The existing nuclear units (default: the package's `src/data/existing_nuclear.csv`), with in-service dates from the
Gold Book table and the pool of each unit's zone."""
function read_nuclear_fleet(path=nothing; goldbook=nothing)
    f = read_table(something(path, joinpath(DATA, "existing_nuclear.csv")); types=Dict("zone" => String))
    gb = read_table(something(goldbook, joinpath(DATA, "goldbook_2026_in_service.csv"));
                    types=Dict("in_service" => Date))
    first_date = Dict{Int, Date}()
    for (p, d) in zip(gb.PTID, gb.in_service)
        haskey(first_date, p) || (first_date[p] = d)
    end
    f.in_service = Union{Missing, Date}[get(first_date, p, missing) for p in f.PTID]
    f.pool = pool_of.(f.zone)
    return f
end

"""The path of the table of operating US reactors in EIA-860 for 2019, whose sizes `nuclear` can draw new units
from."""
default_nuclear_unit_sizes() = joinpath(DATA, "eia860_nuclear_units_2019.csv")

"""A table of reactor sizes, from a CSV file or a DataFrame, with the columns `plant`, `unit` and `mw`. Throws an
ArgumentError if a column is missing, the table has no rows, or an `mw` is missing or not positive."""
read_nuclear_unit_sizes(path::AbstractString) =
    read_nuclear_unit_sizes(read_table(path; types=Dict("plant" => String, "unit" => String)); what=path)
function read_nuclear_unit_sizes(t::AbstractDataFrame; what="the unit sizes")
    for c in ("plant", "unit", "mw")
        c in names(t) || throw(ArgumentError("$what has no column $c"))
    end
    nrow(t) > 0 || throw(ArgumentError("$what has no rows"))
    all(x -> !ismissing(x) && x > 0, t.mw) || throw(ArgumentError("$what has an mw that is missing or not positive"))
    return t
end

"""The seed of a pool's draws: `seed` followed by the bytes of the pool's name, read as one integer, so that each
pool's generator depends only on `seed` and the pool's name."""
pool_seed(seed::Integer, pool::AbstractString) = foldl((s, b) -> s << 8 + b, codeunits(pool); init=big(seed))

"""
    draw_units(mw, sizes, rng) -> Vector{Int}

Indices into `sizes`, unit sizes in MW, drawn at random with replacement from the NPRandom generator `rng` to make up
`mw`: the first draw is always kept; after it, a draw is kept if it brings the total of the kept draws at least as
close to `mw`, and drawing stops at the first draw that would not, or once the total reaches `mw`.
"""
function draw_units(mw::Real, sizes::AbstractVector{<:Real}, rng)
    picks, total = Int[], 0.0
    while total < mw
        i = NPRandom.integers(rng, length(sizes)) + 1
        isempty(picks) || total + sizes[i] / 2 <= mw || break
        push!(picks, i)
        total += sizes[i]
    end
    return picks
end

"""
    nuclear(capacity, buses; fleet=nothing, new_bus=nothing, costs=nothing, unit_sizes=nothing, seed=0)

`nuclear_config.csv`: existing units retired oldest first to GenX's existing nuclear, plus new nuclear. With `costs`, a
Dict from GenX resource to marginal cost in \\\$/MWh, each unit gets `COST_1`: the EndCap-weighted mean of the costs of
the GenX resources it stands for (its pool's existing or new nuclear). Returns (units, report, drawn); report has
one row per pool with GenX's and the kept existing capacity, and drawn one row per new unit drawn from `unit_sizes`
(none without it).

New nuclear is one unit per pool, `NewNuclear_<bus>`. `unit_sizes` is a table of existing reactors with the columns
`plant`, `unit` and `mw`: a CSV file, such as `default_nuclear_unit_sizes()`, or a DataFrame. With it, new nuclear is
instead one or more units per pool, `NewNuclear_<bus>_<k>`, whose sizes are drawn from the table's `mw`
(`draw_units`) and then scaled by one factor so that they add up to the pool's new nuclear. The draws for each pool
are numpy's `default_rng(pool_seed(seed, pool))` draws (NPRandom), so a pool's unit sizes depend only on `seed`, the
pool, its new nuclear and `unit_sizes`. `drawn` gives each new unit's pool, name, bus and Pmax, and the reactor it was
drawn from: its `plant`, generator ID (`unit`) and size (`unit_mw`).

Existing units are retired whole, by the rule `match_gas` uses for gas: in order of in-service date, a unit is retired
if retiring it brings the pool closer to GenX's existing nuclear, which is when its Pmax is less than twice the capacity
still to retire. A unit of exactly twice that capacity is kept. Retirement stops when the capacity still to retire is
within `MIN_MW` of zero or below zero, or when no units are left. Where GenX has more existing nuclear than the units,
none are added.
"""
function nuclear(capacity::AbstractDataFrame, buses::AbstractDataFrame; fleet=nothing, new_bus=nothing, costs=nothing,
                 unit_sizes=nothing, seed::Integer=0)
    fleet = something(fleet, read_nuclear_fleet())
    sizes = unit_sizes === nothing ? nothing : read_nuclear_unit_sizes(unit_sizes)
    new_bus = something(new_bus, Dict{String, Int}())
    is_existing = fullmatch.(EXISTING_NUCLEAR, capacity.technology)
    existing = group_sum_dict(capacity.genx_zone[is_existing], capacity.EndCap[is_existing])
    is_new = fullmatch.(NEW_NUCLEAR, capacity.technology)
    new_pools, (new_mw,) = group_sum(capacity.genx_zone[is_new], capacity.EndCap[is_new])
    kept, report = DataFrame[], DataFrame()
    for pool in sort(collect(union(Set(fleet.pool), keys(existing))))
        units = fleet[fleet.pool .== pool, :]
        units = units[sortperm(units.in_service; alg=Base.Sort.DEFAULT_STABLE,
                               lt=(x, y) -> ismissing(x) ? !ismissing(y) : !ismissing(y) && x < y), :]
        target = Float64(get(existing, pool, 0.0))
        gap, retired = np_sum(units.Pmax) - target, String[]   # MW still to retire; negative once retirements overshoot
        for (name, mw) in zip(units.Name, units.Pmax)
            gap <= MIN_MW && break                  # within MIN_MW, or overshot (no unit could then help)
            mw < 2gap || continue                   # retiring it would not bring the pool closer: keep it
            push!(retired, name)
            gap -= mw
        end
        keep = units[.!in(retired).(units.Name), :]
        push!(kept, keep)
        push!(report, (pool=pool, genx_existing_mw=target, fleet_mw=np_sum(units.Pmax), kept_mw=np_sum(keep.Pmax),
                       retired=join(retired, "; ")))
    end
    units = isempty(kept) ? fleet[1:0, :] : vcat(kept...)
    zone = bus_zone(buses)
    new_units = DataFrame([c => (c == "Name" || c == "zone" ? String[] : c == "bus_id" ? Int[] : Float64[])
                           for c in NUCLEAR_COLUMNS])
    drawn = DataFrame(pool=String[], Name=String[], bus_id=Int[], Pmax=Float64[], plant=String[], unit=String[],
                      unit_mw=Float64[])
    for (pool, mw) in zip(new_pools, new_mw)
        mw > MIN_MW || continue
        here = units[units.pool .== pool, :]
        bus = if haskey(new_bus, pool)
            Int(new_bus[pool])
        elseif nrow(here) > 0
            Int(here.bus_id[1])
        else
            b = in_pool(buses, pool)
            b.bus_id[argmax(b.load)]
        end
        (haskey(zone, bus) && pool_of(zone[bus]) == pool) || throw(ArgumentError("bus $bus is not in pool $pool"))
        if sizes === nothing
            unit_names, unit_mw = ["NewNuclear_$bus"], [Float64(mw)]
        else
            picks = draw_units(mw, sizes.mw, NPRandom.default_rng(pool_seed(seed, pool)))
            unit_names = ["NewNuclear_$(bus)_$k" for k in eachindex(picks)]
            unit_mw = sizes.mw[picks] .* (mw / sum(sizes.mw[picks]))
            append!(drawn, DataFrame(pool=pool, Name=unit_names, bus_id=bus, Pmax=unit_mw,
                                     plant=string.(sizes.plant[picks]), unit=string.(sizes.unit[picks]),
                                     unit_mw=Float64.(sizes.mw[picks])))
        end
        for (name, u) in zip(unit_names, unit_mw)
            push!(new_units, (Name=name, bus_id=bus, PG=u, QG=0.0, Qmax=9999.0, Qmin=-9999.0, Vn=1.0,
                              Base_power=100.0, Status=1.0, Pmax=u, Pmin=NEW_NUCLEAR_PMIN * u, Pc1=0.0, Pc2=0.0,
                              Qc1min=0.0, Qc1max=0.0, Qc2min=0.0, Qc2max=0.0, maxRampAgc=0.01 * u, maxRamp10=0.05 * u,
                              maxRamp30=0.3 * u, Ramp_Q=0.0, APF=0.0, zone=zone[bus]))
        end
    end
    out = vcat(units[:, NUCLEAR_COLUMNS], new_units)
    costs === nothing && return out, report, drawn
    function pool_cost(rows, pool)
        r = findall(rows .& (capacity.genx_zone .== pool))
        isempty(r) && throw(ArgumentError("GenX has no nuclear resource in $pool to price its unit by"))
        c = [haskey(costs, x) ? Float64(costs[x]) : throw(ArgumentError("no cost for GenX resource $x"))
             for x in capacity.resource[r]]
        w = Float64.(capacity.EndCap[r])
        return np_sum(w) > 0 ? np_average(c, w) : np_mean(c)
    end
    out.COST_1 = vcat([pool_cost(is_existing, p) for p in units.pool],
                      [pool_cost(is_new, pool_of(z)) for z in new_units.zone])
    return out, report, drawn
end

"""
    sample_gas(gas_fleet, pool, technology, mw, rng)

Gas units drawn at random, without replacement, until their capacity reaches `mw`. Draws from the pool's units of the
hydrogen technology's type (combined cycle for `*_cc_*`, combustion turbines and jet engines for `*_ct_*`), else from
all the pool's gas units, else from the units of that type anywhere in New York, else from any gas unit in New York.
Returns (units, whether they are in the pool).
"""
function sample_gas(gas_fleet::AbstractDataFrame, pool::AbstractString, technology::AbstractString, mw::Real, rng)
    kind = occursin("_cc_", technology) ? "cc" : occursin("_ct_", technology) ? "ct" : nothing
    types = kind === nothing ? String[] : HYDROGEN_UNIT_TYPES[kind]
    here = gas_fleet[pool_of.(gas_fleet.zone) .== pool, :]
    for (units, in_the_pool) in ((here[in(types).(here.UnitType), :], true), (here, true),
                                 (gas_fleet[in(types).(gas_fleet.UnitType), :], false), (gas_fleet, false))
        nrow(units) > 0 || continue
        drawn = units[NPRandom.permutation(rng, nrow(units)) .+ 1, :]
        before = cumsum(Float64.(drawn.Pmax)) .- drawn.Pmax
        return drawn[before .< mw, :], in_the_pool
    end
    throw(ArgumentError("the gas fleet is empty"))
end

"""
    hydrogen(capacity, buses, gas_fleet, retired_gas; heat_rate=HYDROGEN_HEAT_RATE,
             fuel_price=HYDROGEN_FUEL_PRICE, seed=0, within_zone="load")

`hydrogen_config.csv`: GenX's hydrogen, one unit per bus, with each technology in each pool matched to gas units.

A retrofit technology (GenX's `*_retrofitng*`) in a pool where gas.jl retires gas is matched to the retired units. Any
other hydrogen, and retrofits in a pool where no gas retires, are matched to gas units sampled from `gas_fleet`
(`sample_gas`, with numpy's `default_rng(seed)` draws from NPRandom). With `within_zone="load"` (the default) the
capacity is spread over the pool's buses by baseline load (`split_by_bus_load`). With `within_zone="anchor"` it goes to
the matched units' buses in proportion to their Pmax, or, if they lie outside the pool, is split by zone load at each
zone's largest-load bus (`split_by_zone_load`).

`heat_rate` is a number in MMBtu/MWh given to every unit (default `HYDROGEN_HEAT_RATE`), or "plant" for the
capacity-weighted heat rate (`HeatRateLM_1`) of the matched units: with `within_zone="anchor"` and matched units in the
pool, those at the unit's bus; otherwise, all of them. Pmin is 0, as in `test_run`. `hydrogen_config.csv` has no ramp
column; `FULL_SIMULATION.jl` sets the ramp to 10% of Pmax. Returns (units, report); report has one row per pool and
technology.
"""
function hydrogen(capacity::AbstractDataFrame, buses::AbstractDataFrame, gas_fleet::AbstractDataFrame,
                  retired_gas::AbstractDataFrame; heat_rate=HYDROGEN_HEAT_RATE, fuel_price::Real=HYDROGEN_FUEL_PRICE,
                  seed::Integer=0, within_zone::AbstractString="load")
    within_zone in WITHIN_ZONE ||
        throw(ArgumentError("within_zone must be one of $(WITHIN_ZONE), not $(repr(within_zone))"))
    zone = bus_zone(buses)
    unknown = sort(collect(setdiff(Set(gas_fleet.bus_id), keys(zone))))
    isempty(unknown) || throw(ArgumentError("gas units sit at buses $unknown, which the run does not have"))
    rng = NPRandom.default_rng(seed)
    h = capacity[(capacity.cls .== "hydrogen") .& (capacity.EndCap .> MIN_MW), :]
    h = h[sortperm(collect(zip(h.genx_zone, h.technology)); alg=Base.Sort.DEFAULT_STABLE), :]
    rows = DataFrame(bus_id=Int[], name=String[], pmax=Float64[], zone=String[], type=String[], pmin=Float64[],
                     hydrogen_heat_rate=Float64[], hydrogen_fuel_price=Float64[], summer_ratio=Float64[])
    report = DataFrame(pool=String[], technology=String[], hydrogen_mw=Float64[], sited_at=String[],
                       plants=String[], plant_mw=Float64[], plant_heat_rate=Float64[])
    for r in eachrow(h)
        retired = retired_gas[pool_of.(retired_gas.zone) .== r.genx_zone, :]
        if occursin("retrofitng", r.technology) && nrow(retired) > 0
            plants, here, matched = retired, true, "retired gas units"
        else
            plants, here = sample_gas(gas_fleet, r.genx_zone, r.technology, r.EndCap, rng)
            matched = here ? "sampled gas units" : "sampled gas units elsewhere in NY"
        end
        plant_rate = np_average(plants.heat_rate, plants.Pmax)
        summer = summer_ratio("NY", hydrogen_unit_type(r.technology))
        if within_zone == "load"
            how = "bus load; heat rate of $matched"
            sites = [(s.bus_id, s.zone, s.share, plant_rate) for s in eachrow(split_by_bus_load(r.genx_zone, buses))]
        elseif here
            how = matched
            plant_mw = np_sum(plants.Pmax)
            sites = [(b, zone[b], np_sum(plants.Pmax[plants.bus_id .== b]) / plant_mw,
                      np_average(plants.heat_rate[plants.bus_id .== b], plants.Pmax[plants.bus_id .== b]))
                     for b in sort(unique(plants.bus_id))]
        else
            how = "zone load; heat rate of $matched"
            sites = [(s.bus_id, s.zone, s.share, plant_rate) for s in eachrow(split_by_zone_load(r.genx_zone, buses))]
        end
        for (bus, z, share, hr) in sites
            push!(rows, (bus, "Hydrogen_$(z)_$(bus)", r.EndCap * share, z, "hydrogen", 0.0,
                         heat_rate == "plant" ? hr : Float64(heat_rate), Float64(fuel_price), summer))
        end
        push!(report, (r.genx_zone, r.technology, r.EndCap, how, join(plants.Name, "; "), np_sum(plants.Pmax),
                       plant_rate))
    end
    nrow(rows) == 0 && return add_ratings!(select!(rows, Not(:summer_ratio)), "pmax", Float64[]), report
    # technologies sharing a bus become one unit, with the capacity-weighted heat rate and summer rating
    keys_ = collect(zip(rows.bus_id, rows.name, rows.zone, rows.type, rows.pmin, rows.hydrogen_fuel_price))
    groups, (pmax, w, summer_mw) = group_sum(keys_, rows.pmax, rows.pmax .* rows.hydrogen_heat_rate,
                                             rows.pmax .* rows.summer_ratio)
    units = DataFrame(bus_id=[g[1] for g in groups], name=[g[2] for g in groups], pmax=pmax,
                      zone=[g[3] for g in groups], type=[g[4] for g in groups], pmin=[g[5] for g in groups],
                      hydrogen_heat_rate=w ./ pmax, hydrogen_fuel_price=[g[6] for g in groups])
    return add_ratings!(units, "pmax", summer_mw ./ pmax), report
end

"""Rows that spread one GenX resource over its pool's buses in proportion to the reference run's capacity there (or
evenly)."""
function spread_rows(r, buses::AbstractDataFrame, reference_mw::AbstractDict)
    cand = in_pool(buses, r.genx_zone)
    bus, mw = by_reference(r.EndCap, cand, reference_mw)
    source = np_sum([Float64(get(reference_mw, b, 0.0)) for b in cand.bus_id]) > 0 ? "reference" : "even"
    return [(resource=r.resource, technology=r.technology, cls=r.cls, pool=r.genx_zone, bus_id=b,
             latitude=cand.latitude[i], longitude=cand.longitude[i], Pmax=mw[i], source=source, cpas=0, max_km=NaN,
             site="") for (i, b) in enumerate(bus) if mw[i] > MIN_MW]
end

default_offshore_sites() = joinpath(DATA, "offshore_sites.csv")

"""
    read_offshore_sites(path=default_offshore_sites())

The offshore wind lease sites of `path`: site, project, lease, zone, poi, `bus_id`, mw, latitude, longitude, status and
source (data/README.md describes the bundled table), plus pool, the GenX zone of each site's NYISO zone. Only site,
zone, `bus_id`, mw, latitude and longitude are required.
"""
function read_offshore_sites(path::AbstractString=default_offshore_sites())
    s = read_table(path; types=Dict("zone" => String, "site" => String))
    for c in ("site", "zone", "bus_id", "mw", "latitude", "longitude")
        c in names(s) || throw(ArgumentError("$path has no $c column"))
    end
    allunique(s.site) || throw(ArgumentError("$path lists a site twice"))
    all(>(0), s.mw) || throw(ArgumentError("$path: every site's mw must be positive"))
    s.pool = pool_of.(String.(strip.(s.zone)))
    return s
end

"""Rows that split one GenX offshore wind resource over its pool's lease sites in proportion to their mw, each at
the bus of the site's point of interconnection and the coordinates of its lease area."""
function lease_rows(r, sites::AbstractDataFrame, buses::AbstractDataFrame)
    here = sites[sites.pool .== r.genx_zone, :]
    nrow(here) == 0 && throw(ArgumentError("GenX has offshore wind in pool $(r.genx_zone) " *
                                           "($(pyformat("%.1f", r.EndCap)) MW) but no lease site is in that pool"))
    zone = bus_zone(buses)
    for s in eachrow(here)
        (haskey(zone, s.bus_id) && pool_of(zone[s.bus_id]) == r.genx_zone) ||
            throw(ArgumentError("lease site $(s.site): bus $(s.bus_id) is not a bus of pool $(r.genx_zone) in the run"))
    end
    share = here.mw ./ np_sum(here.mw)
    return [(resource=r.resource, technology=r.technology, cls=r.cls, pool=r.genx_zone, bus_id=Int(s.bus_id),
             latitude=Float64(s.latitude), longitude=Float64(s.longitude), Pmax=r.EndCap * share[i], source="lease",
             cpas=0, max_km=NaN, site=String(s.site)) for (i, s) in enumerate(eachrow(here))]
end

"""
    wind_solar(capacity, buses, classes, reference, cpas=nothing; offshore=nothing)

Wind or utility solar units: one per GenX cluster and bus, with Name = `<technology>_<bus>`, or, for offshore wind at a
lease site, one per cluster and site, with Name = `<technology>_<site>`. `reference` is the reference run's
`wind_config.csv` or `solar_upv_config.csv`; `cpas` is `read_cpas`' table or nothing; `offshore` is
`read_offshore_sites`' table or nothing (offshore wind is then spread like other wind). Columns: resource,
technology, cls, pool, `bus_id`, latitude, longitude, Pmax, source, cpas, `max_km`, site, zone and Name.
"""
function wind_solar(capacity::AbstractDataFrame, buses::AbstractDataFrame, classes, reference::AbstractDataFrame,
                    cpas=nothing; offshore=nothing)
    rows = NamedTuple[]
    placed = Set{String}()
    ref_mw = group_sum_dict(Int.(reference.bus_id), reference.Pmax)
    if cpas !== nothing
        c = cpas[in(classes).(cpas.cls), :]
        placed = Set(c.resource)
        for pool in sort(unique(c.genx_zone))
            g = c[c.genx_zone .== pool, :]
            g.bus_id, g.km = nearest(g.latitude, g.longitude, in_pool(buses, pool))
            for (res, b) in sort(unique(collect(zip(g.resource, g.bus_id))))
                s = g[(g.resource .== res) .& (g.bus_id .== b), :]
                w = s.mw
                push!(rows, (resource=res, technology=split(res, "_"; limit=4)[4], cls=s.cls[1], pool=pool,
                             bus_id=b, latitude=np_average(s.latitude, w), longitude=np_average(s.longitude, w),
                             Pmax=np_sum(w), source="cpa", cpas=nrow(s), max_km=maximum(s.km), site=""))
            end
        end
    end
    rest = capacity[in(classes).(capacity.cls) .& .!in(placed).(capacity.resource) .& (capacity.EndCap .> MIN_MW), :]
    for r in eachrow(rest)
        append!(rows, offshore !== nothing && r.cls == "offshore_wind" ? lease_rows(r, offshore, buses) :
                      spread_rows(r, buses, ref_mw))
    end
    u = DataFrame(resource=String[], technology=String[], cls=String[], pool=String[], bus_id=Int[],
                  latitude=Float64[], longitude=Float64[], Pmax=Float64[], source=String[], cpas=Int[],
                  max_km=Float64[], site=String[])
    foreach(r -> push!(u, r), rows)
    u = u[u.Pmax .> MIN_MW, :]
    zone = bus_zone(buses)
    u.zone = [zone[b] for b in u.bus_id]
    u.Name = [isempty(s) ? "$(t)_$(b)" : "$(t)_$(s)" for (t, b, s) in zip(u.technology, u.bus_id, u.site)]
    allunique(u.Name) || error("unit names must be unique")
    return u
end

"""
    capacity_check(capacity, written)

GenX capacity and capacity written, per pool and group of classes (MW). `written` is a DataFrame with pool, group and
mw for every unit written.
"""
function capacity_check(capacity::AbstractDataFrame, written::AbstractDataFrame)
    group = [get(CHECK_GROUP, c, c) for c in capacity.cls]
    genx_keys, (genx_mw,) = group_sum(collect(zip(capacity.genx_zone, group)), capacity.EndCap)
    written_keys, (written_mw,) = group_sum(collect(zip(written.pool, written.group)), written.mw)
    keys_ = vcat(genx_keys, [k for k in written_keys if !(k in Set(genx_keys))])
    genx = Dict(zip(genx_keys, genx_mw))
    done = Dict(zip(written_keys, written_mw))
    out = DataFrame(pool=[k[1] for k in keys_], group=[k[2] for k in keys_],
                    genx_mw=[get(genx, k, 0.0) for k in keys_], written_mw=[get(done, k, 0.0) for k in keys_])
    out.difference_mw = out.written_mw .- out.genx_mw
    out = out[(abs.(out.genx_mw) .> MIN_MW) .| (abs.(out.written_mw) .> MIN_MW), :]
    out.note = [get(NOT_WRITTEN, g, "") for g in out.group]
    return out
end
