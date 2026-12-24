# Reads tables of GenX capacity and of candidate project areas (CPAs) saved as .xlsx workbooks. Loaded with
# `using XLSX`, or by `read_any_table` when it first reads a workbook.
module GenXToolsXLSXExt

using DataFrames
using GenXTools
using XLSX

"""The first sheet of an Excel workbook as a DataFrame, with a header row and each column's element type narrowed."""
function GenXTools.read_xlsx_table(path::AbstractString)
    xf = XLSX.readxlsx(path)
    table = XLSX.gettable(xf[XLSX.sheetnames(xf)[1]]; infer_eltypes=true)
    return DataFrame(table)
end

end
