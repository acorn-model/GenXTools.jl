# The command line: julia --project=. -m GenXTools <command> --help for each command's options. The options of the
# commands that come from the package's earlier Python version keep the names they had there.

const GENX_HELP = "GenX case directory (results/capacity.csv) or an MGA combined capacity table"

"""A "KEY=VALUE" option split into its key and the value parsed by `parse_value`."""
function key_value(text::AbstractString, parse_value)
    parts = split(text, "=")
    length(parts) == 2 || throw(ArgumentError("expected KEY=VALUE, got $text"))
    return String(parts[1]) => parse_value(parts[2])
end

"""The range of years in `text`, given as "first-last" or as one year."""
function year_range(text::AbstractString)
    m = match(r"^\s*(\d+)\s*(?:-\s*(\d+)\s*)?$", text)
    m === nothing && throw(ArgumentError("expected years as FIRST-LAST, got $text"))
    first_year = parse(Int, m[1])
    last_year = m[2] === nothing ? first_year : parse(Int, m[2])
    last_year >= first_year || throw(ArgumentError("the last year comes before the first in $text"))
    return first_year:last_year
end

"""The MGA options shared by build, gas and neighbors."""
function add_mga_options!(s::ArgParseSettings)
    @add_arg_table! s begin
        "--case-id"
            help = "MGA table: the solution's case id"
        "--iter"
            dest_name = "iteration"
            arg_type = Int
            help = "MGA table: the solution's Iter"
        "--mga"
            help = "MGA table: Min, Max or Results"
    end
end

"""The settings for the command line. With `testing`, a parse error throws rather than exiting."""
function cli_settings(; testing::Bool=false)
    kw = testing ? (; exc_handler=ArgParse.debug_handler, exit_after_help=false) : (;)
    s = ArgParseSettings(; prog="julia --project=. -m GenXTools",
                         description="Turn a GenX capacity-expansion solution for New York into the inputs of an " *
                                     "ACORN production-cost run.", kw...)
    @add_arg_table! s begin
        "build"
            help = "write an ACORN run's config/gen/ from one GenX solution"
            action = :command
        "gas"
            help = "write thermal_config.csv: the existing gas fleet retired or duplicated to GenX's gas capacity"
            action = :command
        "series"
            help = "stand-in wind and solar series for a run written by build, borrowed from the nearest " *
                   "reference unit"
            action = :command
        "ties"
            help = "hourly import and export caps for the interconnect Sources, from GenX's least-cost flows or the " *
                   "tie map's fixed limits"
            action = :command
        "goldbook"
            help = "in-service dates of NY generators from the text of NYISO's Gold Book (pdftotext -layout)"
            action = :command
        "neighbors"
            help = "write a run's config/neighbors/: ISO-NE, PJM and IESO as load and generators on their external " *
                   "buses"
            action = :command
    end

    for (cmd, f) in [("build", "build_run"), ("gas", "build_gas"), ("series", "borrow_series"), ("ties", "build_ties"),
                     ("goldbook", "write_goldbook"), ("neighbors", "build_neighbors")]
        s[cmd].description = "The method, inputs and outputs are in the docstring of GenXTools.$f (in the Julia " *
                             "REPL, `using GenXTools` and then `?GenXTools.$f`)."
    end

    @add_arg_table! s["build"] begin
        "--genx"
            required = true
            help = GENX_HELP
    end
    add_mga_options!(s["build"])
    @add_arg_table! s["build"] begin
        "--cpa"
            help = "GenX CPA downscaling table (CPA_downscaled_capacity_<p>.csv or Selected_CPA_*.csv)"
        "--run"
            required = true
            help = "reference ACORN run directory (e.g. runs/test_run)"
        "--out"
            required = true
            help = "run directory to write"
        "--fleet"
            help = "existing fleet (default: the package's src/data/existing_thermal_fleet.csv)"
        "--fuel-prices"
            help = "ACORN's weekly fuel prices, for the gas units' COST_1"
        "--case"
            help = "GenX case directory, for the nuclear units' COST_1 (resources/Thermal.csv and " *
                   "system/Fuels_data.csv); needed when --genx is an MGA table"
        "--gas-scale"
            arg_type = Float64
            default = 1.0
            help = "multiplier on GenX's gas capacity"
        "--gas-method"
            default = "oldest_first"
            range_tester = in(METHODS)
            help = "how gas units are chosen for retirement: $(join(METHODS, ", "))"
        "--seed"
            arg_type = Int
            default = 0
            help = "seed for random gas retirement, hydrogen sampling and new nuclear units drawn with " *
                   "--nuclear-units sampled"
        "--pre-retire"
            help = "CSV of gas PTIDs to retire first"
        "--split-combined"
            action = :store_true
            help = "split the C&E and G-I gas targets by existing gas capacity, as acorn-julia does"
        "--hydrogen-heat-rate"
            default = string(HYDROGEN_HEAT_RATE)
            help = "hydrogen heat rate in MMBtu/MWh, the same for every unit (the default is test_run's), " *
                   "or \"plant\" for the capacity-weighted heat rate of the gas units each technology " *
                   "is matched to (with --within-zone anchor and matched units in the pool, of those at each unit's " *
                   "bus)"
        "--hydrogen-fuel-price"
            arg_type = Float64
            default = HYDROGEN_FUEL_PRICE
            help = "hydrogen fuel price in \$/MMBtu (the default is test_run's)"
        "--nuclear-bus"
            action = :append_arg
            metavar = "POOL=BUS"
            help = "bus for a pool's new nuclear, e.g. G-I=73 (repeatable)"
        "--nuclear-units"
            default = "pool"
            range_tester = in(("pool", "sampled"))
            help = "pool: each pool's new nuclear as one unit; sampled: as one or more units whose sizes are " *
                   "drawn from existing reactors (--nuclear-unit-sizes) and scaled to the pool's new nuclear"
        "--nuclear-unit-sizes"
            default = default_nuclear_unit_sizes()
            help = "CSV of reactors to draw unit sizes from, with columns plant, unit and mw (default: the " *
                   "operating US reactors in EIA-860 for 2019)"
        "--within-zone"
            default = "load"
            range_tester = in(WITHIN_ZONE)
            help = "load: storage, distributed solar and hydrogen spread over each zone's buses by " *
                   "baseline load; anchor: storage and distributed solar at each zone's largest-load bus, and " *
                   "hydrogen at the buses of the gas units it is matched to (retired or sampled)"
        "--transmission"
            help = "GenX's transmission builds, added to the reference run's interface and interconnect limits: a " *
                   "case directory (results/network_expansion.csv), that file, or an MGA study's " *
                   "combined_network_expansion table (the solution chosen by --case-id, --iter and --mga, as for " *
                   "--genx)"
        "--network"
            help = "GenX's Network.csv or its case directory, needed when --transmission is a file rather than a " *
                   "case directory"
        "--interface-limits"
            default = default_interface_limits()
            help = "with --transmission, New York's interface limits: rna2026 (default; NYISO's limits for 2030 to " *
                   "2034 from its 2026 Reliability Needs Assessment), rna2020 (for 2024 to 2030 from its 2020 " *
                   "assessment), genx (each interface GenX has lines for at GenX's existing plus new capacity, the " *
                   "others at rna2026's limits), or a CSV file that lists the reference run's interfaces"
        "--add-genx-builds"
            action = :store_true
            help = "with --transmission, widen New York's interfaces in --interface-limits (a table or a file, not " *
                   "genx) by GenX's builds; without it, they keep the limits of --interface-limits"
        "--offshore-sites"
            default = default_offshore_sites()
            help = "offshore wind lease sites: each pool's offshore wind is split over its sites in proportion to " *
                   "their mw, at the bus of each site's point of interconnection (default: the package's " *
                   "offshore_sites.csv); 'none' spreads offshore wind like the other wind"
    end

    @add_arg_table! s["gas"] begin
        "--genx"
            required = true
            help = GENX_HELP
    end
    add_mga_options!(s["gas"])
    @add_arg_table! s["gas"] begin
        "--out"
            required = true
            help = "thermal_config.csv to write, e.g. <ACORN.jl>/runs/<run>/config/gen/thermal_config.csv"
        "--scale"
            arg_type = Float64
            default = 1.0
            help = "multiply GenX's gas capacity"
        "--method"
            default = "oldest_first"
            range_tester = in(METHODS)
            help = "retirement order: $(join(METHODS, ", ")); oldest_first goes by Gold Book in-service date"
        "--split-combined"
            action = :store_true
            help = "split the C&E and G-I targets by existing gas capacity and match each NYISO zone on its own, " *
                   "as acorn-julia does, instead of matching each combined zone as one pool"
        "--seed"
            arg_type = Int
            default = 0
            help = "random seed for duplication and --method random"
        "--fleet"
            help = "existing fleet (default: the package's src/data/existing_thermal_fleet.csv)"
        "--fuel-prices"
            help = "ACORN's weekly fuel prices (time_series/fuelPriceWeekly_2023.csv), for COST_1 in \$/MWh"
        "--pre-retire"
            help = "CSV of PTIDs to retire first, e.g. the package's src/data/retired_generators_2025.csv " *
                   "(not done in acorn-julia)"
    end

    @add_arg_table! s["series"] begin
        "--run"
            required = true
            help = "run directory written by build"
        "--reference"
            required = true
            help = "reference run whose units have series (e.g. runs/test_run)"
        "--timeseries"
            required = true
            help = "the reference run's series (time_series/<climate>)"
        "--year"
            required = true
            nargs = '+'
            arg_type = Int
            help = "years of the series"
        "--out-dir"
            required = true
            help = "TIMESERIES_DIR for the new run"
    end

    @add_arg_table! s["ties"] begin
        "--genx"
            required = true
            help = "GenX case with results/ and system/ (least-cost run)"
        "--run"
            required = true
            help = "ACORN run directory (simulation.json, config/)"
        "--timeseries"
            required = true
            help = "time_series/<climate> directory"
        "--year"
            required = true
            arg_type = Int
            help = "year of the ACORN series"
        "--out-dir"
            required = true
        "--label"
            help = "year label in output names (default --year)"
        "--norm-peak"
            arg_type = Float64
            help = "reference NY load peak, MW (median annual peak of the historical years' gross load)"
        "--genx-utc-offset"
            arg_type = Int
            default = -5
            help = "GenX local time minus UTC, hours"
        "--genx-first-day"
            default = "2012-01-01"
            help = "date of GenX's first hour (its hours run 8,760 hours from it, 29 February included in a leap year)"
        "--tie-map"
            help = "tie map CSV: each Source's GenX lines and share, or its fixed limits (default " *
                   "src/data/genx_tie_map.csv)"
        "--window-days"
            arg_type = Int
            default = 45
            help = "match GenX days within this many days"
        "--fixed-cap"
            action = :append_arg
            metavar = "SOURCE=MW"
            help = "a cap in MW for one Source in every hour, both directions, in place of GenX's flows or the " *
                   "tie map's fixed limits, e.g. Source_PJM_75=1500 (repeatable)"
    end

    @add_arg_table! s["goldbook"] begin
        "text"
            required = true
            help = "pdftotext -layout output of the Gold Book"
        "--out"
            required = true
    end

    @add_arg_table! s["neighbors"] begin
        "--genx"
            required = true
            help = GENX_HELP * " (the least-cost solution, MGA = Results, unless --mga or --case-id is given)"
    end
    add_mga_options!(s["neighbors"])
    @add_arg_table! s["neighbors"] begin
        "--run"
            required = true
            help = "ACORN run directory (config/grid/ and simulation.json), such as one written by build; writes " *
                   "its config/neighbors/"
        "--load-dir"
            required = true
            help = "New York's load series (load_baseline_<year>.csv, load_resstock_<year>.csv, " *
                   "load_comstock_<year>.csv), for the monthly factors (not used with --growth genx)"
        "--years"
            required = true
            help = "years of the load series for the monthly factors, as first-last or one year (e.g. 1982-2019 " *
                   "or 1983; not used with --growth genx)"
        "--bus-shares"
            help = "table of region, bus_id and share that replaces the tie-rating shares of the regions it lists"
        "--case"
            help = "GenX case directory, for the nuclear and hydrogen units' heat rates (resources/Thermal.csv) " *
                   "and costs (with system/Fuels_data.csv) and, with --growth genx, its demand " *
                   "(system/Demand_data.csv); needed when --genx is an MGA table and either the solution has nuclear " *
                   "or hydrogen in a neighbor zone or --growth is genx"
        "--growth"
            default = "ny"
            range_tester = in(("ny", "efs", "genx"))
            help = "the neighbors' monthly load factors: ny (New York's, for every region), efs (New York's growth " *
                   "scaled by each region's EFS growth relative to New York's; IESO keeps New York's) or genx (each " *
                   "region's own, scaling its network load to the GenX case's demand month by month)"
        "--neighbor-load"
            help = "the neighbors' network load in 2012 weather (neighbor_load_2012.csv), for --growth genx"
        "--additive-growth"
            default = ""
            help = "regions, separated by commas, whose growth to GenX's demand is added to their load as a constant " *
                   "MW in each month (monthly_factors.csv's add_mw) instead of scaling it, for --growth genx"
        "--efs-dir"
            help = "EFS profiles by state (efs_<electrification>_<technology>_<state>.csv, as NYLoadModel.jl's " *
                   "download_efs writes them), for --growth efs"
        "--efs-electrification"
            default = "High"
            help = "EFS scenario's electrification, for --growth efs"
        "--efs-technology"
            default = "Moderate"
            help = "EFS scenario's technology advancement, for --growth efs"
        "--efs-year"
            arg_type = Int
            default = 2040
            help = "EFS model year whose growth from 2018 is taken, for --growth efs"
        "--thermal"
            default = "units"
            range_tester = in(("units", "type"))
            help = "the neighbors' thermal units: units (one per technology and bus) or type (one per fuel and unit " *
                   "type at each bus, with summed capacity and capacity-weighted heat rates and costs)"
        "--storage"
            default = "units"
            range_tester = in(("units", "bus"))
            help = "the neighbors' storage units: units (one per technology and bus) or bus (one per bus, with " *
                   "summed power and energy)"
        "--restore-retired"
            default = ""
            help = "regions, separated by commas, whose resources keep the capacity GenX retired (EndCap + RetCap)"
        "--firm"
            help = "JSON file of capacity requirements by region, each with requirement_mw, credit, and optionally " *
                   "credit_mw, fuel (gas, hydrogen or rng) and fuel_price; combustion turbines are added to meet " *
                   "them (FirmCapacity)"
    end
    return s
end

"""
    run_command(args; testing=false) -> Int

Run one of the package's commands, as the command line does.

# Arguments
- `args`: the words of the command, such as `["gas", "--genx", "<GenX case>", "--out", "thermal_config.csv"]`.
- `testing`: throw an error for a wrong argument instead of ending Julia.

# Returns
0, the exit code.

# Example
```julia
GenXTools.run_command(["gas", "--genx", "<GenX case>", "--out", "thermal_config.csv"])
```
"""
function run_command(args::AbstractVector{<:AbstractString}; testing::Bool=false)
    parsed = parse_args(args, cli_settings(; testing))
    parsed === nothing && return 0                   # --help, when testing
    cmd = parsed["%COMMAND%"]
    a = parsed[cmd]
    if cmd == "build"
        rate = a["hydrogen-heat-rate"] == "plant" ? "plant" : parse(Float64, a["hydrogen-heat-rate"])
        build_run(a["genx"], a["run"], a["out"]; cpa_path=a["cpa"], case_id=a["case-id"], iteration=a["iteration"],
                  mga=a["mga"], gas_scale=a["gas-scale"], gas_method=a["gas-method"], seed=a["seed"],
                  fleet_path=a["fleet"], fuel_prices=a["fuel-prices"], pre_retire=a["pre-retire"],
                  split_combined=a["split-combined"], hydrogen_heat_rate=rate,
                  hydrogen_fuel_price=a["hydrogen-fuel-price"],
                  nuclear_bus=Dict(key_value(x, v -> parse(Int, v)) for x in a["nuclear-bus"]),
                  nuclear_units=a["nuclear-units"], nuclear_unit_sizes=a["nuclear-unit-sizes"],
                  within_zone=a["within-zone"], transmission=a["transmission"], network=a["network"],
                  interface_limits=a["interface-limits"], add_genx_builds=a["add-genx-builds"],
                  offshore_sites=a["offshore-sites"] == "none" ? nothing : a["offshore-sites"], genx_case=a["case"])
    elseif cmd == "gas"
        build_gas(a["genx"], a["out"]; scale=a["scale"], method=a["method"], seed=a["seed"], fleet_path=a["fleet"],
                  fuel_prices=a["fuel-prices"], pre_retire=a["pre-retire"], split_combined=a["split-combined"],
                  case_id=a["case-id"], iteration=a["iteration"], mga=a["mga"])
    elseif cmd == "series"
        borrow_series(a["run"], a["reference"], a["timeseries"], a["year"], a["out-dir"])
    elseif cmd == "ties"
        build_ties(a["genx"], a["run"], a["timeseries"], a["year"], a["out-dir"]; label=a["label"],
                   norm_peak=a["norm-peak"], offset=a["genx-utc-offset"], tie_map_path=a["tie-map"],
                   window=a["window-days"], fixed=Dict(key_value(x, v -> parse(Float64, v)) for x in a["fixed-cap"]),
                   genx_first_day=Date(a["genx-first-day"]))
    elseif cmd == "goldbook"
        write_goldbook(a["text"], a["out"])
    elseif cmd == "neighbors"
        growth = nothing
        if a["growth"] == "efs"
            a["efs-dir"] === nothing && throw(ArgumentError("--growth efs needs --efs-dir"))
            growth = efs_growth(a["efs-dir"], a["efs-electrification"], a["efs-technology"], a["efs-year"])
        elseif a["growth"] == "genx"
            case = something(a["case"], isdir(a["genx"]) ? a["genx"] : nothing, Some(nothing))
            case === nothing && throw(ArgumentError("--growth genx needs the GenX case, for its demand: --case, or " *
                                                    "--genx as a case directory"))
            a["neighbor-load"] === nothing && throw(ArgumentError("--growth genx needs --neighbor-load"))
            additive = filter(!isempty, strip.(split(a["additive-growth"], ",")))
            growth = GenXGrowth(case, a["neighbor-load"]; additive)
        elseif !isempty(a["additive-growth"])
            throw(ArgumentError("--additive-growth needs --growth genx"))
        end
        restore_retired = String.(filter(!isempty, strip.(split(a["restore-retired"], ","))))
        firm = a["firm"] === nothing ? FirmCapacity[] :
               [FirmCapacity(region, d) for (region, d) in sort(collect(JSON.parsefile(a["firm"])); by=first)]
        build_neighbors(a["genx"], a["run"]; mga=a["mga"], iteration=a["iteration"], case_id=a["case-id"],
                        load_dir=a["load-dir"], years=year_range(a["years"]), bus_shares=a["bus-shares"],
                        genx_case=a["case"], growth, thermal=a["thermal"], storage=a["storage"], restore_retired,
                        firm)
    end
    return 0
end

(@main)(args) = run_command(args)
