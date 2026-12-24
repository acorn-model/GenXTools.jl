# What the package reads from an ACORN run (ACORN.jl: https://github.com/acorn-model/ACORN.jl).
#
# A run directory holds simulation.json and config/{gen,grid,load}/; its hourly series are in a separate
# time_series/<climate> directory, one file per series and year (load_baseline_1983.csv, hydro_1983.csv, ...), 8760
# rows on the 2019 calendar in UTC.

"""The zone of each bus in a run's `config/grid/bus_config.csv` (a Dict busIdx => zone)."""
function bus_zones(grid_dir::AbstractString)
    bus = read_table(joinpath(grid_dir, "bus_config.csv"); types=Dict("zone" => String))
    return Dict(zip(Int.(bus.busIdx), String.(strip.(pystr.(bus.zone)))))
end

"""
    sources(grid_dir)

ACORN's ties to other regions, by the names of its model script, with their own import and export limits (MW): columns
source, area, bus, zone, `import_mw` and `export_mw`.
"""
function sources(grid_dir::AbstractString)
    ext = read_table(joinpath(grid_dir, "external_interconnects.csv"))
    zone = bus_zones(grid_dir)
    return DataFrame(source=["Source_$(n)_$(b)" for (n, b) in zip(ext.name, ext.bus_id)],
                     area=String.(ext.interface), bus=Int.(ext.bus_id), zone=[zone[b] for b in ext.bus_id],
                     import_mw=Float64.(ext.if_max_mw), export_mw=Float64.(.-ext.if_min_mw))
end

"""A series file of a run (first column the time stamps, kept as text), as a DataFrame."""
read_series(path::AbstractString) = read_table(path; types=Dict(1 => String))

"""
    net_load(run_dir, ts_dir, year)

NY net load (8760 hours, UTC) as ACORN's model script builds it, before its per-bus clamp at 0: the sum over load
components of scaling x zone series (participation factors sum to 1 in each zone), minus distributed PV and small
hydro.
"""
function net_load(run_dir::AbstractString, ts_dir::AbstractString, year::Integer)
    scaling = JSON.parsefile(joinpath(run_dir, "simulation.json"))["load_scaling"]
    total = zeros(8760)
    for (key, name) in [("base", "baseline"), ("res", "resstock"), ("com", "comstock"), ("ev", "ev")]
        cfg = read_table(joinpath(run_dir, "config", "load", "load_$(name)_config.csv"); types=Dict("zone" => String))
        ts = read_series(joinpath(ts_dir, "load_$(name)_$(year).csv"))
        zones, (pf,) = group_sum(cfg.zone, cfg.participation_factor)
        component = zeros(8760)                 # Python's sum() over the zones starts from 0
        for (z, f) in zip(zones, pf)
            component = component .+ f .* Float64.(ts[!, z])
        end
        total = total .+ Float64(scaling[key]) .* component
    end
    gen = joinpath(run_dir, "config", "gen")
    dpv = read_table(joinpath(gen, "solar_dpv_config.csv"))
    solar = read_series(joinpath(ts_dir, "solar_$(year).csv"))
    removed = zeros(8760)
    for r in eachrow(dpv)
        removed = removed .+ r.Pmax .* Float64.(solar[!, r.Name])
    end
    total = total .- removed
    hyd = read_table(joinpath(gen, "hydro_config.csv"))
    hydro = read_series(joinpath(ts_dir, "hydro_$(year).csv"))
    removed = zeros(8760)
    for r in eachrow(hyd)
        lowercase(pystr(r.is_small)) in ("true", "1") || continue
        removed = removed .+ r.Pmax .* Float64.(hydro[!, r.Name])
    end
    return total .- removed
end
