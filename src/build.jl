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
    build_run(genx, run, out; cpa_path=nothing, case_id=nothing, iteration=nothing, mga=nothing, genx_case=nothing,
              gas_scale=1.0, gas_method="oldest_first", fleet_path=nothing, fuel_prices=nothing, pre_retire=nothing,
              split_combined=false, hydrogen_heat_rate=6.08, hydrogen_fuel_price=29.26, nuclear_bus=nothing,
              nuclear_units="pool", nuclear_unit_sizes=<package table>, within_zone="load",
              offshore_sites=<package table>, transmission=nothing, network=nothing, interface_limits="rna2026",
              add_genx_builds=false, seed=0) -> DataFrame

Write an ACORN run folder from one GenX solution: every generator and storage table.

The new run starts from an existing one, the reference run. Its `config/grid/`, `config/load/` and `simulation.json` are
copied if the new folder has none. The guide page "How units are placed" gives the rules, and "Outputs" the files.

# Arguments
- `genx`: a GenX case directory, or a combined table of many solutions.
- `run`: the reference run's folder, such as ACORN's `runs/test_run`.
- `out`: the run folder to write.

The solution:
- `case_id`, `iteration`, `mga`: in a combined table, the solution to take: its `case id`, or its `Iter` and `MGA`
  (`"Min"`, `"Max"`, or `"Results"` for the least-cost solution). Leave them out for a case directory.
- `genx_case`: the GenX case with the nuclear units' costs. Needed if `genx` is a combined table and the solution has
  nuclear.
- `cpa_path`: a table of sites for GenX's new wind and solar.

Gas units:
- `gas_scale`: a multiplier on GenX's gas capacity.
- `gas_method`: the order in which units are retired: `"oldest_first"`, `"highest_cost_first"`, `"lowest_cost_first"`,
  `"largest_first"`, `"smallest_first"` or `"random"`.
- `fleet_path`: a table of existing thermal units, in place of the package's.
- `fuel_prices`: ACORN's file of weekly fuel prices, in dollars per MMBtu, for ranking units by cost.
- `pre_retire`: a CSV file with the column `PTID`: gas units to remove before the matching.
- `split_combined`: match zones C and E, and G, H and I, one at a time instead of together.

Nuclear and hydrogen units:
- `nuclear_units`: `"pool"` for one new unit in each GenX zone, or `"sampled"` for one or more with sizes drawn from
  existing reactors.
- `nuclear_unit_sizes`: for `"sampled"`, a CSV file of reactors with the columns `plant`, `unit` and `mw`.
- `nuclear_bus`: a `Dict` from GenX zone to the bus of its new nuclear, such as `Dict("G-I" => 73)`.
- `hydrogen_heat_rate`: the heat rate of every hydrogen unit, in MMBtu/MWh, or `"plant"` for that of the gas units it is
  matched to.
- `hydrogen_fuel_price`: the price of hydrogen, in dollars per MMBtu.

Where units go:
- `within_zone`: `"load"` spreads storage, distributed solar and hydrogen over a zone's buses by load. `"anchor"` puts
  storage and distributed solar at the bus with the most load in each NYISO zone, and hydrogen at the buses of its gas
  units.
- `offshore_sites`: a table of offshore lease sites, or `nothing` to spread offshore wind like the other wind.

Transmission:
- `transmission`: GenX's new lines, as in [`GenXTools.add_transmission`](@ref). Without it, the reference run's limits
  stay.
- `network`, `interface_limits`, `add_genx_builds`: passed on to [`GenXTools.add_transmission`](@ref).

Random draws:
- `seed`: the seed for copied gas units, random retirement, the gas units matched to hydrogen, and sampled reactors.

# Returns
The comparison of the capacity written with GenX's, as in `capacity_check.csv`: the columns `pool`, `group`, `genx_mw`,
`written_mw`, `difference_mw` and `note`.

# Example
```julia
using GenXTools
check = GenXTools.build_run("<GenX case>", "<ACORN.jl>/runs/test_run", "<ACORN.jl>/runs/my_run")
```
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
    biomass_units = biomass(cap, buses)
    nrow(biomass_units) == 0 || write_table(joinpath(gen, "thermal_config.csv"), vcat(kept, biomass_units))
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
                   written_rows(pool_of.(biomass_units.zone), "biomass", biomass_units.Pmax),
                   written_rows(pool_of.(nuclear_rows.zone), "nuclear", nuclear_rows.Pmax),
                   written_rows(pool_of.(hydrogen_units.zone), "hydrogen", hydrogen_units.pmax),
                   written_rows(pool_of.(pumped.zone), "pumped_hydro", pumped.power_mw),
                   written_rows(pool_of.(battery.zone), "battery", battery.EndCap),
                   DataFrame(pool=sites.pool, group=[get(CHECK_GROUP, c, c) for c in sites.cls], mw=sites.Pmax))
    check = capacity_check(cap, written)
    write_table(joinpath(gen, "capacity_check.csv"), check; float_format="%.1f")
    println("wrote $gen: $(nrow(nuclear_rows)) nuclear, $(nrow(hydrogen_units)) hydrogen, $(nrow(biomass_units)) " *
            "biomass, $(nrow(pumped)) pumped hydro, $(nrow(battery)) storage, $(nrow(wind)) wind, $(nrow(upv)) " *
            "utility solar, $(nrow(dpv)) distributed solar and $(nrow(hydro_units)) hydro units")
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
