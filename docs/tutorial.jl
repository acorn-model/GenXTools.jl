# # Tutorial: from a GenX solution to an ACORN run
#
# GenX says how much of each technology to build in each zone. ACORN needs units: a name, a bus, a size and a cost.
# This tutorial takes a small GenX case, turns it into an ACORN run and checks that ACORN accepts it.
#
# **The GenX case is synthetic.** It has the files and names of a real GenX case for New York, but its numbers are made
# up. The tests of this package use the same case. Nothing here is a result about New York's grid.
#
# You will:
#
# - look at a GenX solution;
# - build a run folder from it;
# - see which gas units are kept and where new wind and solar goes;
# - copy hourly series, so that the run can be tried;
# - limit New York's ties to GenX's flows;
# - check the run with ACORN.
#
#md # You can [download this page as a notebook](tutorial.ipynb) and run it yourself.
#
# ## Setup
#
# You need two repositories: GenXTools.jl, installed as the README describes, and
# [ACORN.jl](https://github.com/acorn-model/ACORN.jl). The new run starts from ACORN's example run, and ACORN checks it
# at the end. Install ACORN's packages once, in its folder:
#
# ```
# julia --project=. -e 'using Pkg; Pkg.instantiate()'
# ```
#
# The plots use CairoMakie. Add it to your default environment once:
#
# ```
# julia -e 'using Pkg; Pkg.add("CairoMakie")'
# ```
#
# Then start Julia in the root of GenXTools.jl with `julia --project=.` (a notebook started in the repository does the
# same) and load the packages.

import GenXTools, JSON
using CairoMakie, CSV, DataFrames, Dates
set_theme!(fontsize=13, size=(760, 380), Axis=(xgridvisible=false, ygridvisible=false))
CairoMakie.activate!(type="png", px_per_unit=2) #md
CairoMakie.activate!(type="png", px_per_unit=1) #nb

# The tutorial looks for ACORN.jl beside GenXTools.jl. If yours is elsewhere, set the environment variable `ACORN_DIR`
# to its folder.

repo = pkgdir(GenXTools)
acorn = get(ENV, "ACORN_DIR", joinpath(dirname(repo), "ACORN.jl"))
reference = joinpath(acorn, "runs", "test_run")
isdir(reference)

# ## The GenX case
#
# This writes the synthetic case to a temporary folder. With a case of your own, set `genx` to its folder and skip this
# step.

include(joinpath(repo, "test", "parity", "fixture.jl"))
work = mktempdir()
Fixture.write_fixture(work, joinpath(repo, "test", "data"))
genx = joinpath(work, "genx")
[folder => join(readdir(joinpath(genx, folder)), ", ") for folder in readdir(genx)]

# The case has no new transmission lines, so this adds three (GenX's `network_expansion.csv` lists every line with its
# new capacity in MW).

lines = CSV.read(joinpath(genx, "system", "Network.csv"), DataFrame)
new_mw = Dict("HQ_to_NY_Z_D" => 300.0, "IESO_to_NY_Z_A" => 200.0, "NY_Z_C&E_to_NY_Z_G-I" => 500.0)
CSV.write(joinpath(genx, "results", "network_expansion.csv"),
          DataFrame(Line=lines.Network_Lines,
                    New_Trans_Capacity=[get(new_mw, name, 0.0) for name in lines.transmission_path_name]));

# `read_capacity` reads the solution. It keeps New York's resources and puts each in a class, such as `battery`.

capacity = GenXTools.read_capacity(genx)
first(capacity[:, [:resource, :genx_zone, :cls, :EndCap]], 6)

# GenX has eight zones in New York. Two of them cover several of ACORN's: `C&E` is zones C and E, and `G-I` is zones G,
# H and I. The plot adds up each zone's capacity by type.

types = ["Nuclear" => ["nuclear"], "Hydro" => ["hydro"], "Gas" => ["natural_gas"], "Hydrogen" => ["hydrogen"],
         "Wind" => ["onshore_wind_existing", "onshore_wind_new", "offshore_wind"],
         "Solar" => ["solar_existing", "solar_new", "distributed_generation", "rooftop_pv"],
         "Storage" => ["battery", "pumped_hydro"]]
genx_zones = ["A", "B", "C&E", "D", "F", "G-I", "J", "K"]
colors = Dict("Nuclear" => "#cc79a7", "Hydro" => "#56b4e9", "Gas" => "#999999", "Hydrogen" => "#d55e00",
              "Wind" => "#0072b2", "Solar" => "#e69f00", "Storage" => "#009e73")

fig = Figure(size=(760, 400))
ax = Axis(fig[1, 1]; xticks=(1:8, genx_zones), xlabel="GenX zone", ylabel="Capacity (GW)",
          title="Capacity in the synthetic GenX case")
bottom = zeros(8)
for (type, classes) in types
    gw = sum(getindex.(Ref(GenXTools.capacity_by_zone(capacity, c)), genx_zones) for c in classes) ./ 1000
    barplot!(ax, 1:8, gw; offset=copy(bottom), color=colors[type], label=type)
    bottom .+= gw
end
ylims!(ax, 0, nothing)
Legend(fig[1, 2], ax; framevisible=false)
fig

# ## Build the run folder
#
# `build_run` does most of the work. It reads the GenX case and the reference run, and writes a new run folder. Two more
# inputs are optional:
#
# - `cpa_path`: a table of sites for new wind and solar. The synthetic case has one, `cpa.csv`. Real tables of this kind
#   have no offshore wind, so the next cell leaves its offshore site out.
# - `transmission`: the case with GenX's new lines.

sites = CSV.read(joinpath(work, "cpa.csv"), DataFrame)
CSV.write(joinpath(work, "sites.csv"), sites[.!occursin.("offshorewind", sites.Resource), :])

run_dir = joinpath(work, "my_run")
check = GenXTools.build_run(genx, reference, run_dir; cpa_path=joinpath(work, "sites.csv"), transmission=genx);

# (The paths in this page's output are shortened: they start in the temporary folder.)
#
# The folder has the form that ACORN expects. The network and the load tables are copies of the reference run's, and the
# tables in `config/gen` are new.

filter(endswith("config.csv"), readdir(joinpath(run_dir, "config", "gen")))

# ### Compare the capacity with GenX's
#
# `build_run` returns the capacity written beside GenX's, for each zone (`pool`) and kind of resource. These rows differ
# by more than 1 MW.

check[abs.(check.difference_mw) .> 1, :]

# - Existing gas and nuclear units are kept or retired whole, so their sum misses GenX's capacity by part of a unit.
# - Biomass and flexible demand are not written. The column `note` gives the reason.
#
# Every other resource is within 1 MW of GenX's capacity.
#
# ### Gas units
#
# The gas units start from New York's existing ones. In each zone, units are retired from the oldest on, and a unit goes
# only if that brings the zone closer to GenX's capacity. If GenX has more gas than exists, units are copied.

gas = CSV.read(joinpath(run_dir, "config", "gen", "thermal_config_matching.csv"), DataFrame)
gas[:, [:pool, :existing_mw, :target_mw, :kept_mw, :units_existing, :units_retired, :units_duplicated]]

#-

fig = Figure(size=(760, 380))
ax = Axis(fig[1, 1]; xticks=(1:8, gas.pool), xlabel="GenX zone", ylabel="Gas capacity (GW)",
          title="Gas capacity before and after matching (synthetic GenX case)")
for (i, (column, label, color)) in enumerate([(:existing_mw, "Existing units", "#cccccc"),
                                              (:target_mw, "GenX", "#d55e00"),
                                              (:kept_mw, "Written to the run", "#0072b2")])
    barplot!(ax, (1:8) .+ 0.27 * (i - 2), gas[!, column] ./ 1000; width=0.25, color, label)
end
ylims!(ax, 0, nothing)
axislegend(ax; position=:lt, framevisible=false)
fig

# Zone F is the only one where GenX has more gas than exists, by 144 MW, so one unit is copied. In zones G to I, 723 MW
# is written for GenX's 900 MW. Before the last retirement there, the zones had 1,316 MW, which is further from 900 MW.

gas_units = CSV.read(joinpath(run_dir, "config", "gen", "thermal_config.csv"), DataFrame)
first(gas_units[:, [:Name, :zone, :bus_id, :Pmax, :HeatRateLM_1]], 5)

# ### Wind and solar
#
# Each site for new wind and solar connects to the nearest bus in its zone. Sites of the same GenX resource at the same
# bus become one unit. `sites.csv` in the run lists the units, and where each one's weather should come from.

units = CSV.read(joinpath(run_dir, "config", "gen", "sites.csv"), DataFrame)
combine(groupby(units, [:cls, :source]), nrow => :units, :Pmax => (x -> round(sum(x); digits=1)) => :mw)

# The column `source` says how a unit was placed:
#
# - `cpa`: from the table of sites.
# - `lease`: at an offshore lease site, from the package's own table.
# - `reference`: spread over the buses in proportion to the reference run's units. This is used for existing capacity,
#   and for new resources without a site in New York.
# - `bus load`: spread over the buses in proportion to their load.
# - `reference plant`: at the reference run's hydro plants.
#
# The map draws the units placed by a site, with a line to the unit's bus.

buses = CSV.read(joinpath(run_dir, "config", "grid", "bus_config.csv"), DataFrame)
ny = buses[in.(buses.zone, Ref(string.('A':'K'))), :]
spot = Dict(b.busIdx => Point2f(b.xcoord, b.ycoord) for b in eachrow(buses))

fig = Figure(size=(760, 480))
ax = Axis(fig[1, 1]; xlabel="Longitude (°E)", ylabel="Latitude (°N)", aspect=AxisAspect(1.5),
          title="New wind and solar units and their buses (synthetic GenX case)")
sited = units[in.(units.source, Ref(["cpa", "lease"])), :]
for u in eachrow(sited)
    lines!(ax, [Point2f(u.longitude, u.latitude), spot[u.bus_id]]; color=(:black, 0.6), linewidth=1)
end
scatter!(ax, ny.xcoord, ny.ycoord; color=:white, strokecolor=:black, strokewidth=1, markersize=8, label="Bus")
for (label, kinds, color, marker) in [("Onshore wind", ["onshore_wind_new"], "#0072b2", :circle),
                                      ("Offshore wind", ["offshore_wind"], "#56b4e9", :diamond),
                                      ("Utility solar", ["solar_new"], "#e69f00", :rect)]
    k = in.(sited.cls, Ref(kinds))
    scatter!(ax, sited.longitude[k], sited.latitude[k]; color, marker, label,
             markersize=8 .+ 0.35 .* sqrt.(sited.Pmax[k]))
end
for z in unique(ny.zone)
    here = ny[ny.zone .== z, :]
    text!(ax, sum(here.xcoord) / nrow(here), sum(here.ycoord) / nrow(here); text=z, color=:gray50, font=:bold,
          align=(:center, :center))
end
Legend(fig[1, 2], ax; framevisible=false)
fig

# Each letter is at the middle of a zone's buses. Larger markers have more capacity. The offshore unit is at Empire Wind
# 1's lease area, which connects to a bus in New York City. It takes all of GenX's offshore wind in zone J, 1,524 MW,
# whatever the size of the actual project.
#
# ### Limits on ties and interfaces
#
# The run's limits are in `config/grid`. `transmission_expansion.csv` says what GenX's new lines did to them.

new_lines = CSV.read(joinpath(run_dir, "config", "grid", "transmission_expansion.csv"), DataFrame)
new_lines[new_lines.new_mw .> 0, [:genx_line, :new_mw, :target, :change_mw]]

# The lines to Hydro-Québec and Ontario raise the limits of those ties. The line inside New York, from zones C and E to
# zones G to I, changes nothing by default: NYISO's limits already include the lines it expects in the coming years, and
# GenX may have built the same ones. `add_genx_builds=true` adds them.

# ## Supply the hourly series
#
# ACORN needs the hourly output of each wind and solar unit. For a study, compute it from weather data with
# [GridWeather.jl](https://github.com/acorn-model/GridWeather.jl). To try the run, `borrow_series` copies the series of
# the reference run's nearest unit of the same kind.

series_dir = joinpath(run_dir, "time_series")
borrowed = GenXTools.borrow_series(run_dir, reference, joinpath(acorn, "time_series", "historical"), [1983], series_dir)
combine(groupby(borrowed, :file), nrow => :units, :km => maximum => :farthest_km)

# The new folder also links to the reference run's load and hydro series.

readdir(series_dir)

# ## Limit the ties to GenX's flows
#
# By default, ACORN may trade over each tie up to its limit. `build_ties` writes hourly limits from GenX's flows
# instead. GenX solves only some days of the year, so each day of 1983 takes the flows of the GenX day whose load in New
# York is most similar, among those within 45 calendar days.

caps, day_map, tie_summary = GenXTools.build_ties(genx, run_dir, series_dir, 1983, series_dir)
tie_summary[:, [:source, :import_mw, :import_cap_mean, :export_mw, :export_cap_mean]]

# `import_mw` and `export_mw` are the tie's own limits in MW, and the other two columns the averages of the new hourly
# limits. Two ties have the same limit in every hour, because GenX's network lacks them: `Source_PJM_75` (the Ramapo
# tie) and `Source_PJM_HTP_VFT_81` (the Hudson Transmission Project and the Linden VFT).
#
# The next plot shows one tie for two days. When GenX imports, the import limit is GenX's flow and the export limit is
# zero. The flows of this synthetic case are random numbers, so they jump from hour to hour. Both days took the same
# GenX day, so the second repeats the first.

tie = "Source_NEISO_37"
hours = 1:48
fig = Figure()
ax = Axis(fig[1, 1]; xlabel="Hour of the year (UTC)", ylabel="Limit (MW)",
          title="Hourly limits on the tie to New England at bus 37 (synthetic GenX case)")
stairs!(ax, hours, caps[hours, "$(tie)_import"]; color="#0072b2", linewidth=1.5, label="Import")
stairs!(ax, hours, .-caps[hours, "$(tie)_export"]; color="#d55e00", linewidth=1.5, label="Export (negative)")
hlines!(ax, 0; color=:black, linewidth=1)
Legend(fig[1, 2], ax; framevisible=false)
fig

# `day_map` gives the GenX day that each day took.

first(day_map[:, [:local_date, :genx_date, :days_apart, :rms_distance]], 5)

# ## Set the options and check the run
#
# A run's options are the keys of its `simulation.json`, which `build_run` copied from the reference run. Two need a new
# value:
#
# - `tie_limits`: the name of the hourly limits' files. ACORN puts the year in place of `{year}`.
# - `ny_nuclear_floor`: `1.0` keeps New York's nuclear units at full output, as in ACORN's own example. The run's
#   tables would let them run down to 60%.
#
# `interface_limits` also depends on how the run was built. `acorn_interface_limits` gives its value.

settings = JSON.parsefile(joinpath(run_dir, "simulation.json"))
settings["tie_limits"] = "tie_limits_{year}.csv"
settings["ny_nuclear_floor"] = 1.0
settings["interface_limits"] = GenXTools.acorn_interface_limits()
write(joinpath(run_dir, "simulation.json"), JSON.json(settings, 2))
settings["interface_limits"]

# ACORN's `scripts/run.jl` runs a run folder. With `--check`, it only checks the options and looks for every input file.
# It has its own packages, so it runs in a separate Julia process.

script = joinpath(acorn, "scripts", "run.jl")
run(`$(Base.julia_cmd()) --project=$acorn $script $run_dir 1983 --series $series_dir --check`);

# ## Run it
#
# Without `--check` and with two options, the same command simulates the first two days with the free solver HiGHS. That
# takes two to three minutes on a laptop:
#
# ```
# julia --project=<ACORN.jl> <ACORN.jl>/scripts/run.jl <run folder> 1983 --series <run folder>/time_series \
#     --output <results folder> solver=highs max_steps=2
# ```
#
# [ACORN's tutorial](https://acorn-model.github.io/ACORN.jl/stable/tutorial/) reads and plots the results of a run. This
# run is in a temporary folder, which Julia deletes when it closes. To keep one, set `run_dir` to a folder of your own.
#
# ## Next steps
#
# - [From a GenX solution to an ACORN run](running.md) has the same steps from the command line, and the optional ones.
# - [How units are placed](placement.md) describes the rules for every kind of unit.
# - [Modeled neighbors](neighbors.md) gives New England, PJM and Ontario their own generators and load.
# - [Inputs](inputs.md) lists the files and columns that your GenX case needs.
