# Stand-in hourly series for a run written by build_run, until its own series are computed from weather data.

"""The reference-run config file of each kind of unit that needs a series, and the series file it reads."""
const SERIES_FILES = ["wind_config.csv" => "wind", "solar_upv_config.csv" => "solar", "solar_dpv_config.csv" => "solar"]

"""The first field of a CSV file's header, as written (CSV.jl names an empty one Column1)."""
first_header(path::AbstractString) = String(split(readline(path), ",")[1])

"""
    borrow_series(run, reference, timeseries, years, out_dir) -> DataFrame

Copy stand-in wind and solar series for the units of a new run, so that it can run before their own series exist.

Each wind and solar unit takes the series of the reference run's nearest unit of the same kind (wind, utility solar or
distributed solar), in the same GenX zone if there is one. The series are those of another site, so use them only to
test a run.

# Arguments
- `run`: the folder of a run that [`build_run`](@ref) wrote.
- `reference`: the reference run's folder.
- `timeseries`: the folder with the reference run's hourly series.
- `years`: the weather years, such as `[1983]`.
- `out_dir`: the folder to write. Give it to ACORN as the run's series folder.

# Returns
One row per unit: `Name`, `file` (`wind` or `solar`), `config`, `borrowed` (the reference unit) and `km` (the distance
to it). `borrowed_series.csv` has the same table.

The function writes `wind_<year>.csv` and `solar_<year>.csv` to `out_dir`, and links the other files of `timeseries`
there.

# Example
```julia
GenXTools.borrow_series("<ACORN.jl>/runs/my_run", "<ACORN.jl>/runs/test_run", "<ACORN.jl>/time_series/historical",
                        [1983], "<ACORN.jl>/runs/my_run/time_series")
```
"""
function borrow_series(run::AbstractString, reference::AbstractString, timeseries::AbstractString, years,
                       out_dir::AbstractString)
    mkpath(out_dir)
    sites = read_table(joinpath(run, "config", "gen", "sites.csv"); types=Dict("pool" => String, "zone" => String))
    years = [y isa Integer ? Int(y) : parse(Int, y) for y in years]
    written = Set("$(kind)_$(y).csv" for kind in unique(last.(SERIES_FILES)) for y in years)
    for name in readdir(timeseries)
        target = joinpath(out_dir, name)
        if !(name in written) && !startswith(name, ".") && !ispath(target)
            symlink(realpath(joinpath(timeseries, name)), target)
        end
    end
    mapping = DataFrame(Name=String[], file=String[], config=String[], borrowed=String[], km=Float64[])
    for (config, kind) in SERIES_FILES
        ref = read_table(joinpath(reference, "config", "gen", config); types=Dict("zone" => String))
        ref.pool = pool_of.(pystr.(ref.zone))
        for u in eachrow(sites[pystr.(sites.config) .== config, :])
            cand = ref[ref.pool .== u.pool, :]
            nrow(cand) == 0 && (cand = ref)
            d = [haversine_km(u.latitude, u.longitude, lat, lon) for (lat, lon) in zip(cand.latitude, cand.longitude)]
            i = argmin(d)
            push!(mapping, (u.Name, kind, config, string(cand.Name[i]), d[i]))
        end
    end
    for y in years, kind in sort(unique(last.(SERIES_FILES)))
        path = joinpath(timeseries, "$(kind)_$(y).csv")
        src = read_series(path)
        m = mapping[mapping.file .== kind, :]
        absent = sort(setdiff(unique(m.borrowed), names(src)))
        isempty(absent) || throw(ArgumentError("$(kind)_$(y).csv has no series for reference units " *
                                               "$(absent[1:min(5, end)])"))
        out = DataFrame(first_header(path) => src[!, 1])
        for r in eachrow(m)
            out[!, r.Name] = src[!, r.borrowed]
        end
        write_table(joinpath(out_dir, "$(kind)_$(y).csv"), out)
    end
    write_table(joinpath(out_dir, "borrowed_series.csv"), mapping; float_format="%.1f")
    println("wrote stand-in wind and solar series for $(nrow(mapping)) units in $out_dir (median distance to the " *
            "borrowed site $(pyformat("%.0f", median_of(mapping.km))) km, max " *
            "$(pyformat("%.0f", isempty(mapping.km) ? NaN : maximum(mapping.km))) km)")
    return mapping
end

"""The median, as pandas computes it (NaN for no values)."""
function median_of(x::AbstractVector)
    v = sort(Float64.(x))
    n = length(v)
    n == 0 && return NaN
    return isodd(n) ? v[(n + 1) ÷ 2] : (v[n ÷ 2] + v[n ÷ 2 + 1]) / 2
end
