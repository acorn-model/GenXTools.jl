"""
    GenXTools

Tools that turn a GenX capacity-expansion solution for New York into the inputs of an ACORN production-cost run: the
generator and storage files of a run's config/gen/ (`build_run`, with `build_gas` for the gas fleet), GenX's
transmission builds added to a run's interface and interconnect limits (`add_transmission`), stand-in wind and solar
series (`borrow_series`), hourly limits on the interconnect Sources (`build_ties`), and the generators, bus load
shares and monthly load factors of ISO-NE, PJM and IESO for ACORN's `"neighbors": "nodes"` option (`build_neighbors`).
Apart from `build_neighbors` and `add_transmission`, it is the Julia version of the Python package genx_tools; on the
cases checked (`docs/design/parity.md`) it writes the same files, apart from the departures listed there.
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
