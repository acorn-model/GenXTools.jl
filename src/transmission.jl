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
    throw(ArgumentError("interface_limits must be one of $(join(repr.(sort(collect(keys(INTERFACE_TABLES)))), ", ")) " *
                        "or a CSV file, not $(repr(table))"))
end

"""`add_transmission`'s ways of setting the interface limits: "add" widens `interface_limits` by GenX's builds,
"table" keeps `interface_limits`, and "genx" sets each interface that GenX has lines for to GenX's existing plus new
capacity."""
const INTERFACE_MODES = ("add", "table", "genx")

"""Limits whose absolute value is this or more (MW) are unlimited in ACORN's interface table, where they appear as
-9999."""
const UNLIMITED_MW = 9999.0

"""
    read_expansion(path; case_id=nothing, iteration=nothing, mga=nothing)

New transmission capacity (MW) of one GenX solution, as a Dict from line number to MW. `path` is a GenX case directory
(its results/network_expansion.csv), that file, or an MGA study's combined table
(combined_network_expansion_multIter_<p>.csv), from which one solution is chosen as in `read_capacity`.
"""
function read_expansion(path::AbstractString; case_id=nothing, iteration=nothing, mga=nothing)
    file = isdir(path) ? joinpath(path, "results", "network_expansion.csv") : path
    t = select_solution(read_any_table(file); case_id, iteration, mga)
    length(unique(t.Line)) == nrow(t) || throw(ArgumentError("$file: a line appears twice in one solution"))
    return Dict(Int(l) => Float64(x) for (l, x) in zip(t.Line, t.New_Trans_Capacity))
end

"""GenX's lines in Network.csv (or a case directory's system/Network.csv): columns line, path and existing_mw."""
function genx_lines(network::AbstractString)
    file = isdir(network) ? joinpath(network, "system", "Network.csv") : network
    net = read_table(file)
    net = net[.!ismissing.(net.transmission_path_name), :]
    return DataFrame(line=Int.(net.Network_Lines), path=String.(pystr.(net.transmission_path_name)),
                     existing_mw=Float64.(net.Line_Max_Flow_MW))
end

"""
    add_transmission(expansion, run, out; network=nothing, case_id=nothing, iteration=nothing, mga=nothing,
                     interface_limits=default_interface_limits(), line_map_path=default_line_map(),
                     interfaces="add", interface_map_path=default_interface_map())

Write `out`'s config/grid/interfaceflow_limits.csv and external_interconnects.csv: the interface table
`interface_limits` and the reference run's external_interconnects.csv, with the new transmission of one GenX solution
added to their limits. It also copies the reference run's interfaceflow_mapping.csv, which defines the interfaces, so a
run rebuilt after the reference run's interfaces change gets the mapping that matches its limits.

`interface_limits` is the name of one of the package's tables (`INTERFACE_TABLES`) or the path of a CSV file. The
default, `"rna2026"`, has NYISO's limits for 2030 to 2034 from its 2026 Reliability Needs Assessment, the limits of
ACORN's `test_run`; `"rna2020"` has those for 2024 to 2030 from its 2020 assessment. NYISO's limits include the
transmission it expects in service in the years each table covers, such as Propel NY on Long Island in the 2026 table,
and GenX's builds on the same paths may duplicate it; with `interfaces="table"` the builds leave these limits as they
are. The table must list the same interfaces (`index` and `zones`) as the reference run's interfaceflow_limits.csv,
since the reference run's interfaceflow_mapping.csv defines them; pass the reference run's own table to start from its
limits. The package's tables have ACORN's interface 14, `PJM_East-PJM_Rest`, at GenX's existing 9,980 MW; the line map
sets it from GenX's line PJM_East_to_PJM_Rest in every build.

`expansion` is read by `read_expansion` (a case directory, its network_expansion.csv, or an MGA combined table with
the solution chosen by `case_id`, `iteration` and `mga`). `network` is GenX's Network.csv or the case directory that
holds it; it defaults to `expansion` when that is a case directory.

`line_map_path` (default `data/genx_line_map.csv`) says where each GenX line goes, one row per ACORN limit it changes.
Its `table` column is one of:
- `interface` with `how` = `add`: an interface of interfaceflow_limits.csv; `target` is the interface's `zones` label
  (as in ACORN's `test_run`). The line's new capacity times `share` widens both of the interface's limits; a limit
  whose absolute value is 9,999 MW or more stays as it is (unlimited). A line has a row for each interface it crosses:
  the line from C&E to G-I widens `E-G`, the Central East and Marcy group (`E-F+E-G`) and UPNY-SENY
  (`E-G+F-G+ISONE-G`).
- `interface` with `how` = `total`: the interface's limits are set to ± `share` times GenX's existing plus new
  capacity. This is for the line from PJM_East to PJM_Rest, whose limit in ACORN is the interface `PJM_East-PJM_Rest`
  on the branches between the two regions' external buses.
- `interconnect` with `how` = `add`: an interconnect row of external_interconnects.csv; `target` is its Source name
  (Source_<name>_<bus_id>, as in `sources`). The line's new capacity times `share` widens both of its limits. The new
  capacity of GenX's two lines to PJM_Rest is split over the two western PJM rows in the shares of `genx_tie_map.csv`.
- `interconnect` with `how` = `total`: the row's limits are set to ± `share` times GenX's existing plus new capacity.
  This is for CHPE, which GenX has at 0 MW existing and builds, and which ACORN's HQ_J interconnect already includes.
- `none`: a line ACORN doesn't model (Hydro-Québec to ISO-NE, IESO to Hydro-Québec).

`interfaces` says how the interface limits are set:
- `"add"` (default): the line map's `interface` rows widen `interface_limits` by the builds, as above.
- `"table"`: New York's interfaces keep `interface_limits`. The line map's `total` row for PJM_East to PJM_Rest and its
  `interconnect` rows apply as in `"add"`.
- `"genx"`: each interface of `interface_map_path` (default `data/genx_interface_map.csv`) is set to ± the sum of GenX's
  existing plus new capacity over the GenX lines mapped to it, which can be below `interface_limits`. GenX's lines from
  C&E to F and to G-I together set `E-F+E-G`. The interfaces that the interface map doesn't set keep `interface_limits`:
  `E-F` and `E-G` on their own, the interfaces inside one GenX zone (`C-E`, `G-H`, `H-I`), and the groups UPNY-SENY and
  ConEd-LIPA. Pass the reference run's own table as `interface_limits` to keep its limits there. The line map's
  `interface` rows are not used, and each of their lines must be in the interface map; the line map's `interconnect`
  rows widen the interconnects as in `"add"`.

New capacity is rounded to 0.1 MW, which sets the solver's values of 1e-5 MW and less to 0. A line that has new
capacity but no row in the map raises an error. The limits always start from `interface_limits` and the reference
run's external_interconnects.csv, so building a run again doesn't add the builds twice. For the same reason `out` must
differ from `run`: writing into the reference run would change the table the next build starts from.

Also writes `out`/config/grid/transmission_expansion.csv: each line with new capacity (or a `total` row), and with
`"genx"` every line of the interface map, the ACORN limit it changes and by how much (MW, the change in the upper
limit). With `"table"`, a build on one of New York's interfaces has a change of 0 MW.
"""
function add_transmission(expansion::AbstractString, run::AbstractString, out::AbstractString; network=nothing,
                          case_id=nothing, iteration=nothing, mga=nothing,
                          interface_limits::AbstractString=default_interface_limits(),
                          line_map_path=default_line_map(), interfaces::AbstractString="add",
                          interface_map_path=default_interface_map())
    interfaces in INTERFACE_MODES ||
        throw(ArgumentError("interfaces must be one of $(join(repr.(INTERFACE_MODES), ", ")), not $(repr(interfaces))"))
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
    limits_file = interface_table(interface_limits)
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
            interfaces == "genx" && m.table == "interface" && continue     # set from the interface map below
            if interfaces == "table" && m.table == "interface" && how == "add"
                note = join(filter(!isempty, [coalesce(m.note, ""), "not added: interfaces = table"]), "; ")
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

    interfaces == "genx" && genx_interfaces!(lb, ub, report, interface, lines, new, linemap, interface_map_path)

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
    return report
end

"""Set each interface of the interface map to ± GenX's existing plus new capacity of its lines (`interfaces="genx"`),
and add a report row for each line: the interface's change in upper limit is on the row of its first line."""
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
