# Summer and winter ratings of a run's thermal units, for ACORN's option `thermal_ratings`.

"""The existing generators' summed summer and winter capacity by region and unit type (data/README.md)."""
default_seasonal_ratings() = joinpath(DATA, "seasonal_ratings.csv")
"""For each region of a run, the region of seasonal_ratings.csv whose ratios its units take. EIA has no data for Ontario,
so its units take New York's."""
const RATING_REGION = Dict("NY" => "NY", "ISONE" => "ISONE", "PJM_East" => "PJM", "PJM_Rest" => "PJM", "IESO" => "NY")
"""Unit types that take another type's ratio. EIA-860 counts jet engines as combustion turbines, and combined cycles with
carbon capture take the ratio of combined cycles."""
const RATING_TYPE = Dict("Combined Cycle CCS" => "Combined Cycle", "Jet Engine" => "Combustion Turbine")

"""The temperatures (°C) at which the summer and winter ratings hold in New York's zones and the neighbor regions
(data/README.md): config/gen/rating_temperatures.csv of a run."""
default_rating_temperatures() = joinpath(DATA, "rating_temperatures.csv")

const SUMMER_RATIOS = Ref{Dict{Tuple{String,String},Float64}}()

"""
    summer_ratio(region, unit_type)

The ratio of summer to winter capacity, at most 1, of the existing generators of `unit_type` in `region` ("NY", "ISONE",
"IESO", "PJM_East" or "PJM_Rest").
"""
function summer_ratio(region::AbstractString, unit_type::AbstractString)
    if !isassigned(SUMMER_RATIOS)
        t = read_table(default_seasonal_ratings())
        SUMMER_RATIOS[] = Dict((r.region, r.unit_type) => min(r.summer_mw / r.winter_mw, 1.0) for r in eachrow(t))
    end
    haskey(RATING_REGION, region) || throw(ArgumentError("no seasonal ratings for the region $region"))
    key = (RATING_REGION[region], get(RATING_TYPE, unit_type, String(unit_type)))
    haskey(SUMMER_RATIOS[], key) || throw(ArgumentError("no seasonal ratings for $(key[1])'s units of type $(key[2])"))
    return SUMMER_RATIOS[][key]
end

"""The unit type of a GenX hydrogen technology: a combustion turbine or a combined cycle."""
hydrogen_unit_type(technology::AbstractString) =
    occursin(r"_ct(_|$)", technology) ? "Combustion Turbine" : "Combined Cycle"

"""
    add_ratings!(units, capacity, ratio)

Add the columns `summer_mw` and `winter_mw` (MW) to `units`. A unit's winter rating is its capacity (the column
`capacity`), since the study's GenX inputs appear to use EIA's winter capacities (docs/design/siting.md); its summer rating is
the winter rating times its `ratio`.
"""
function add_ratings!(units::AbstractDataFrame, capacity::AbstractString, ratio::AbstractVector)
    units.summer_mw = Float64.(units[!, capacity]) .* Float64.(ratio)
    units.winter_mw = Float64.(units[!, capacity])
    return units
end
