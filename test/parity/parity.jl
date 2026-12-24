# The parity cases of cases.txt: reading them and listing their outputs (docs/design/parity.md).

module Parity

using SHA

"""The cases of cases.txt: a vector of (case, command, arguments) with {in}, {out} and {parity} (this directory)
replaced."""
function read_cases(path::AbstractString, inputs::AbstractString, outputs::AbstractString)
    cases = Tuple{String, String, Vector{String}}[]
    for line in readlines(path)
        (isempty(strip(line)) || startswith(line, "#")) && continue
        case, command, args... = split(line)
        args = [replace(a, "{in}" => inputs, "{out}" => joinpath(outputs, case), "{parity}" => @__DIR__) for a in args]
        push!(cases, (String(case), String(command), args))
    end
    return cases
end

"""
    manifest(outputs, inputs)

One line per file under `outputs`: case/path, then the size and SHA-256 of a file, or "link" and the target of a link
relative to `inputs` (links point into the fixture's series).
"""
function manifest(outputs::AbstractString, inputs::AbstractString)
    lines = String[]
    for (dir, dirs, files) in walkdir(outputs)
        for name in sort(vcat(files, filter(d -> islink(joinpath(dir, d)), dirs)))
            path = joinpath(dir, name)
            rel = relpath(path, outputs)
            if islink(path)
                push!(lines, "$rel link $(relpath(readlink(path), realpath(inputs)))")
            else
                push!(lines, "$rel $(filesize(path)) $(bytes2hex(open(sha256, path)))")
            end
        end
    end
    return sort(lines)
end

end
