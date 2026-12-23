using GenXTools
using CSV
using DataFrames
using Dates
using JSON
using SHA
using Test
using XLSX

const G = GenXTools
const DATA = joinpath(@__DIR__, "data")
# the fleet as nygrid2sienna and the Python package have it, before ten units were corrected
const PYTHON_FLEET = joinpath(@__DIR__, "parity", "existing_thermal_fleet_python.csv")

"""Whether `f()` throws an exception of type `T` whose message contains `text`."""
function throws(f, T::Type, text::AbstractString)
    try
        f()
    catch e
        e isa T || rethrow()
        return occursin(text, sprint(showerror, e))
    end
    return false
end

"""A temporary directory, removed when the tests end."""
scratch() = mktempdir()

@testset "GenXTools" begin
    include("test_numerics.jl")
    include("test_genx.jl")
    include("test_gas.jl")
    include("test_siting.jl")
    include("test_ratings.jl")
    include("test_series.jl")
    include("test_ties.jl")
    include("test_transmission.jl")
    include("test_efs.jl")
    include("test_neighbors.jl")
    include("test_cli.jl")
    include("test_parity.jl")
end
