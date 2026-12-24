# In-service dates of NY generators from the NYISO Gold Book, for retiring the gas fleet by age (gas.jl).
#
# Reads the text of the Gold Book PDF as `pdftotext -layout` writes it and takes every row of Table III-2 (III-2a,
# market generators, and III-2b, non-market generators) that has a zone, a PTID, a county and state code and an
# in-service date (YYYY-MM-DD). Writes one row per unit: zone, PTID, station-unit name, in-service date.
#
# The Gold Book lists units deactivated since the previous edition for one year only, so units retired earlier are
# missing; gas.jl treats a gas unit without a date as the oldest.

# <owner> <station unit> <zone> <PTID> <town> <county> <state> <YYYY-MM-DD>. Julia compiles regular expressions with
# PCRE2's UCP option, so \s and \d match Unicode spaces and digits, as in Python's re.
const GOLDBOOK_ROW = Regex(raw"^\s*(?<head>.+?)\s{2,}(?<zone>[A-K])\s+(?<ptid>\d{3,6})\s+(?<town>.+?)\s+" *
                           raw"(?<cnty>\d{3})\s+(?<st>\d{2})\s+(?<date>\d{4}-\d{2}-\d{2})\s")

"""Lines split where Python's `str.splitlines` splits them (including form feeds, which pdftotext puts between
pages). Julia compiles regular expressions with PCRE2's `ALT_BSUX` option, so code points are written \\uhhhh."""
pysplitlines(text::AbstractString) = split(chomp(text), r"\r\n|[\n\r\v\f\x1c\x1d\x1e\u0085\u2028\u2029]")

"""
    parse_goldbook(text)

The units of Table III-2 in the `pdftotext -layout` text of a Gold Book: columns zone, PTID, `goldbook_name` and
`in_service` (as written, YYYY-MM-DD).
"""
function parse_goldbook(text::AbstractString)
    rows = DataFrame(zone=String[], PTID=Int[], goldbook_name=String[], in_service=String[])
    for line in pysplitlines(text)
        m = match(GOLDBOOK_ROW, line)
        m === nothing && continue
        # owner and station-unit name are separated by a run of spaces; the name is the last field
        name = last(split(strip(m["head"]), r"\s{2,}"))
        push!(rows, (String(m["zone"]), parse(Int, m["ptid"]), String(name), String(m["date"])))
    end
    return rows
end

"""
    write_goldbook(text_path, out) -> DataFrame

Write the table of in-service dates from the text of NYISO's Gold Book.

# Arguments
- `text_path`: the text of the PDF, written by `pdftotext -layout`.
- `out`: the CSV file to write.

# Returns
One row per unit in the book's Table III-2: `zone`, `PTID`, `goldbook_name` and `in_service` (the date as text,
`YYYY-MM-DD`).

# Example
```julia
units = GenXTools.write_goldbook("goldbook.txt", "goldbook_in_service.csv")
```
"""
function write_goldbook(text_path::AbstractString, out::AbstractString)
    df = parse_goldbook(read(text_path, String))
    write_table(out, df)
    println("wrote $out: $(nrow(df)) units, $(length(unique(df.PTID))) PTIDs")
    return df
end
