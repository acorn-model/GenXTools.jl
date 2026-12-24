# Builds the documentation site with Documenter. From the repository root:
#
#     julia --project=. -e 'using Pkg; Pkg.instantiate()'
#     julia --project=docs -e 'using Pkg; Pkg.instantiate()'
#     julia --project=docs docs/make.jl
#
# and open docs/build/index.html. The pages stay where they are (README.md, docs/*.md, docs/design/*.md and
# src/data/README.md), so that they read the same on GitHub. This script copies them into docs/src, which git ignores,
# and writes the site to docs/build. On GitHub Actions (.github/workflows/docs.yml) it also publishes the site to the
# gh-pages branch.

# GenXTools and its dependencies load from the repository's environment; Documenter loads from this folder's.
pushfirst!(LOAD_PATH, normpath(joinpath(@__DIR__, "..")))

using Documenter
import GenXTools

const ROOT = normpath(joinpath(@__DIR__, ".."))
const SRC = joinpath(@__DIR__, "src")

# Each page of the site and the file in the repository it comes from
const COPIED = ["index.md" => "README.md",
                [f => joinpath("docs", f) for f in ("running.md", "commands.md", "inputs.md", "placement.md",
                                                    "neighbors.md", "outputs.md")]...,
                "data.md" => joinpath("src", "data", "README.md"),
                ["design/$(f).md" => joinpath("docs", "design", "$(f).md")
                 for f in ("siting", "heat-rates", "transmission", "neighbors", "parity")]...]

"""
    escape_dollars(text)

`text` with each `\$` outside code escaped, since Documenter reads a bare `\$` in Markdown as Julia interpolation (as
in \$/MWh) and a pair of them as math. Code spans may run over a line break; a blank line or a code fence ends one.
"""
function escape_dollars(text)
    fenced = in_span = false
    lines = map(split(text, '\n')) do line
        if startswith(lstrip(line), "```")
            fenced = !fenced
            in_span = false
            return line
        end
        fenced && return line
        isempty(strip(line)) && (in_span = false)
        out = IOBuffer()
        for c in line
            c == '`' && (in_span = !in_span)
            c == '$' && !in_span && print(out, '\\')
            print(out, c)
        end
        return String(take!(out))
    end
    return join(lines, '\n')
end

"""
    site_link(link, page, source)

The address on the site of `link`, a link in the repository's file `source`, which becomes the site's `page`. A link to
a file that is a page of the site goes to that page, and one to any other file to the file on GitHub. Web addresses and
links within the page stay as they are.
"""
function site_link(link, page, source)
    (startswith(link, "#") || occursin(r"^[a-z]+:", link)) && return link
    path, anchor = match(r"^([^#]*)(#.*)?$", link)
    file = replace(normpath(joinpath(dirname(source), path)), '\\' => '/')
    at = findfirst(p -> replace(last(p), '\\' => '/') == file, COPIED)
    at === nothing && return "https://github.com/acorn-model/GenXTools.jl/blob/main/$(file)$(something(anchor, ""))"
    target = first(COPIED[at])
    return replace(relpath(target, isempty(dirname(page)) ? "." : dirname(page)), '\\' => '/') * something(anchor, "")
end

"""
    copy_page(page, source)

Write `source` (a path relative to the repository root) to docs/src/`page`, with its dollar signs escaped
(`escape_dollars`), its relative links pointed at the site's pages (`site_link`), and the site's "Edit on GitHub" link
pointed at `source`.
"""
function copy_page(page, source)
    text = escape_dollars(read(joinpath(ROOT, source), String))
    text = replace(text, r"(?<=\]\()[^()\s]+(?=\))" => link -> site_link(link, page, source))
    target = joinpath(SRC, page)
    mkpath(dirname(target))
    edit = replace(relpath(joinpath(ROOT, source), dirname(target)), '\\' => '/')
    write(target, "```@meta\nEditURL = \"$(edit)\"\n```\n\n", text)
    return
end

# The functions of the API page, by task: each name, as it is called, with what it is for. Every other docstring of
# the package goes to the developers' page.
const API_GROUPS = [
    "Write a run" => [
        "GenXTools.build_run" => "write a run folder with its generators, storage and limits",
        "GenXTools.build_gas" => "write only the table of gas units",
        "GenXTools.borrow_series" => "copy stand-in wind and solar series for a new run",
    ],
    "Ties and interface limits" => [
        "GenXTools.build_ties" => "write hourly limits on New York's ties from GenX's flows",
        "GenXTools.add_transmission" => "write the limits on interfaces and ties with GenX's new lines",
        "GenXTools.acorn_interface_limits" => "give the value for ACORN's option `interface_limits`",
    ],
    "Modeled neighbors" => [
        "build_neighbors" => "write the generators and load shares of New England, PJM and Ontario",
        "GenXTools.efs_growth" => "compute the regions' load growth from the Electrification Futures Study",
        "GenXTools.GenXGrowth" => "make the regions' load grow to GenX's demand",
        "GenXTools.FirmCapacity" => "set a minimum capacity for a region",
        "GenXTools.neighbor_portfolio" => "read the regions' capacity from a GenX solution",
    ],
    "Read a GenX solution" => [
        "GenXTools.read_capacity" => "read New York's capacity, with each resource's class",
        "GenXTools.capacity_by_zone" => "add up the capacity of one class in each zone",
        "GenXTools.read_expansion" => "read the new capacity of each transmission line",
    ],
    "Other" => [
        "GenXTools.write_goldbook" => "write the in-service dates from the text of NYISO's Gold Book",
        "GenXTools.run_command" => "run a command from Julia with the arguments of the command line",
    ],
]

anchor(name) = replace(name, "GenXTools." => "")

const API = """
```@meta
CurrentModule = GenXTools
```

# API reference

The commands of GenXTools call these functions, which you can also use from Julia. Only `build_neighbors` is exported.
Call the others with the module's name, as in `GenXTools.build_run`.

In the examples, `<GenX case>`, `<ACORN.jl>` and the other names in angle brackets stand for paths of your own. The
[guide](running.md) shows the order of the steps, and [Outputs](outputs.md) describes every file.

## Functions by task

| Task | Function | What it is for |
|:---|:---|:---|
$(join(["| $(i == 1 ? task : "") | [`$(name)`](@ref $(anchor(name))) | $(what) |"
        for (task, rows) in API_GROUPS for (i, (name, what)) in enumerate(rows)], "\n"))

$(join(["## $(task)\n\n```@docs\n$(join([anchor(name) for (name, _) in rows], "\n"))\n```"
        for (task, rows) in API_GROUPS], "\n\n"))

## The module

```@docs
GenXTools
```
"""

const INTERNALS = """
```@meta
CurrentModule = GenXTools
```

# Internal functions

This page is for developers of GenXTools.jl. It lists the docstrings of the package's other functions, types and
constants, in the order of the source files. They can change between versions without notice. The functions a user
calls are in the [API reference](api.md).

```@autodocs
Modules = [GenXTools]
Filter = x -> !any(y -> y === x, Main.GENXTOOLS_API)
```

## numpy's random numbers

The module `NPRandom` draws the same random numbers as numpy's `default_rng`.

```@autodocs
Modules = [GenXTools.NPRandom]
```
"""

# The objects of the API page, which the developers' page leaves out
const GENXTOOLS_API = Any[GenXTools; [getfield(GenXTools, Symbol(anchor(name)))
                                      for (_, rows) in API_GROUPS for (name, _) in rows]]

rm(SRC; recursive=true, force=true)
mkpath(SRC)
foreach(p -> copy_page(p...), COPIED)
write(joinpath(SRC, "api.md"), API)
write(joinpath(SRC, "internals.md"), INTERNALS)

makedocs(;
    sitename="GenXTools.jl",
    modules=[GenXTools],
    format=Documenter.HTML(;
        prettyurls=get(ENV, "CI", nothing) == "true",
        edit_link="main",
        size_threshold=1_000_000,
        size_threshold_warn=500_000,
    ),
    pages=["Home" => "index.md",
           "User guide" => ["From GenX to ACORN" => "running.md",
                            "Commands" => "commands.md",
                            "Inputs" => "inputs.md",
                            "How units are placed" => "placement.md",
                            "Modeled neighbors" => "neighbors.md",
                            "Outputs" => "outputs.md",
                            "Reference tables" => "data.md"],
           "Design notes" => ["Placement of units" => "design/siting.md",
                              "Corrected heat rates" => "design/heat-rates.md",
                              "Ties and interface limits" => "design/transmission.md",
                              "Modeled neighbors" => "design/neighbors.md",
                              "Checks against the Python version" => "design/parity.md"],
           "API reference" => "api.md",
           "For developers" => ["Internal functions" => "internals.md"]],
)

# makedocs takes the repository for its links from git; deploydocs needs it named
deploydocs(; repo="github.com/acorn-model/GenXTools.jl.git", devbranch="main")
