# Read GenX capacity results for New York into one table, with each resource assigned to a class.
#
# Two layouts are read:
#   - a GenX case directory, whose results/capacity.csv holds one solution (e.g. the least-cost run);
#   - the combined table of an MGA (modeling to generate alternatives) study (a CSV file, or a workbook, which needs
#     XLSX.jl), which stacks many solutions identified by the columns "case id", Iter and MGA. One solution has to be
#     chosen with case_id, or with iteration and mga.
#
# GenX names a New York resource NY_Z_<zone>_<technology>, e.g. NY_Z_C&E_utilitypv_class1_moderate_3_m_primefarmland_1.
# Each technology is assigned a class by the first pattern in CLASSES that matches its whole name. Every class is named,
# and a technology no pattern matches is an error, so a new GenX resource can't drop out of the downscaling unnoticed.

"""(pattern for the whole technology name, class). Patterns are tried in order."""
const CLASSES = [
    (r"battery(_8hour)?_moderate_\d+", "battery"),
    (r"biomass_\d+", "biomass"),
    (r"(conventional|small)_hydroelectric_\d+", "hydro"),
    (r"hydroelectric_pumped_storage_\d+", "pumped_hydro"),
    (r"hydrogen_.+", "hydrogen"),
    # existing units (natural_gas_*) and new builds (naturalgas_*), including GenX's 95% CCS combined cycle
    (r"natural_gas_(fired_combined_cycle|fired_combustion_turbine|steam_turbine)_\d+|naturalgas_.+", "natural_gas"),
    (r"nuclear(_nuclear_moderate)?_\d+", "nuclear"),
    (r"onshore_wind_turbine_\d+", "onshore_wind_existing"),
    (r"landbasedwind_.+", "onshore_wind_new"),
    (r"offshorewind_.+", "offshore_wind"),
    (r"solar_photovoltaic_\d+", "solar_existing"),
    (r"utilitypv_.+", "solar_new"),
    (r"(res|comm)pv_.+", "rooftop_pv"),
    (r"distributed_generation_\d+", "distributed_generation"),
    # space heating and cooling, water heating and light-duty transport demand that GenX can shift in time
    (r"(res|comm)_(space_heat_cool|water_heat)_\d+|trans_light_duty_\d+", "flexible_demand"),
]
const CAPACITY_COLUMNS = ["EndCap", "EndEnergyCap", "EndChargeCap", "StartCap", "NewCap", "RetCap"]
const SOLUTION_COLUMNS = ["case id", "Iter", "MGA"]

"""Whether `pattern` matches the whole of `s`, as Python's `re.fullmatch`."""
fullmatch(pattern::Regex, s::AbstractString) = occursin(Regex("^(?:" * pattern.pattern * ")\\z"), s)

"""The class of a GenX technology name (the part of a resource name after `NY_Z_<zone>_`)."""
function classify(technology::AbstractString)
    for (pattern, cls) in CLASSES
        fullmatch(pattern, technology) && return cls
    end
    throw(ArgumentError("GenX technology $(repr(technology)) matches no class in GenXTools.CLASSES"))
end

"""
    read_xlsx_table(path)

The first sheet of an Excel workbook as a DataFrame. GenXTools' XLSX extension defines it; `using XLSX` loads the
extension.
"""
function read_xlsx_table end

const XLSX_ID = Base.PkgId(Base.UUID("fdbf4ff8-1666-58a4-91e7-1b58723a45e0"), "XLSX")

"""
    read_any_table(path)

A table read from a .csv file or an .xlsx workbook. Reading a workbook needs XLSX.jl in an environment on the load path
(the active project, or a shared environment such as the default one); it is loaded here if it isn't yet.
"""
function read_any_table(path::AbstractString)
    lowercase(splitext(path)[2]) in (".xlsx", ".xls") || return read_table(path)
    if Base.get_extension(@__MODULE__, :GenXToolsXLSXExt) === nothing
        try
            Base.require(XLSX_ID)
        catch
            error("reading $path needs XLSX.jl in an environment on the load path, e.g. the default one: " *
                  "julia -e 'using Pkg; Pkg.add(\"XLSX\")'")
        end
    end
    return Base.invokelatest(read_xlsx_table, path)
end

read_genx_table(path::AbstractString) = read_any_table(isdir(path) ? joinpath(path, "results", "capacity.csv") : path)

"""An integer from a number or a numeric string, or `missing` (as pandas' `to_numeric(errors="coerce")`)."""
function to_int_or_missing(x)
    ismissing(x) && return missing
    v = x isa Real ? Float64(x) : something(tryparse(Float64, string(x)), NaN)
    return isfinite(v) && isinteger(v) ? Int(v) : missing
end

"""A column of numbers as Float64, keeping missing values."""
function float_column(v::AbstractVector)
    out = [ismissing(x) ? missing : Float64(x) for x in v]
    return any(ismissing, out) ? out : Vector{Float64}(out)
end

"""
    select_solution(table; case_id=nothing, iteration=nothing, mga=nothing)

The rows of one solution in an MGA combined table (a table without "case id" is returned as it is).
"""
function select_solution(table::AbstractDataFrame; case_id=nothing, iteration=nothing, mga=nothing)
    if !all(in(names(table)), SOLUTION_COLUMNS)
        any(!isnothing, (case_id, iteration, mga)) &&
            throw(ArgumentError("case_id, iteration and mga apply only to a combined MGA table"))
        return table
    end
    keep = trues(nrow(table))
    case_id === nothing || (keep .&= pystr.(table[!, "case id"]) .== string(case_id))
    iteration === nothing || (keep .&= [!ismissing(x) && Int(x) == Int(iteration) for x in table.Iter])
    mga === nothing || (keep .&= pystr.(table.MGA) .== string(mga))
    chosen = table[keep, :]
    n = nrow(unique(chosen[:, SOLUTION_COLUMNS]))
    if n != 1
        listed = [join(pystr.(collect(r)), " / ") for r in eachrow(unique(table[:, SOLUTION_COLUMNS]))]
        throw(ArgumentError("the selection matches $n solutions; choose one of (case id / Iter / MGA): " *
                            "$(listed[1:min(12, end)])$(length(listed) > 12 ? " ..." : "")"))
    end
    return chosen
end

"""
    read_capacity(path; case_id=nothing, iteration=nothing, mga=nothing) -> DataFrame

Read New York's capacity from one GenX solution, with each resource assigned to a class.

# Arguments
- `path`: a GenX case directory, or a combined table of many solutions (`.csv`, or `.xlsx` with XLSX.jl).
- `case_id`, `iteration`, `mga`: in a combined table, the solution to take: its `case id`, or its `Iter` and `MGA`
  (`"Min"`, `"Max"`, or `"Results"` for the least-cost solution). Leave them out for a case directory.

# Returns
One row per resource in New York:
- `resource`: GenX's name for it.
- `genx_zone`: `A`, `B`, `C&E`, `D`, `F`, `G-I`, `J` or `K`.
- `technology`: the name without the zone.
- `cls`: the class, such as `natural_gas` or `battery`. A technology without a class is an error.
- the capacity columns that the table has: `EndCap` in MW, `EndEnergyCap` in MWh, and so on.

# Example
```julia
capacity = GenXTools.read_capacity("<GenX case>")
```
"""
function read_capacity(path::AbstractString; case_id=nothing, iteration=nothing, mga=nothing)
    t = select_solution(read_genx_table(path); case_id, iteration, mga)
    t = t[startswith.(pystr.(t.Resource), "NY_Z_"), :]
    parts = split.(string.(t.Resource), "_"; limit=4)
    genx_zone = [String(p[3]) for p in parts]
    technology = [String(p[4]) for p in parts]
    named = [ismissing(z) ? missing : get(GENX_ZONES, z, missing) for z in to_int_or_missing.(t.Zone)]
    bad = [ismissing(named[i]) || named[i] != genx_zone[i] for i in eachindex(named)]
    any(bad) && throw(ArgumentError("resource names disagree with the Zone column: " *
                                    "$(string.(t.Resource[bad])[1:min(5, end)])"))
    out = DataFrame(resource=string.(t.Resource), genx_zone=genx_zone, technology=technology,
                    cls=classify.(technology))
    for c in CAPACITY_COLUMNS
        c in names(t) && (out[!, c] = float_column(t[!, c]))
    end
    return out
end

"""
    capacity_by_zone(capacity, cls; column="EndCap") -> Dict{String, Float64}

Add up the capacity of one class of resource in each of GenX's New York zones.

# Arguments
- `capacity`: a table from [`GenXTools.read_capacity`](@ref).
- `cls`: the class, such as `"natural_gas"`.
- `column`: the column to add up.

# Returns
A `Dict` from zone to the sum, in the column's unit. Zones without the class have 0.

# Example
```julia
gas = GenXTools.capacity_by_zone(GenXTools.read_capacity("<GenX case>"), "natural_gas")
```
"""
function capacity_by_zone(capacity::AbstractDataFrame, cls::AbstractString; column::AbstractString="EndCap")
    rows = capacity.cls .== cls
    total = group_sum_dict(capacity.genx_zone[rows], capacity[rows, column])
    return Dict(z => Float64(get(total, z, 0.0)) for z in GENX_ZONE_NAMES)
end

"""
    thermal_costs(case_dir, resources)

The heat rate (MMBtu/MWh) and marginal cost (\\\$/MWh) of each resource in `resources`, named as in
resources/Thermal.csv of the GenX case in `case_dir`: a Dict from each resource to (heat rate, cost). The heat rate is
the resource's `Heat_Rate_MMBTU_per_MWh`, and the cost is that heat rate times the mean price of its Fuel over the hours
of `system/Fuels_data.csv`, plus its `Var_OM_Cost_per_MWh`. The row with `Time_Index` 0 holds each fuel's CO2 intensity
rather than a price, and is skipped. It is an error if a resource is not in Thermal.csv or lacks a heat rate or variable
O&M, or if its fuel has no price.
"""
function thermal_costs(case_dir::AbstractString, resources)
    path = joinpath(case_dir, "resources", "Thermal.csv")
    thermal = read_table(path)
    fuels_path = joinpath(case_dir, "system", "Fuels_data.csv")
    fuels = read_table(fuels_path)
    hours = to_int_or_missing.(fuels.Time_Index) .!= 0
    row = Dict(string(r) => i for (i, r) in enumerate(thermal.Resource))
    out = Dict{String, Tuple{Float64, Float64}}()
    for r in resources
        i = get(row, r, nothing)
        i === nothing && throw(ArgumentError("$path has no resource $r"))
        fuel = string(thermal.Fuel[i])
        fuel in names(fuels) || throw(ArgumentError("$fuels_path has no price for $r's fuel, $fuel"))
        price = float_column(fuels[hours, fuel])
        rate, vom = thermal.Heat_Rate_MMBTU_per_MWh[i], thermal.Var_OM_Cost_per_MWh[i]
        (any(ismissing, price) || ismissing(rate) || ismissing(vom)) &&
            throw(ArgumentError("$r lacks a heat rate or variable O&M in $path, or a price of $fuel in $fuels_path"))
        out[r] = (Float64(rate), Float64(rate) * np_mean(price) + Float64(vom))
    end
    return out
end
