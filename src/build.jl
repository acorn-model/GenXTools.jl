# Write an ACORN run's config/gen/ from one GenX solution. The method is in the docstring of `build_run`.

"""Copy the reference run's config/grid/, config/load/ and simulation.json into `out` where `out` lacks them."""
function copy_reference(run::AbstractString, out::AbstractString)
    for part in (joinpath("config", "grid"), joinpath("config", "load"))
        isdir(joinpath(out, part)) || cp(joinpath(run, part), joinpath(out, part))
    end
    isfile(joinpath(out, "simulation.json")) || cp(joinpath(run, "simulation.json"), joinpath(out, "simulation.json"))
end

"""Rows of a column table: the columns `pool`, `group` and `mw` for `capacity_check`."""
written_rows(pool, group, mw) = DataFrame(pool=collect(String, pool), group=fill(group, length(mw)),
                                          mw=collect(Float64, mw))

"""
    build_run(genx, run, out; cpa_path=nothing, case_id=nothing, iteration=nothing, mga=nothing, gas_scale=1.0,
              gas_method="oldest_first", seed=0, fleet_path=nothing, fuel_prices=nothing, pre_retire=nothing,
              split_combined=false, hydrogen_heat_rate=HYDROGEN_HEAT_RATE,
              hydrogen_fuel_price=HYDROGEN_FUEL_PRICE, nuclear_bus=nothing,
              nuclear_units="pool", nuclear_unit_sizes=default_nuclear_unit_sizes(), within_zone="load",
              transmission=nothing, network=nothing, interface_limits=default_interface_limits(),
              add_genx_builds=false, offshore_sites=default_offshore_sites(), genx_case=nothing)

Write an ACORN run's config/gen/ from one GenX solution: every generator and storage file.

Gas comes from `build_gas`, which reads the existing fleet from `fleet_path` (by default
data/existing_thermal_fleet.csv), and everything else from the siting rules (siting.jl). The new run starts from a
reference run, whose config/grid/, config/load/ and simulation.json are copied when the new run lacks them. Capacity
is placed at the reference run's buses, using their baseline load. Wind and solar without CPA locations are spread
over a pool's buses in proportion to the reference run's wind and utility solar capacity, and its hydro plants are
scaled to GenX's hydro capacity. Offshore wind goes to the lease sites of `offshore_sites` (by default
data/offshore_sites.csv), at the bus of each site's point of interconnection and with the lease area's centroid for
the weather series; with `offshore_sites=nothing` it is spread like the other wind.

`transmission` is GenX's network_expansion.csv, its case directory, or an MGA study's combined_network_expansion
table (read with the same `case_id`, `iteration` and `mga`). When it is given, `add_transmission` writes to
<out>/config/grid/ the interface limits `interface_limits` (by default `"rna2026"`, NYISO's limits for 2030 to 2034)
and the reference run's interconnect limits, widened by the solution's builds. With `add_genx_builds=true`, the builds
widen New York's interfaces too, and with `interface_limits="genx"`, GenX's own limits replace those of the interfaces
it has lines for (`add_transmission`). `network` is GenX's Network.csv or its case directory, needed when
`transmission` is a file rather than a case directory.

Writes to <out>/config/gen/:
- thermal_config.csv (with `build_gas`'s _matching.csv and _retired.csv), nuclear_config.csv, hydrogen_config.csv,
  pumped_config.csv, storage_config.csv, wind_config.csv, solar_upv_config.csv, solar_dpv_config.csv and
  hydro_config.csv, in ACORN's columns. nuclear_config.csv's COST_1 is each unit's marginal cost in \$/MWh, from
  the GenX case's nuclear resources (`thermal_costs`): fuel price times heat rate plus variable O&M. The case is
  `genx_case`, or `genx` when it is a case directory, and a solution with nuclear and no case is an error.
  nuclear_config.csv's floor_practice and floor_engineering are New York's nuclear output floors, as fractions of
  available capacity, from data/nuclear_output_floors.csv (`nuclear_floors`). New nuclear is one unit per pool with
  `nuclear_units="pool"`; with `nuclear_units="sampled"`, it is one or more units whose sizes are drawn at random,
  seeded by `seed`, from the reactors in `nuclear_unit_sizes` (by default the operating US reactors in EIA-860 for
  2019), as `nuclear` describes;
- sites.csv: one row per unit that needs an hourly series (wind, utility and distributed solar, hydro), with its
  config file, class, GenX resource, pool, zone, bus, latitude and longitude for the weather series, and Pmax. The
  source column says how the unit was placed: cpa (from candidate project areas; cpas and max_km give the number of
  CPAs and the largest CPA-to-bus distance), lease (offshore wind at a lease site), reference (in proportion to the
  reference run's units), even (evenly
  over the pool's buses), bus load (in proportion to the buses' baseline load), bus (at a zone's largest-load bus,
  with within_zone="anchor") or reference plant (a scaled hydro plant). The weather repository reads this file;
- capacity_check.csv: GenX's capacity and the capacity written, per pool and group of classes;
- nuclear_report.csv and hydrogen_report.csv: the nuclear units kept and the gas units each hydrogen technology was
  matched to;
- nuclear_drawn_units.csv, with `nuclear_units="sampled"`: each new nuclear unit, its pool, bus and Pmax, and the
  reactor its size was drawn from.

Wind and solar units get new names (<technology>_<bus>, <technology>_<site> for offshore wind at a lease site,
dpv_<bus>) that the reference run's series files lack; until
the weather repository writes their series, `borrow_series` copies the series of the nearest reference unit.
"""
function build_run(genx::AbstractString, run::AbstractString, out::AbstractString; cpa_path=nothing, case_id=nothing,
                   iteration=nothing, mga=nothing, gas_scale::Real=1.0, gas_method::AbstractString="oldest_first",
                   seed::Integer=0, fleet_path=nothing, fuel_prices=nothing, pre_retire=nothing,
                   split_combined::Bool=false,
                   hydrogen_heat_rate=HYDROGEN_HEAT_RATE, hydrogen_fuel_price::Real=HYDROGEN_FUEL_PRICE,
                   nuclear_bus=nothing, nuclear_units::AbstractString="pool",
                   nuclear_unit_sizes=default_nuclear_unit_sizes(), within_zone::AbstractString="load",
                   transmission=nothing, network=nothing,
                   interface_limits::AbstractString=default_interface_limits(), add_genx_builds::Bool=false,
                   offshore_sites=default_offshore_sites(), genx_case=nothing)
    nuclear_units in ("pool", "sampled") ||
        throw(ArgumentError("nuclear_units is \"pool\" or \"sampled\", not $(repr(nuclear_units))"))
    cap = read_capacity(genx; case_id, iteration, mga)
    nuclear_resources = cap.resource[cap.cls .== "nuclear"]
    case = something(genx_case, isdir(genx) ? genx : nothing, Some(nothing))
    isempty(nuclear_resources) || case !== nothing ||
        throw(ArgumentError("the solution has nuclear: give the GenX case (--case, or genx_case) for its costs"))
    nuclear_costs = isempty(nuclear_resources) ? Dict{String, Float64}() :
                    Dict(r => c for (r, (_, c)) in thermal_costs(case, nuclear_resources))
    gen = joinpath(out, "config", "gen")
    mkpath(gen)
    realpath(out) == realpath(run) || copy_reference(run, out)
    transmission === nothing ||
        add_transmission(transmission, run, out; network, case_id, iteration, mga, interface_limits, add_genx_builds)
    ref = joinpath(run, "config", "gen")
    buses = read_buses(run)

    kept, _, retired = build_gas(genx, joinpath(gen, "thermal_config.csv"); scale=gas_scale, method=gas_method, seed,
                                 fleet_path, fuel_prices, pre_retire, split_combined, case_id, iteration, mga)
    fleet = read_fleet(fleet_path; fuel_prices)
    fleet = fleet[fleet.FuelType .== "Natural Gas", :]
    if pre_retire !== nothing
        gone = Set(read_table(pre_retire).PTID)
        fleet = fleet[.!in(gone).(fleet.PTID), :]
    end

    unit_sizes = nuclear_units == "sampled" ? nuclear_unit_sizes : nothing
    nuclear_rows, nuclear_report, nuclear_drawn = nuclear(cap, buses; new_bus=nuclear_bus, costs=nuclear_costs,
                                                          unit_sizes, seed)
    ny_floors = nuclear_floors("NY", np_sum(nuclear_rows.Pmax))
    nuclear_rows.floor_practice = fill(ny_floors.practice, nrow(nuclear_rows))
    nuclear_rows.floor_engineering = fill(ny_floors.engineering, nrow(nuclear_rows))
    add_ratings!(nuclear_rows, "Pmax", fill(summer_ratio("NY", "Nuclear"), nrow(nuclear_rows)))
    hydrogen_units, hydrogen_report = hydrogen(cap, buses, fleet, retired; heat_rate=hydrogen_heat_rate,
                                               fuel_price=hydrogen_fuel_price, seed, within_zone)
    pumped = pumped_hydro(cap, buses)
    battery = storage(cap, buses; within_zone)
    dpv = distributed_solar(cap, buses; within_zone)
    hydro_units = hydro(cap, read_table(joinpath(ref, "hydro_config.csv"); types=Dict("zone" => String)))
    cpas = nothing
    if cpa_path !== nothing
        cpas, it, dropped = read_cpas(cpa_path, cap)
        println("CPA table: iter $it; $(nrow(cpas)) CPAs in New York; $(nrow(dropped)) clusters with capacity but no " *
                "CPA in New York ($(pyformat("%.0f", np_sum(dropped.EndCap))) MW, spread over their pools' buses in " *
                "proportion to the reference run's capacity instead)")
    end
    offshore = offshore_sites === nothing ? nothing : read_offshore_sites(offshore_sites)
    wind = wind_solar(cap, buses, WIND, read_table(joinpath(ref, "wind_config.csv")), cpas; offshore)
    upv = wind_solar(cap, buses, SOLAR, read_table(joinpath(ref, "solar_upv_config.csv")), cpas)

    unit_cols = ["Name", "bus_id", "zone", "latitude", "longitude", "Pmax"]
    for (name, df) in ["nuclear_config.csv" => nuclear_rows, "hydrogen_config.csv" => hydrogen_units,
                       "pumped_config.csv" => pumped, "storage_config.csv" => battery, "solar_dpv_config.csv" => dpv,
                       "hydro_config.csv" => hydro_units, "wind_config.csv" => wind[:, unit_cols],
                       "solar_upv_config.csv" => upv[:, unit_cols]]
        write_table(joinpath(gen, name), df)
    end
    cp(default_rating_temperatures(), joinpath(gen, "rating_temperatures.csv"); force=true)
    write_table(joinpath(gen, "nuclear_report.csv"), nuclear_report; float_format="%.1f")
    unit_sizes === nothing || write_table(joinpath(gen, "nuclear_drawn_units.csv"), nuclear_drawn; float_format="%.1f")
    write_table(joinpath(gen, "hydrogen_report.csv"), hydrogen_report; float_format="%.2f")

    dpv_source = within_zone == "load" ? "bus load" : "bus"
    # wind and solar rows (cls nothing) keep their own class, resource, pool, source and CPA columns
    site_rows(df, config, cls, source) = DataFrame(Name=df.Name, config=fill(config, nrow(df)),
                                                    cls=cls === nothing ? df.cls : fill(cls, nrow(df)),
                                                    resource=cls === nothing ? df.resource : fill(missing, nrow(df)),
                                                    pool=cls === nothing ? df.pool : pool_of.(df.zone), zone=df.zone,
                                                    bus_id=df.bus_id, latitude=df.latitude, longitude=df.longitude,
                                                    Pmax=df.Pmax,
                                                    source=source === nothing ? df.source : fill(source, nrow(df)),
                                                    cpas=cls === nothing ? Float64.(df.cpas) : fill(NaN, nrow(df)),
                                                    max_km=cls === nothing ? df.max_km : fill(NaN, nrow(df)))
    sites = vcat(site_rows(wind, "wind_config.csv", nothing, nothing),
                 site_rows(upv, "solar_upv_config.csv", nothing, nothing),
                 site_rows(dpv, "solar_dpv_config.csv", "distributed_solar", dpv_source),
                 site_rows(hydro_units, "hydro_config.csv", "hydro", "reference plant"))
    write_table(joinpath(gen, "sites.csv"), sites)

    written = vcat(written_rows(pool_of.(kept.zone), "natural_gas", kept.Pmax),
                   written_rows(pool_of.(nuclear_rows.zone), "nuclear", nuclear_rows.Pmax),
                   written_rows(pool_of.(hydrogen_units.zone), "hydrogen", hydrogen_units.pmax),
                   written_rows(pool_of.(pumped.zone), "pumped_hydro", pumped.power_mw),
                   written_rows(pool_of.(battery.zone), "battery", battery.EndCap),
                   DataFrame(pool=sites.pool, group=[get(CHECK_GROUP, c, c) for c in sites.cls], mw=sites.Pmax))
    check = capacity_check(cap, written)
    write_table(joinpath(gen, "capacity_check.csv"), check; float_format="%.1f")
    println("wrote $gen: $(nrow(nuclear_rows)) nuclear, $(nrow(hydrogen_units)) hydrogen, $(nrow(pumped)) pumped " *
            "hydro, $(nrow(battery)) storage, $(nrow(wind)) wind, $(nrow(upv)) utility solar, $(nrow(dpv)) " *
            "distributed solar and $(nrow(hydro_units)) hydro units")
    off = check[(abs.(check.difference_mw) .> 1) .& (check.note .== ""), :]
    if nrow(off) == 0
        println("capacity written is within 1 MW of GenX's in every pool and group")
    else
        println("capacity written differs from GenX's by more than 1 MW:")
        show(stdout, MIME("text/plain"), rounded(off); summary=false, eltypes=false, show_row_number=false)
        println()
    end
    skipped = check[check.note .!= "", :]
    for g in unique(skipped.group)
        s = skipped[skipped.group .== g, :]
        println("$g not written ($(first(s.note))): " *
                join(["$(pyformat("%.0f", r.genx_mw)) MW in $(r.pool)" for r in eachrow(s)], ", "))
    end
    return check
end
