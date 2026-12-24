# Reading and writing CSV files, and the sums whose order decides the last bits of a result.
#
# The Python version wrote its tables with pandas, and the Julia version writes the same bytes: floats as Python's
# repr (shortest round trip, in exponent form below 1e-4 and from 1e16 up) or through a printf format, missing values
# as empty fields, booleans as True and False. Sums are taken in the order numpy and pandas take them, so that results
# printed in full agree to the last bit: numpy sums a contiguous array pairwise (`np_sum`), and pandas 3.1.2 sums a
# group with `np.add.reduceat` (the group's first value plus the pairwise sum of the rest) when the rows are already
# sorted by group and hold no NaN, and with Kahan summation otherwise (`group_sum`).

"""Strings that pandas' `read_csv` reads as missing by default."""
const PANDAS_NA = ["", "#N/A", "#N/A N/A", "#NA", "-1.#IND", "-1.#QNAN", "-NaN", "-nan", "1.#IND", "1.#QNAN", "<NA>",
                   "N/A", "NA", "NULL", "NaN", "None", "n/a", "nan", "null"]

"""
    read_table(path; kwargs...)

A CSV file as a DataFrame, with pandas' missing-value strings, plain `String` columns and no byte-order mark in the
column names. Keyword arguments go to `CSV.read` (such as `types`, whose columns the file need not have).
"""
function read_table(path::AbstractString; kwargs...)
    df = CSV.read(path, DataFrame; missingstring=PANDAS_NA, stringtype=String, pool=false, validate=false, kwargs...)
    rename!(df, [lstrip(n, '\ufeff') for n in names(df)]; makeunique=true)
    return df
end

"""Strings of a column, with missing values as pandas' `astype(str)` writes them ("nan")."""
pystr(x) = ismissing(x) ? "nan" : x isa AbstractFloat ? pyrepr(x) : string(x)

"""
    pyrepr(x)

A float as Python's `repr` writes it: the shortest digits that read back as `x`, in fixed notation from 1e-4 up to 1e16
(with at least one digit after the point) and in exponent notation outside it (`1e-05`, `1.5e+16`).
"""
function pyrepr(x::AbstractFloat)
    isnan(x) && return "nan"
    isinf(x) && return x > 0 ? "inf" : "-inf"
    sign = signbit(x) ? "-" : ""
    iszero(x) && return sign * "0.0"
    s = string(abs(Float64(x)))
    mantissa, e = occursin('e', s) ? (split(s, 'e')[1], parse(Int, split(s, 'e')[2])) : (s, 0)
    ip, fp = occursin('.', mantissa) ? split(mantissa, '.') : (mantissa, "")
    digits = ip * fp
    decpt = length(ip) + e                     # the value is 0.<digits> x 10^decpt
    while length(digits) > 1 && digits[1] == '0'
        digits = digits[2:end]
        decpt -= 1
    end
    digits = rstrip(digits, '0')
    isempty(digits) && (digits = "0")
    n = length(digits)
    if decpt <= -4 || decpt > 16
        exponent = decpt - 1
        m = n == 1 ? digits : digits[1:1] * "." * digits[2:end]
        return sign * m * "e" * (exponent < 0 ? "-" : "+") * lpad(string(abs(exponent)), 2, '0')
    elseif decpt <= 0
        return sign * "0." * "0"^(-decpt) * digits
    elseif decpt < n
        return sign * digits[1:decpt] * "." * digits[(decpt + 1):end]
    else
        return sign * digits * "0"^(decpt - n) * ".0"
    end
end

"""A float through a printf format such as "%.1f", as Python's `%` operator writes it (correctly rounded)."""
pyformat(fmt::AbstractString, x::Real) = Printf.format(Printf.Format(fmt), x)

function csv_field(x, float_format, date_format)
    ismissing(x) && return ""
    x isa AbstractFloat && isnan(x) && return ""
    x isa Bool && return x ? "True" : "False"
    x isa AbstractFloat && return float_format === nothing ? pyrepr(x) : pyformat(float_format, x)
    x isa DateTime && return Dates.format(x, something(date_format, "yyyy-mm-dd HH:MM:SS"))
    x isa Date && return date_format === nothing ? Dates.format(x, "yyyy-mm-dd") : Dates.format(x, date_format)
    return string(x)
end

"""A field as Python's csv module writes it with `QUOTE_MINIMAL`."""
csv_quote(s::AbstractString) = any(c -> c in (',', '"', '\n', '\r'), s) ? "\"" * replace(s, "\"" => "\"\"") * "\"" : s

"""
    write_table(path, df; float_format=nothing, date_format=nothing)

Write `df` as pandas' `to_csv(path, index=False)` writes a frame with the same columns: Float64 columns as Python's
repr, or through `float_format` (such as "%.1f"); Int columns as integers; Bool columns as True and False; Date and
DateTime columns as "yyyy-mm-dd" and "yyyy-mm-dd HH:MM:SS", or through `date_format` (a Dates format string);
missing values and NaN as empty fields. A frame's index, when pandas writes one, is a column here.
"""
function write_table(path::AbstractString, df::AbstractDataFrame; float_format=nothing, date_format=nothing)
    mkpath(dirname(abspath(path)))
    open(path, "w") do io
        println(io, join(csv_quote.(names(df)), ","))
        cols = eachcol(df)
        for i in 1:nrow(df)
            fields = [csv_quote(csv_field(c[i], float_format, date_format)) for c in cols]
            if length(fields) == 1 && isempty(fields[1])
                fields[1] = "\"\""
            end
            println(io, join(fields, ","))
        end
    end
    return path
end

# --------------------------------------------------------------------------------------------------- sums

function pairwise(a::AbstractVector{Float64}, lo::Int, n::Int)
    if n < 8
        r = 0.0
        for i in 0:(n - 1)
            r += a[lo + i]
        end
        return r
    elseif n <= 128
        r1, r2, r3, r4 = a[lo], a[lo + 1], a[lo + 2], a[lo + 3]
        r5, r6, r7, r8 = a[lo + 4], a[lo + 5], a[lo + 6], a[lo + 7]
        i = 8
        while i < n - n % 8
            r1 += a[lo + i]; r2 += a[lo + i + 1]; r3 += a[lo + i + 2]; r4 += a[lo + i + 3]
            r5 += a[lo + i + 4]; r6 += a[lo + i + 5]; r7 += a[lo + i + 6]; r8 += a[lo + i + 7]
            i += 8
        end
        res = ((r1 + r2) + (r3 + r4)) + ((r5 + r6) + (r7 + r8))
        while i < n
            res += a[lo + i]
            i += 1
        end
        return res
    else
        n2 = n ÷ 2
        n2 -= n2 % 8
        return pairwise(a, lo, n2) + pairwise(a, lo + n2, n - n2)
    end
end

"""
    np_sum(x)

The sum of `x` as numpy's `sum` (and pandas' `Series.sum`) takes it over a contiguous array: pairwise, in blocks of up
to 128 values that are summed with eight accumulators. Missing values and NaN count as 0, as pandas skips them.
"""
function np_sum(x::AbstractVector)
    a = Float64[ismissing(v) || (v isa AbstractFloat && isnan(v)) ? 0.0 : Float64(v) for v in x]
    return 0.0 + pairwise(a, 1, length(a))          # numpy starts the reduction from 0.0, so -0.0 sums to 0.0
end

"""The mean as numpy and pandas take it: `np_sum` over the number of values (pandas skips missing values)."""
function np_mean(x::AbstractVector)
    n = count(v -> !(ismissing(v) || (v isa AbstractFloat && isnan(v))), x)
    return np_sum(x) / n
end

"""`np.average(x, weights=w)`: the sum of x times w over the sum of w, each summed as `np_sum` does."""
np_average(x::AbstractVector, w::AbstractVector) = np_sum(Float64.(x) .* Float64.(w)) / np_sum(w)

function kahan_sum(a)
    s, c = 0.0, 0.0
    for v in a
        (ismissing(v) || isnan(v)) && continue
        y = v - c
        t = s + y
        c = t - s - y
        isnan(c) && (c = 0.0)
        s = t
    end
    return s
end

"""
    group_sum(keys, columns...)

Sums of each column within groups of `keys`, as pandas 3.1.2's `groupby(keys, sort=True).sum()` takes them. Returns the
sorted group keys and a vector of sums per column. When the rows are already sorted by key and no value is missing or
NaN, each group's sum is its first value plus the pairwise sum of the rest (`np.add.reduceat`); otherwise it is a
Kahan sum in row order. Missing keys are dropped, as pandas drops them.
"""
function group_sum(keys::AbstractVector, columns::AbstractVector...)
    rows = findall(!ismissing, keys)
    groups = sort(unique(keys[rows]))
    code = Dict(k => i for (i, k) in enumerate(groups))
    ids = [ismissing(k) ? 0 : code[k] for k in keys]
    nan(v) = ismissing(v) || (v isa AbstractFloat && isnan(v))
    sorted_rows = issorted(ids) && !any(c -> any(nan, c), columns)
    sums = map(columns) do col
        out = zeros(length(groups))
        if sorted_rows
            for (g, r) in zip(eachindex(groups), [findall(==(g), ids) for g in eachindex(groups)])
                v = Float64.(col[r])
                out[g] = length(v) == 1 ? v[1] : v[1] + pairwise(v, 2, length(v) - 1)
            end
        else
            for g in eachindex(groups)
                out[g] = kahan_sum(col[ids .== g])
            end
        end
        out
    end
    return groups, collect(sums)
end

"""The group sum of `column` broadcast back to each row, as pandas' `groupby(keys)[column].transform("sum")`."""
function group_transform_sum(keys::AbstractVector, column::AbstractVector)
    groups, (sums,) = group_sum(keys, column)
    total = Dict(zip(groups, sums))
    return [ismissing(k) ? NaN : total[k] for k in keys]
end

"""`group_sum` of one column as a Dict from key to sum."""
function group_sum_dict(keys::AbstractVector, column::AbstractVector)
    groups, (sums,) = group_sum(keys, column)
    return Dict(zip(groups, sums))
end

"""A copy of `df` with its Float64 columns rounded to one decimal, for printing."""
function rounded(df::AbstractDataFrame)
    out = copy(df)
    for c in names(out)
        eltype(out[!, c]) <: Union{Missing, AbstractFloat} && (out[!, c] = round.(out[!, c]; digits=1))
    end
    return out
end
