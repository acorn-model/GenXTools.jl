# Candidate project areas (CPAs) of new utility solar and onshore wind, from GenX's downscaling output.
#
# GenX builds new solar and wind in clusters (e.g. NY_Z_A_utilitypv_class1_moderate_2). Its downscaling table lists the
# CPAs that make up each cluster's build, one row each, with the CPA's coordinates, its state and its capacity (cpa_mw);
# the cluster's total (EndCap) is repeated on every row. The table comes in two layouts. Both stack several solutions
# under an `iter` column whose meaning is not documented, so the iter is chosen by matching every cluster's EndCap to
# the GenX solution being downscaled.
#
# CPAs outside New York are dropped, and the remaining CPAs of each cluster are scaled so that
# they sum to its EndCap; a cluster with none left in New York is reported and left to the caller.

const MATCH_MW = 0.01

"""The iter whose clusters' EndCap all match `capacity` (`read_capacity` of one solution)."""
function select_iter(table::AbstractDataFrame, capacity::AbstractDataFrame)
    cap = Dict(zip(capacity.resource, capacity.EndCap))
    first_rows = unique(table, ["iter", "Resource"])
    matches = []
    for g in groupby(first_rows, "iter"; sort=true)
        g = g[[haskey(cap, r) for r in g.Resource], :]
        nrow(g) == 0 && continue
        diffs = [abs(e - cap[r]) for (r, e) in zip(g.Resource, g.EndCap) if !ismissing(e) && !isnan(e - cap[r])]
        !isempty(diffs) && maximum(diffs) < MATCH_MW && push!(matches, g.iter[1])
    end
    isempty(matches) && throw(ArgumentError("no iter of the CPA table matches the GenX solution's cluster capacities"))
    length(matches) > 1 && println("  CPA iters $(matches) all match the GenX solution; using iter $(matches[1])")
    return matches[1]
end

"""
    read_cpas(path, capacity)

CPAs in New York for one GenX solution, with mw = the CPA's share of its cluster's EndCap. Returns (cpas, iter,
dropped): cpas has resource, `genx_zone`, cls, `CPA_ID`, latitude, longitude, mw; dropped lists the clusters (resource
and EndCap) that have capacity but no CPA in New York.
"""
function read_cpas(path::AbstractString, capacity::AbstractDataFrame)
    t = read_any_table(path)
    t = t[startswith.(pystr.(t.Resource), "NY_Z_"), :]
    it = select_iter(t, capacity)
    t = t[t.iter .== it, :]
    clusters = unique(t, "Resource")
    ny = t[pystr.(t.state) .== "New York", :]
    total = group_transform_sum(ny.Resource, ny.cpa_mw)
    keep = total .> 0
    ny, total = ny[keep, :], total[keep]
    parts = split.(ny.Resource, "_"; limit=4)
    cpas = DataFrame(resource=String.(ny.Resource), genx_zone=[String(p[3]) for p in parts],
                     cls=[classify(p[4]) for p in parts], CPA_ID=ny.CPA_ID, latitude=Float64.(ny.latitude),
                     longitude=Float64.(ny.longitude), mw=ny.EndCap .* ny.cpa_mw ./ total)
    placed = Set(ny.Resource)
    dropped = clusters[[!(r in placed) && e > 0 for (r, e) in zip(clusters.Resource, clusters.EndCap)],
                       ["Resource", "EndCap"]]
    return cpas, it, dropped
end
