# GenXTools against the Python package on the synthetic fixture: every output of every case in parity/cases.txt must
# be the same bytes as the Python package wrote (parity/python/manifest.txt, made by parity/record_python.sh), apart
# from the departures that docs/parity.md lists, whose entries hold this version's.

include(joinpath(@__DIR__, "parity", "fixture.jl"))
include(joinpath(@__DIR__, "parity", "parity.jl"))

@testset "parity with the Python package" begin
    root = scratch()
    inputs, outputs = joinpath(root, "inputs"), joinpath(root, "outputs")
    Fixture.write_fixture(inputs, DATA)
    for (case, command, args) in Parity.read_cases(joinpath(@__DIR__, "parity", "cases.txt"), inputs, outputs)
        mkpath(joinpath(outputs, case))
        # the Python package dated GenX's days on a 365-day year, as a first day in 2001 does
        command == "ties" && (args = [args; "--genx-first-day"; "2001-01-01"])
        # the Python package's fleet, before the heat rates of ten units were corrected (src/data/README.md)
        command in ("build", "gas") && (args = [args; "--fleet"; PYTHON_FLEET])
        redirect_stdout(() -> G.run_command([command; args]), devnull)
    end
    want = readlines(joinpath(@__DIR__, "parity", "python", "manifest.txt"))
    have = Parity.manifest(outputs, inputs)
    @test Set(first.(split.(have))) == Set(first.(split.(want)))
    for line in setdiff(have, want)
        path = first(split(line))
        expected = joinpath(@__DIR__, "parity", "python", path)
        detail = ""
        if isfile(expected)
            a, b = readlines(expected), readlines(joinpath(outputs, path))
            i = findfirst(k -> k > length(a) || k > length(b) || a[k] != b[k], 1:max(length(a), length(b)))
            detail = i === nothing ? "" : "\n  line $i, Python: $(get(a, i, "")) \n  line $i, Julia:  $(get(b, i, ""))"
        end
        @warn "$path differs from the Python package's output$detail"
    end
    @test have == want
end
