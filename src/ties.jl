# Hourly import and export limits for ACORN's fixed-price ties, from GenX's least-cost external flows, or fixed
# limits for the ties that GenX's flows into New York don't cover. The method is in the docstring of `build_ties`.

"""GenX zones z2 to z9 (the eight NY zones) in the least-cost run's Network.csv."""
const NY_GENX_ZONES = 2:9
# GenX's hours are the 8,760 hours of 2012 from 1 January (EST), so they include 29 February and end on 30 December. The
# earlier Python version dated them on a 365-day year (as a first day of 1 January 2001 does), a day late from 29
# February.
const GENX_FIRST_DAY = Date(2012, 1, 1)
const SEASON = Dict(12 => "DJF", 1 => "DJF", 2 => "DJF", 3 => "MAM", 4 => "MAM", 5 => "MAM", 6 => "JJA", 7 => "JJA",
                    8 => "JJA", 9 => "SON", 10 => "SON", 11 => "SON")
default_tie_map() = joinpath(DATA, "genx_tie_map.csv")

"""Whether a string is a GenX time step label (t1, t2, ...)."""
is_timestep(x) = !ismissing(x) && occursin(r"^t\d+$", string(x))

"""
    genx_days(genx_dir; first_day=GENX_FIRST_DAY)

GenX representative days: NY net load (rep x 24), the flow into NY on each external line (a DataFrame of time step x
line, MW into NY), the calendar date each representative day copies (counted from `first_day`, the date of GenX's first
hour), NY's annual peak and the external lines. Returns a NamedTuple (load, flows, dates, peak, lines).
"""
function genx_days(genx_dir::AbstractString; first_day::Date=GENX_FIRST_DAY)
    net = read_table(joinpath(genx_dir, "system", "Network.csv"))
    nz = count(c -> length(c) > 1 && c[1] == 'z' && all(isdigit, c[2:end]), names(net))
    A = Matrix{Int}(net[:, ["z$z" for z in 1:nz]])
    ny = vec(sum(A[:, NY_GENX_ZONES]; dims=2))            # +1 NY origin, -1 NY destination, 0 otherwise
    inside = vec(sum(abs.(A[:, NY_GENX_ZONES]); dims=2)) .== 2
    external = (ny .!= 0) .& .!inside
    names_ = pystr.(net.transmission_path_name)
    for (name, s) in zip(names_[external], ny[external])  # orientation check against the path name
        origin_ny = startswith(split(name, "_to_")[1], "NY_Z_")
        origin_ny == (s > 0) || throw(AssertionError("$name: incidence $(s > 0 ? "+" : "")$s does not match the " *
                                                     "path name"))
    end

    flow = read_table(joinpath(genx_dir, "results", "flow.csv"))
    flow = flow[is_timestep.(flow[!, 1]), :]
    F = Float64.(Matrix(flow[:, 2:end]))
    flows = DataFrame(F[:, external] .* (.-ny[external])', names_[external])      # > 0 into NY

    raw = CSV.read(joinpath(genx_dir, "results", "power_balance.csv"), DataFrame; header=false, types=String,
                   missingstring=nothing)
    component = raw[1, 2:end]
    zone = [parse(Float64, x) for x in raw[2, 2:end]]
    body = raw[is_timestep.(raw[!, 1]), 2:end]
    B = [parse(Float64, x) for x in Matrix(body)]
    columns = findall(i -> component[i] == "Demand" && zone[i] in NY_GENX_ZONES, 1:length(component))
    demand = [-pairwise(B[t, columns], 1, length(columns)) for t in 1:size(B, 1)]
    nrep = length(demand) ÷ 24
    nrep * 24 == length(demand) == nrow(flows) || throw(AssertionError("GenX time steps are not whole days"))

    d = read_table(joinpath(genx_dir, "system", "Demand_data.csv"))
    year_load = zeros(nrow(d))                          # pandas sums the zones of each hour in order, from 0
    for z in NY_GENX_ZONES
        year_load = year_load .+ d[!, "Demand_MW_z$z"]
    end
    days = permutedims(reshape(year_load, 24, :))
    dates = Date[]
    for r in 1:nrep
        err = [maximum(abs.(days[i, :] .- demand[(24 * (r - 1) + 1):(24 * r)])) for i in 1:size(days, 1)]
        minimum(err) > 1.0 && throw(ArgumentError("GenX representative day $r matches no calendar day of " *
                                                   "Demand_data (off by $(pyformat("%.1f", minimum(err))) MW)"))
        push!(dates, first_day + Day(argmin(err) - 1))
    end
    return (load=permutedims(reshape(demand, 24, nrep)), flows=flows, dates=dates, peak=maximum(year_load),
            lines=names_[external])
end

"""
    match_days(local_load, norm_peak, gx; window=45)

For each local day of an ACORN year, the nearest GenX representative day within +-window calendar days. The window
widens by 15 days at a time if no GenX day falls inside it; days apart are counted by month and day, with 29 February
as 28 February. Distance is the RMS difference of the normalized 24-hour profiles.
"""
function match_days(local_load::AbstractVector, norm_peak::Real, gx; window::Integer=45)
    days = permutedims(reshape(local_load, 24, :)) ./ norm_peak
    gdays = gx.load ./ gx.peak
    gdoy = [dayofyear(Date(2019, month(d), min(day(d), daysinmonth(2019, month(d))))) - 1 for d in gx.dates]
    rows = DataFrame(local_date=String[], season=String[], genx_rep=Int[], genx_date=String[], days_apart=Int[],
                     rms_distance=Float64[], peak_norm=Float64[], genx_peak_norm=Float64[])
    for i in 1:size(days, 1)
        day = days[i, :]
        gap = abs.(gdoy .- (i - 1))
        gap = min.(gap, 365 .- gap)
        w = window
        while !any(gap .<= w)
            w += 15
        end
        cand = findall(gap .<= w)
        dist = [sqrt(pairwise((gdays[c, :] .- day) .^ 2, 1, 24) / 24) for c in cand]
        r = cand[argmin(dist)]
        date = Date(2019, 1, 1) + Day(i - 1)
        push!(rows, (Dates.format(date, "mm-dd"), SEASON[month(date)], r, Dates.format(gx.dates[r], "mm-dd"),
                     gap[r], minimum(dist), maximum(day), maximum(gdays[r, :])))
    end
    return rows
end

"""The GenX lines of a tie map row (empty if it names none)."""
map_lines(row) = [String(x) for x in split(pystr(row.genx_lines), ";") if !isempty(x) && x != "nan"]

"""
    map_fixed(row)

A tie map row's fixed limits, (import, export) in MW, or `nothing` if the row follows GenX's flows. A tie map
without the columns `fixed_import_mw` and `fixed_export_mw` follows GenX's flows in every row. A row must give both
limits or neither, neither limit may be negative, and a row with fixed limits must name no GenX lines.
"""
function map_fixed(row)
    all(c -> c in names(row), ("fixed_import_mw", "fixed_export_mw")) || return nothing
    import_mw, export_mw = row.fixed_import_mw, row.fixed_export_mw
    ismissing(import_mw) && ismissing(export_mw) && return nothing
    (ismissing(import_mw) || ismissing(export_mw)) &&
        throw(ArgumentError("$(row.source): the tie map gives one of fixed_import_mw and fixed_export_mw; give both"))
    isempty(map_lines(row)) || throw(ArgumentError("$(row.source): the tie map gives both GenX lines and fixed limits"))
    (import_mw < 0 || export_mw < 0) && throw(ArgumentError("$(row.source): negative fixed limit in the tie map"))
    return (Float64(import_mw), Float64(export_mw))
end

"""
    tie_caps(gx, day_map, sources, tie_map; fixed=nothing)

Hourly import and export limits (MW, local hours) for each tie. A tie's row in `tie_map` either names GenX lines, whose
summed flow times `share` sets its limits in each hour, or gives fixed limits (`fixed_import_mw` and `fixed_export_mw`)
for every hour, for a tie that GenX's flows into New York don't cover. `fixed` maps a tie's name to a limit in MW that
replaces GenX's flows or the row's fixed limits in every hour, for imports and exports alike (for a sensitivity run).
Every hourly limit is held to the tie's own limit.
"""
function tie_caps(gx, day_map::AbstractDataFrame, sources::AbstractDataFrame, tie_map::AbstractDataFrame;
                  fixed=nothing)
    fixed = something(fixed, Dict{String, Float64}())
    unknown = sort(collect(setdiff(Set(keys(fixed)), Set(sources.source))))
    isempty(unknown) || throw(ArgumentError("fixed caps for Sources the run does not have: $unknown"))
    hours = vec([24 * (r - 1) + h for h in 1:24, r in day_map.genx_rep])
    flows = gx.flows[hours, :]
    absent = sort(collect(setdiff(Set(sources.source), Set(tie_map.source))))
    isempty(absent) || throw(ArgumentError("Sources with no row in the tie map: $absent"))
    out = DataFrame()
    n = nrow(flows)
    for s in eachrow(sources)
        row = tie_map[findfirst(==(s.source), tie_map.source), :]
        limits = haskey(fixed, s.source) ? (Float64(fixed[s.source]), Float64(fixed[s.source])) : map_fixed(row)
        if limits !== nothing
            out[!, "$(s.source)_import"] = fill(min(limits[1], s.import_mw), n)
            out[!, "$(s.source)_export"] = fill(min(limits[2], s.export_mw), n)
            continue
        end
        lines = map_lines(row)
        unknown = sort(setdiff(lines, gx.lines))
        isempty(unknown) || throw(ArgumentError("$(s.source): GenX lines not in Network.csv: $unknown"))
        total = zeros(n)                       # pandas sums the lines of each hour in order, from 0
        for l in lines
            total = total .+ flows[!, l]
        end
        f = Float64(row.share) .* total
        out[!, "$(s.source)_import"] = min.(max.(f, 0.0), s.import_mw)
        out[!, "$(s.source)_export"] = min.(max.(.-f, 0.0), s.export_mw)
    end
    return out
end

min_hour(x::AbstractVector) = argmin(vec(sum(reshape(x, 24, :); dims=2))) - 1
min_hour(x::AbstractMatrix) = argmin(vec(sum(x; dims=1))) - 1

"""
    build_ties(genx_dir, run_dir, ts_dir, year, out_dir; label=nothing, norm_peak=nothing, offset=-5,
               tie_map_path=nothing, window=45, fixed=nothing, genx_first_day=Date(2012, 1, 1))
        -> (caps, day_map, summary)

Write hourly import and export limits for a run's ties, from the flows in a GenX solution or from fixed limits.

Each day of the weather year is matched to one of GenX's representative days: the one with the most similar hourly load
in New York, among those within `window` calendar days. In each hour, a tie's limits come from the flow `f` into New
York on its GenX lines, and stay within the tie's limits in the run's `external_interconnects.csv`:
- import limit: `min(import limit of the tie, max(f, 0))`
- export limit: `min(export limit of the tie, max(-f, 0))`

A tie that these flows don't cover takes the same limit in every hour, from the table of ties. These are three ties to
PJM that GenX's network lacks, and Hydro-Québec's ties to New England and Ontario.

# Arguments
- `genx_dir`: a GenX case directory with `results/` and `system/`.
- `run_dir`: the ACORN run's folder.
- `ts_dir`: the folder with the run's hourly series.
- `year`: the weather year.
- `out_dir`: the folder to write.
- `label`: the label in the file names; the year if none is given.
- `norm_peak`: the peak load, in MW, that the run's load is divided by before it is compared with GenX's, which is
  divided by GenX's own annual peak. The default is the year's own peak. Use one value for all years, such as the median
  annual peak of the historical years, so that a year with higher load matches GenX's days of higher load.
- `offset`: GenX's local time minus UTC, in hours. ACORN's series are in UTC.
- `tie_map_path`: a table of the GenX lines behind each tie, or its fixed limits, in place of the package's.
- `window`: how many calendar days away a GenX day may be. It grows by 15 days at a time if there is none.
- `fixed`: a `Dict` from a tie to one limit in MW, for every hour and both directions, such as
  `Dict("Source_PJM_75" => 1500)`.
- `genx_first_day`: the date of GenX's first hour.

The run's load is the sum of its four load series, scaled by `load_scaling`, less distributed solar and small hydro.

# Returns
- `caps`: the hourly limits in MW, with the columns `<tie>_import` and `<tie>_export`.
- `day_map`: the GenX day chosen for each day.
- `summary`: each tie's own limits, and the mean and highest of its hourly limits.

They are also written to `tie_limits_<label>.csv`, `genx_day_map_<label>.csv` and `tie_limits_<label>_summary.csv`. To
use the limits, leave `label` out and set ACORN's option `tie_limits` to `"tie_limits_{year}.csv"`.

# Example
```julia
caps, day_map, summary = GenXTools.build_ties("<GenX case>", "<ACORN.jl>/runs/my_run", "<series>", 1983, "<series>")
```
"""
function build_ties(genx_dir::AbstractString, run_dir::AbstractString, ts_dir::AbstractString, year::Integer,
                    out_dir::AbstractString; label=nothing, norm_peak=nothing, offset::Integer=-5,
                    tie_map_path=nothing, window::Integer=45, fixed=nothing, genx_first_day::Date=GENX_FIRST_DAY)
    label = something(label, year)
    gx = genx_days(genx_dir; first_day=genx_first_day)
    utc = net_load(run_dir, ts_dir, year)
    local_load = circshift(utc, offset)           # local[j] = utc[j - offset]; the year wraps at the ends
    if norm_peak === nothing
        norm_peak = maximum(utc)
        println("  no --norm-peak: normalizing by this year's own peak ($(pyformat("%.0f", norm_peak)) MW)")
    end
    day_map = match_days(local_load, norm_peak, gx; window)
    src = sources(joinpath(run_dir, "config", "grid"))
    tie_map = read_table(something(tie_map_path, default_tie_map()))
    caps_local = tie_caps(gx, day_map, src, tie_map; fixed)
    for (name, mw) in something(fixed, Dict())
        println("  $name: fixed cap $(pyformat("%.0f", mw)) MW in every hour, in place of GenX's flows")
    end
    for name in src.source
        haskey(something(fixed, Dict()), name) && continue
        map_fixed(tie_map[findfirst(==(name), tie_map.source), :]) === nothing && continue
        import_mw, export_mw = caps_local[1, "$(name)_import"], caps_local[1, "$(name)_export"]
        println("  $name: caps from the tie map's fixed limits in every hour, import $(pyformat("%.0f", import_mw)) " *
                "MW and export $(pyformat("%.0f", export_mw)) MW")
    end
    caps = DataFrame(circshift(Matrix(caps_local), (-offset, 0)), names(caps_local))
    hours = DateTime(2019, 1, 1):Hour(1):DateTime(2019, 12, 31, 23)
    mkpath(out_dir)
    write_table(joinpath(out_dir, "tie_limits_$(label).csv"), hcat(DataFrame(datetime=collect(hours)), caps);
                float_format="%.2f")
    write_table(joinpath(out_dir, "genx_day_map_$(label).csv"), day_map; float_format="%.4f")
    summary = src[:, ["source", "area", "bus", "zone", "import_mw", "export_mw"]]
    for d in ("import", "export")
        c = [caps[!, "$(s)_$(d)"] for s in summary.source]
        summary[!, "$(d)_cap_mean"] = np_mean.(c)
        summary[!, "$(d)_cap_max"] = maximum.(c)
        summary[!, "hours_$(d)_cap_0"] = [count(<=(0), x) for x in c]
    end
    write_table(joinpath(out_dir, "tie_limits_$(label)_summary.csv"), summary; float_format="%.1f")

    println("wrote $(joinpath(out_dir, "tie_limits_$(label).csv")): $(nrow(src)) Sources; GenX days used " *
            "$(length(unique(day_map.genx_rep))) of $(size(gx.load, 1))")
    println("  hour of lowest mean load: GenX $(min_hour(gx.load)), ACORN shifted $(min_hour(local_load)) " *
            "(UTC $(min_hour(utc))); these should agree within an hour or so")
    ny = src[in(NYISO_ZONES).(src.zone), :]        # the ties that end in New York
    total_import = vec(sum(Matrix(caps[:, ny.source .* "_import"]); dims=2))
    total_export = vec(sum(Matrix(caps[:, ny.source .* "_export"]); dims=2))
    println("  New York's total import cap: mean $(pyformat("%.0f", np_mean(total_import))) MW, max " *
            "$(pyformat("%.0f", maximum(total_import))); export cap: mean $(pyformat("%.0f", np_mean(total_export)))" *
            ", max $(pyformat("%.0f", maximum(total_export))); static import total " *
            "$(pyformat("%.0f", np_sum(ny.import_mw)))")
    return caps, day_map, summary
end
