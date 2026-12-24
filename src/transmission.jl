# A GenX solution's transmission builds, added to the interface and interconnect limits of an ACORN run. The method
# is in the docstring of `add_transmission`.

default_line_map() = joinpath(DATA, "genx_line_map.csv")
default_interface_map() = joinpath(DATA, "genx_interface_map.csv")

"""The interface tables in the package's data, by name: NYISO's limits from its 2026 Reliability Needs Assessment
(for 2030 to 2034) and from its 2020 one (for 2024 to 2030). `data/README.md` gives their sources."""
const INTERFACE_TABLES = Dict("rna2026" => "interface_limits_rna2026.csv", "rna2020" => "interface_limits_rna2020.csv")

"""The interface table `add_transmission` starts from by default."""
default_interface_limits() = "rna2026"

"""The file of the interface table `table`: a name of `INTERFACE_TABLES`, or a CSV file."""
function interface_table(table::AbstractString)
    haskey(INTERFACE_TABLES, table) && return joinpath(DATA, INTERFACE_TABLES[table])
    isfile(table) && return table
    names = join(repr.(sort(collect(keys(INTERFACE_TABLES)))), ", ")
    throw(ArgumentError("interface_limits must be one of $(names), \"genx\" or a CSV file, not $(repr(table))"))
end

"""
    acorn_interface_limits(interface_limits="rna2026", add_genx_builds=false) -> String

The value to give ACORN's option `interface_limits` for a run that [`GenXTools.add_transmission`](@ref) wrote.

# Arguments
- `interface_limits`, `add_genx_builds`: the values given to `add_transmission` or `build_run`.

# Returns
The table's name for `"rna2026"` or `"rna2020"` without `add_genx_builds`, and otherwise `"interfaceflow_limits.csv"`,
which has ACORN read the run's own file.

# Example
```julia
GenXTools.acorn_interface_limits("rna2026", true)    # "interfaceflow_limits.csv"
```
"""
function acorn_interface_limits(interface_limits::AbstractString=default_interface_limits(),
                                add_genx_builds::Bool=false)
    return haskey(INTERFACE_TABLES, interface_limits) && !add_genx_builds ? interface_limits :
           "interfaceflow_limits.csv"
end

"""Limits whose absolute value is this or more (MW) are unlimited in ACORN's interface table, where they appear as
-9999."""
const UNLIMITED_MW = 9999.0

"""
    read_expansion(path; case_id=nothing, iteration=nothing, mga=nothing) -> Dict{Int, Float64}

Read the new transmission capacity of one GenX solution.

# Arguments
- `path`: a GenX case directory, its `results/network_expansion.csv`, or a study's combined table of new lines.
- `case_id`, `iteration`, `mga`: in a combined table, the solution to take: its `case id`, or its `Iter` and `MGA`
  (`"Min"`, `"Max"`, or `"Results"` for the least-cost solution). Leave them out for a case directory.

# Returns
A `Dict` from GenX's line number to its new capacity in MW.

# Example
```julia
new = GenXTools.read_expansion("<GenX case>")
```
"""
function read_expansion(path::AbstractString; case_id=nothing, iteration=nothing, mga=nothing)
    file = isdir(path) ? joinpath(path, "results", "network_expansion.csv") : path
    t = select_solution(read_any_table(file); case_id, iteration, mga)
    length(unique(t.Line)) == nrow(t) || throw(ArgumentError("$file: a line appears twice in one solution"))
    return Dict(Int(l) => Float64(x) for (l, x) in zip(t.Line, t.New_Trans_Capacity))
end

"""GenX's lines in Network.csv (or a case directory's system/Network.csv): columns line, path and `existing_mw`."""
function genx_lines(network::AbstractString)
    file = isdir(network) ? joinpath(network, "system", "Network.csv") : network
    net = read_table(file)
    net = net[.!ismissing.(net.transmission_path_name), :]
    return DataFrame(line=Int.(net.Network_Lines), path=String.(pystr.(net.transmission_path_name)),
                     existing_mw=Float64.(net.Line_Max_Flow_MW))
end

"""
    add_transmission(expansion, run, out; network=nothing, case_id=nothing, iteration=nothing, mga=nothing,
                     interface_limits="rna2026", add_genx_builds=false, line_map_path=<package table>,
                     interface_map_path=<package table>) -> DataFrame

Write a run's limits on interfaces and ties, with the lines that GenX builds.

The limits start from `interface_limits` and the reference run's `external_interconnects.csv`. New lines to other
regions widen the limits of their tie. New lines inside New York change the interfaces only with `add_genx_builds` or
`interface_limits="genx"`. [`build_run`](@ref) calls this function when it is given `transmission`.

# Arguments
- `expansion`: GenX's new lines: a case directory, its `results/network_expansion.csv`, or a study's combined table.
- `run`: the reference run's folder. Its interfaces must have the `zones` labels of ACORN's `test_run`.
- `out`: the run folder to write. It must not be the reference run.
- `network`: GenX's `Network.csv`, or the case directory that holds it. Needed if `expansion` is a file.
- `case_id`, `iteration`, `mga`: in a combined table, the solution to take: its `case id`, or its `Iter` and `MGA`
  (`"Min"`, `"Max"`, or `"Results"` for the least-cost solution). Leave them out for a case directory.
- `interface_limits`: `"rna2026"` or `"rna2020"` for NYISO's limits, `"genx"` for GenX's, or the path of a CSV file with
  the reference run's interfaces.
- `add_genx_builds`: widen the limits by the new lines inside New York. Not allowed with `"genx"`, whose limits have
  them.
- `line_map_path`: a table of the ACORN limits that each GenX line changes.
- `interface_map_path`: for `"genx"`, a table of the interface that each GenX line sets.

# Returns
One row for each new line and each limit it concerns, as in `transmission_expansion.csv`: `line`, `genx_line`, `new_mw`,
`table`, `target`, `change_mw` (the change in the upper limit) and `note`.

It writes `interfaceflow_limits.csv`, `external_interconnects.csv`, `interfaceflow_mapping.csv` and
`transmission_expansion.csv` to `<out>/config/grid/`, and prints the value for ACORN's option `interface_limits`.

# The line map
Each row of the line map names a GenX line, the `table` it changes (`interface`, `interconnect` or `none`), the `target`
in that table, a `share`, and `how`:
- `add`: the line's new capacity times `share` widens the target's limits in both directions. A limit of 9,999 MW or
  more in absolute value means no limit, and stays.
- `total`: the limits are set to the line's existing plus new capacity, times `share`. This is for the line between
  PJM's two regions, and for the one from Hydro-Québec to New York City, which GenX may build from 0 MW.

A line inside New York has a row for each interface it crosses. A line with new capacity and no row is an error. New
capacity is rounded to 0.1 MW.

The limits always start from `interface_limits` and the reference run, so a second build doesn't add the lines twice.

# Example
```julia
report = GenXTools.add_transmission("<GenX case>", "<ACORN.jl>/runs/test_run", "<ACORN.jl>/runs/my_run")
```
"""
function add_transmission(expansion::AbstractString, run::AbstractString, out::AbstractString; network=nothing,
                          case_id=nothing, iteration=nothing, mga=nothing,
                          interface_limits::AbstractString=default_interface_limits(), add_genx_builds::Bool=false,
                          line_map_path=default_line_map(), interface_map_path=default_interface_map())
    genx = interface_limits == "genx"
    genx && add_genx_builds &&
        throw(ArgumentError("add_genx_builds widens a table or file of limits by GenX's builds; with " *
                            "interface_limits \"genx\" the builds are already in GenX's limits"))
    if network === nothing
        isdir(expansion) || throw(ArgumentError("network (GenX's Network.csv or its case directory) is needed when " *
                                                "the expansion table isn't a case directory"))
        network = expansion
    end
    isdir(out) && realpath(out) == realpath(run) &&
        throw(ArgumentError("out must differ from the reference run, whose limits the builds are added to"))
    new = read_expansion(expansion; case_id, iteration, mga)
    lines = genx_lines(network)
    unknown = setdiff(keys(new), lines.line)
    isempty(unknown) ||
        throw(ArgumentError("lines in the expansion table but not in Network.csv: $(sort(collect(unknown)))"))
    linemap = read_table(line_map_path; types=Dict("target" => String, "how" => String, "note" => String))

    ref = joinpath(run, "config", "grid")
    reflim = read_table(joinpath(ref, "interfaceflow_limits.csv"))
    limits_file = interface_table(genx ? default_interface_limits() : interface_limits)
    lim = read_table(limits_file)
    for (t, file) in ((reflim, joinpath(ref, "interfaceflow_limits.csv")), (lim, limits_file))
        "zones" in names(t) || throw(ArgumentError("$file has no zones column to find the interfaces by"))
    end
    labels(t) = [(Int(i), String(strip(pystr(z)))) for (i, z) in zip(t.index, t.zones)]
    labels(lim) == labels(reflim) ||
        throw(ArgumentError("$limits_file and $(joinpath(ref, "interfaceflow_limits.csv")) list different " *
                            "interfaces (index and zones)"))
    mapping = joinpath(ref, "interfaceflow_mapping.csv")
    isfile(mapping) || throw(ArgumentError("$ref has no interfaceflow_mapping.csv"))
    ext = read_table(joinpath(ref, "external_interconnects.csv"))
    lb, ub = Float64.(lim.rating_lb), Float64.(lim.rating_ub)
    lo, hi = Float64.(ext.if_min_mw), Float64.(ext.if_max_mw)
    interface = Dict(String(strip(pystr(z))) => i for (i, z) in enumerate(lim.zones))
    source = Dict("Source_$(n)_$(b)" => i for (i, (n, b)) in enumerate(zip(ext.name, ext.bus_id)))
    lookup(d, key, file) = haskey(d, key) ? d[key] : throw(ArgumentError("$line_map_path: $key is not in $file"))

    report = DataFrame(line=Int[], genx_line=String[], new_mw=Float64[], table=String[], target=String[],
                       change_mw=Float64[], note=String[])
    for r in eachrow(lines)
        mw = round(get(new, r.line, 0.0); digits=1)
        rows = linemap[linemap.genx_line .== r.path, :]
        nrow(rows) == 0 && mw > 0 &&
            throw(ArgumentError("GenX line $(r.path) gains $mw MW but isn't in $line_map_path"))
        for m in eachrow(rows)
            how = coalesce(m.how, "")
            (mw > 0 || how == "total") || continue
            genx && m.table == "interface" && continue     # set from the interface map below
            if !add_genx_builds && m.table == "interface" && how == "add"
                note = join(filter(!isempty, [coalesce(m.note, ""), "not added: add_genx_builds is false"]), "; ")
                push!(report, (r.line, r.path, mw, m.table, coalesce(m.target, ""), 0.0, note))
                continue
            end
            change = 0.0
            if m.table == "interface"
                i = lookup(interface, m.target, "interfaceflow_limits.csv's zones")
                if how == "add"
                    change = abs(ub[i]) < UNLIMITED_MW ? m.share * mw : 0.0
                    ub[i] += change
                    abs(lb[i]) < UNLIMITED_MW && (lb[i] -= m.share * mw)
                elseif how == "total"
                    cap = m.share * (r.existing_mw + mw)
                    change = cap - ub[i]
                    ub[i], lb[i] = cap, 0.0 - cap
                else
                    throw(ArgumentError("$line_map_path: unknown how $how for $(r.path)"))
                end
            elseif m.table == "interconnect"
                i = lookup(source, m.target, "external_interconnects.csv")
                if how == "add"
                    change = m.share * mw
                    hi[i] += change
                    lo[i] -= change
                elseif how == "total"
                    cap = m.share * (r.existing_mw + mw)
                    change = cap - hi[i]
                    hi[i], lo[i] = cap, 0.0 - cap       # not -0.0 when cap is 0
                else
                    throw(ArgumentError("$line_map_path: unknown how $how for $(r.path)"))
                end
            elseif m.table != "none"
                throw(ArgumentError("$line_map_path: unknown table $(m.table) for $(r.path)"))
            end
            push!(report, (r.line, r.path, mw, m.table, coalesce(m.target, ""), change, coalesce(m.note, "")))
        end
    end

    genx && genx_interfaces!(lb, ub, report, interface, lines, new, linemap, interface_map_path)

    lim.rating_lb, lim.rating_ub = lb, ub
    ext.if_min_mw, ext.if_max_mw = lo, hi
    grid = joinpath(out, "config", "grid")
    write_table(joinpath(grid, "interfaceflow_limits.csv"), lim)
    write_table(joinpath(grid, "external_interconnects.csv"), ext)
    cp(mapping, joinpath(grid, "interfaceflow_mapping.csv"); force=true)
    write_table(joinpath(grid, "transmission_expansion.csv"), report; float_format="%.1f")
    changed = report[report.change_mw .!= 0, :]
    println("transmission: " * (nrow(changed) == 0 ? "no limits changed" :
            join(["$(r.target) $(r.change_mw > 0 ? "+" : "")$(pyformat("%.1f", r.change_mw)) MW"
                  for r in eachrow(changed)], ", ")))
    println("transmission: ACORN's interface_limits for this run is " *
            repr(acorn_interface_limits(interface_limits, add_genx_builds)))
    return report
end

"""Set each interface of the interface map to ± GenX's existing plus new capacity of its lines
(`interface_limits="genx"`), and add a report row for each line: the interface's change in upper limit is on the row of
its first line."""
function genx_interfaces!(lb, ub, report, interface, lines, new, linemap, interface_map_path)
    imap = read_table(interface_map_path; types=Dict("genx_line" => String, "target" => String, "note" => String))
    allunique(imap.genx_line) || throw(ArgumentError("$interface_map_path: a GenX line appears twice"))
    missed = setdiff(linemap.genx_line[linemap.table .== "interface"], imap.genx_line)
    isempty(missed) || throw(ArgumentError("$interface_map_path has no row for the line map's interface line(s) " *
                                           join(missed, ", ")))
    byline = Dict(r.path => r for r in eachrow(lines))
    for target in unique(imap.target)
        haskey(interface, target) ||
            throw(ArgumentError("$interface_map_path: $target is not in interfaceflow_limits.csv's zones"))
        members = imap[imap.target .== target, :]
        for g in members.genx_line
            haskey(byline, g) ||
                throw(ArgumentError("$interface_map_path: GenX line $g, for $target, is not in Network.csv"))
        end
        built = [round(get(new, byline[g].line, 0.0); digits=1) for g in members.genx_line]
        cap = sum(byline[g].existing_mw for g in members.genx_line) + sum(built)
        i = interface[target]
        change = cap - ub[i]
        ub[i], lb[i] = cap, 0.0 - cap
        for (k, g) in enumerate(members.genx_line)
            push!(report, (byline[g].line, g, built[k], "interface", target, k == 1 ? change : 0.0,
                           coalesce(members.note[k], "")))
        end
    end
    return nothing
end
