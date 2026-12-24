# The New York buses of an ACORN run, and the ways capacity is spread over them.
#
# Every unit sits at a bus of the run and, except for wind and solar placed from CPAs (siting.jl), takes the bus's
# coordinates. Within a pool, capacity is split across the pool's buses in proportion to the reference run's capacity
# of the same kind at each bus, evenly, or to the bus nearest a point.

const EARTH_RADIUS_KM = 6371.0

"""
    read_buses(run_dir)

NY buses of a run: `bus_id`, name, zone, latitude, longitude, pool and load (the bus's baseline `load_MW` in
`config/load/load_baseline_config.csv`, 0 for a bus with no load).
"""
function read_buses(run_dir::AbstractString)
    b = read_table(joinpath(run_dir, "config", "grid", "bus_config.csv"); types=Dict("zone" => String))
    zone = strip.(pystr.(b.zone))
    b = b[in(NYISO_ZONES).(zone), :]
    zone = String.(zone[in(NYISO_ZONES).(zone)])
    cfg = read_table(joinpath(run_dir, "config", "load", "load_baseline_config.csv"))
    load = group_sum_dict(cfg.bus_id, cfg.load_MW)
    out = DataFrame(bus_id=Int.(b.busIdx), name=String.(strip.(pystr.(b.name))), zone=zone,
                    latitude=Float64.(b.ycoord), longitude=Float64.(b.xcoord))
    out.pool = pool_of.(out.zone)
    out.load = [Float64(get(load, i, 0.0)) for i in out.bus_id]
    return out
end

"""The buses of one pool; an error if the run has none there."""
function in_pool(buses::AbstractDataFrame, pool::AbstractString)
    b = buses[buses.pool .== pool, :]
    nrow(b) == 0 && throw(ArgumentError("the run has no bus in pool $pool"))
    return b
end

"""
    spread(total, buses, weights=nothing)

Split `total` over `buses` in proportion to `weights` (evenly if `weights` is nothing or sums to 0). Returns the bus
ids and their shares of `total`; buses with zero weight get 0.
"""
function spread(total::Real, buses::AbstractDataFrame, weights=nothing)
    w = weights === nothing ? ones(nrow(buses)) : Float64.(collect(weights))
    np_sum(w) <= 0 && (w = ones(nrow(buses)))
    s = np_sum(w)
    return collect(buses.bus_id), total .* w ./ s
end

"""Split `total` in proportion to a reference capacity per bus (a Dict `bus_id` => MW), or evenly if the reference has
no capacity at these buses."""
by_reference(total::Real, buses::AbstractDataFrame, reference_mw::AbstractDict) =
    spread(total, buses, [Float64(get(reference_mw, b, 0.0)) for b in buses.bus_id])

# On macOS, where the parity checks ran, numpy's sin, cos and arcsin give the C library's results. For arguments in the
# range of the genx_lc distances, Julia's own sin and cos differ from them in the last bit for 3 to 4% of arguments,
# and asin for 0.8%; calling the C library gives the same distances as the Python version. On Linux this calls
# glibc's libm, which has not been checked against numpy.
const LIBM = Sys.isapple() ? "libSystem.B.dylib" : "libm.so.6"
c_sin(x::Float64) = ccall((:sin, LIBM), Float64, (Float64,), x)
c_cos(x::Float64) = ccall((:cos, LIBM), Float64, (Float64,), x)
c_asin(x::Float64) = ccall((:asin, LIBM), Float64, (Float64,), x)

"""Great-circle distance (km) between points given in degrees, with the C library's trigonometric functions."""
function haversine_km(lat1::Real, lon1::Real, lat2::Real, lon2::Real)
    p1, p2 = deg2rad(Float64(lat1)), deg2rad(Float64(lat2))
    dp, dl = p2 - p1, deg2rad(Float64(lon2) - Float64(lon1))
    a = c_sin(dp / 2)^2 + c_cos(p1) * c_cos(p2) * c_sin(dl / 2)^2
    return 2 * EARTH_RADIUS_KM * c_asin(sqrt(a))
end

"""`bus_id` of the bus nearest each point, by great-circle distance, and the distance (km)."""
function nearest(latitude::AbstractVector, longitude::AbstractVector, buses::AbstractDataFrame)
    ids, km = Int[], Float64[]
    for (lat, lon) in zip(latitude, longitude)
        d = [haversine_km(lat, lon, blat, blon) for (blat, blon) in zip(buses.latitude, buses.longitude)]
        i = argmin(d)
        push!(ids, buses.bus_id[i])
        push!(km, d[i])
    end
    return ids, km
end
