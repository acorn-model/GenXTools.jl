"""
    GenXTools

Turn a GenX capacity-expansion solution for New York into the input tables of an ACORN run.

- [`build_run`](@ref) writes a run folder: the generators and storage units, and the limits on interfaces and ties.
- [`borrow_series`](@ref) copies stand-in wind and solar series for the new units.
- [`build_ties`](@ref) writes hourly limits on New York's ties from GenX's flows.
- [`build_neighbors`](@ref) writes the generators and load shares of New England, PJM and Ontario, for ACORN's option
  `neighbors: "modeled"`.

The same functions run from the shell as `julia --project=. -m GenXTools <command>` ([`GenXTools.run_command`](@ref)).
"""
module GenXTools

using ArgParse
using CSV
using DataFrames
using Dates
using JSON
using Printf

export build_neighbors

"""The package's reference tables (see the README in this directory)."""
const DATA = joinpath(@__DIR__, "data")

include("nprandom.jl")
include("tables.jl")
include("zones.jl")
include("genx.jl")
include("cpa.jl")
include("buses.jl")
include("acorn.jl")
include("goldbook.jl")
include("ratings.jl")
include("gas.jl")
include("floors.jl")
include("siting.jl")
include("transmission.jl")
include("build.jl")
include("series.jl")
include("ties.jl")
include("efs.jl")
include("neighbors.jl")
include("cli.jl")

end
