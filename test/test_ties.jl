# Tie limits on a small synthetic GenX case (tests/test_ties.py of the Python package).

const NZ = 13
const LINES = [("NENG_Rest_to_NY_Z_F", 1, 6), ("NY_Z_A_to_NY_Z_B", 2, 3), ("NY_Z_A_to_PJM_Rest", 2, 11),
               ("HQ_to_NY_Z_J", 12, 8)]                                     # name, origin zone, destination zone
const REP_DOY = [10, 200]                    # calendar days (0-based) the two representative days copy
const QUEBEC_TIES = ["Source_HQ_NE_35", "Source_HQ_NECEC_35", "Source_HQ_ON_103"]    # not in the test run

function make_genx()
    g = joinpath(scratch(), "genx")
    mkpath(joinpath(g, "system"))
    mkpath(joinpath(g, "results"))
    net = DataFrame(Network_zones=["z$i" for i in eachindex(LINES)], Network_Lines=collect(eachindex(LINES)))
    for z in 1:NZ
        net[!, "z$z"] = [z == o ? 1 : z == d ? -1 : 0 for (_, o, d) in LINES]
    end
    net.Line_Max_Flow_MW .= 1000
    net.transmission_path_name = first.(LINES)
    CSV.write(joinpath(g, "system", "Network.csv"), net)
    hours = 0:8759
    year = DataFrame(["Demand_MW_z$z" => 1000 .+ 300 .* sin.(2π .* (hours .% 24 .- 10) ./ 24) .+
                                         200 .* cos.(2π .* hours ./ 8760) .+ 10z for z in 1:NZ])
    CSV.write(joinpath(g, "system", "Demand_data.csv"), year)
    t = vcat([(0:23) .+ 24d for d in REP_DOY]...) .+ 1
    ny = sum(year[t, "Demand_MW_z$z"] for z in 2:9)
    # power_balance: two header rows (component, zone), then t1..t48; only NY Demand columns matter here
    open(joinpath(g, "results", "power_balance.csv"), "w") do io
        println(io, "BalanceComponent,Demand,Demand")
        println(io, "Zone,2,13")
        for (i, v) in enumerate(ny)
            println(io, "t$i,$(-v),-1.0")
        end
    end
    # flows: line 1 +500 into F; line 3 (NY origin) +200 = export to PJM; line 4 alternates sign
    F = zeros(48, length(LINES))
    F[:, 1] .= 500.0
    F[:, 3] .= 200.0
    F[:, 4] = [iseven(i) ? 1300.0 : -100.0 for i in 0:47]
    fl = DataFrame(F, string.(eachindex(LINES)))
    insertcols!(fl, 1, "Line" => ["t$i" for i in 1:48])
    CSV.write(joinpath(g, "results", "flow.csv"), fl)
    return g
end

function empty_tie_map(sources)
    DataFrame(source=sources.source, genx_lines=fill("", nrow(sources)), share=zeros(nrow(sources)))
end

function set_line!(tie_map, source, lines, share)
    i = findfirst(==(source), tie_map.source)
    tie_map.genx_lines[i], tie_map.share[i] = lines, share
end

@testset "ties" begin
    @testset "GenX days: flows oriented into NY, and dates found" begin
        gx = G.genx_days(make_genx())
        @test gx.lines == ["NENG_Rest_to_NY_Z_F", "NY_Z_A_to_PJM_Rest", "HQ_to_NY_Z_J"]   # internal line dropped
        @test all(==(500), gx.flows[!, "NENG_Rest_to_NY_Z_F"])
        @test all(==(-200), gx.flows[!, "NY_Z_A_to_PJM_Rest"])                            # NY origin: export
        @test dayofyear.(gx.dates) .- 1 == REP_DOY
        @test gx.dates == Date(2012, 1, 1) .+ Day.(REP_DOY)                              # GenX's year, a leap year
        @test G.genx_days(make_genx(); first_day=Date(2001, 1, 1)).dates == Date(2001, 1, 1) .+ Day.(REP_DOY)
    end

    @testset "an orientation mismatch is caught" begin
        g = make_genx()
        path = joinpath(g, "system", "Network.csv")
        net = CSV.read(path, DataFrame)
        net.transmission_path_name[1] = "NY_Z_F_to_NENG_Rest"
        CSV.write(path, net)
        @test throws(() -> G.genx_days(g), AssertionError, "does not match")
    end

    @testset "caps are non-negative, within static limits, and every Source is mapped" begin
        gx = G.genx_days(make_genx())
        sources = G.sources(DATA)
        tie_map = empty_tie_map(sources)
        set_line!(tie_map, "Source_NEISO_37", "NENG_Rest_to_NY_Z_F", 1.0)
        set_line!(tie_map, "Source_PJM_75", "NY_Z_A_to_PJM_Rest", 0.5)
        set_line!(tie_map, "Source_HQ_J_81", "HQ_to_NY_Z_J", 1.0)
        day_map = DataFrame(genx_rep=[1, 2, 1])
        caps = G.tie_caps(gx, day_map, sources, tie_map)
        @test nrow(caps) == 72 && all(all(>=(0), c) for c in eachcol(caps))
        for s in eachrow(sources)
            @test all(<=(s.import_mw), caps[!, "$(s.source)_import"])
            @test all(<=(s.export_mw), caps[!, "$(s.source)_export"])
        end
        @test all(==(500), caps.Source_NEISO_37_import) && all(==(0), caps.Source_NEISO_37_export)
        @test all(==(100), caps.Source_PJM_75_export) && all(==(0), caps.Source_PJM_75_import)
        hq = caps.Source_HQ_J_81_import
        @test hq[1] == 1250 && hq[2] == 0 && caps.Source_HQ_J_81_export[2] == 100          # capped at static
        @test throws(() -> G.tie_caps(gx, day_map, sources, tie_map[2:end, :]), ArgumentError, "no row in the tie map")
    end

    @testset "a fixed cap replaces GenX's flows within static limits" begin
        gx = G.genx_days(make_genx())
        sources = G.sources(DATA)
        tie_map = empty_tie_map(sources)
        day_map = DataFrame(genx_rep=[1, 2])
        caps = G.tie_caps(gx, day_map, sources, tie_map;
                          fixed=Dict("Source_PJM_HTP_VFT_81" => 975.0, "Source_NEISO_HVDC_80" => 900.0))
        @test all(==(975), caps.Source_PJM_HTP_VFT_81_import) && all(==(975), caps.Source_PJM_HTP_VFT_81_export)
        @test all(==(530), caps.Source_NEISO_HVDC_80_import)              # held to the 530 MW static limit
        @test all(==(0), caps.Source_HQ_J_81_import)                      # others still follow the map (share 0)
        @test throws(() -> G.tie_caps(gx, day_map, sources, tie_map; fixed=Dict("Source_Nowhere" => 1.0)),
                     ArgumentError, "does not have")
    end

    @testset "the tie map's fixed limits replace GenX's flows, each direction on its own" begin
        gx = G.genx_days(make_genx())
        sources = G.sources(DATA)
        tie_map = empty_tie_map(sources)
        tie_map.fixed_import_mw = Vector{Union{Missing, Float64}}(missing, nrow(tie_map))
        tie_map.fixed_export_mw = Vector{Union{Missing, Float64}}(missing, nrow(tie_map))
        i = findfirst(==("Source_PJM_HTP_VFT_81"), tie_map.source)
        tie_map.fixed_import_mw[i], tie_map.fixed_export_mw[i] = 1230.0, 315.0
        j = findfirst(==("Source_NEISO_HVDC_80"), tie_map.source)
        tie_map.fixed_import_mw[j], tie_map.fixed_export_mw[j] = 900.0, 0.0
        set_line!(tie_map, "Source_NEISO_37", "NENG_Rest_to_NY_Z_F", 1.0)
        day_map = DataFrame(genx_rep=[1, 2])
        caps = G.tie_caps(gx, day_map, sources, tie_map)
        @test all(==(1230), caps.Source_PJM_HTP_VFT_81_import) && all(==(315), caps.Source_PJM_HTP_VFT_81_export)
        @test all(==(530), caps.Source_NEISO_HVDC_80_import)              # held to the 530 MW static limit
        @test all(==(0), caps.Source_NEISO_HVDC_80_export)
        @test all(==(500), caps.Source_NEISO_37_import)                   # other rows still follow GenX
        caps = G.tie_caps(gx, day_map, sources, tie_map; fixed=Dict("Source_PJM_HTP_VFT_81" => 975.0))
        @test all(==(975), caps.Source_PJM_HTP_VFT_81_import) && all(==(975), caps.Source_PJM_HTP_VFT_81_export)
        bad = copy(tie_map)
        bad.genx_lines[i] = "HQ_to_NY_Z_J"
        @test throws(() -> G.tie_caps(gx, day_map, sources, bad), ArgumentError, "both GenX lines and fixed limits")
        bad = copy(tie_map)
        bad.fixed_export_mw[i] = missing
        @test throws(() -> G.tie_caps(gx, day_map, sources, bad), ArgumentError, "give both")
        bad = copy(tie_map)
        bad.fixed_import_mw[i] = -1.0
        @test throws(() -> G.tie_caps(gx, day_map, sources, bad), ArgumentError, "negative")
    end

    @testset "Hydro-Québec's ties to New England and Ontario take their lines' capacity" begin
        tie_map = G.read_table(G.default_tie_map())
        quebec = DataFrame(source=QUEBEC_TIES, import_mw=[1826.0, 1000.0, 1930.0], export_mw=[1826.0, 1000.0, 0.0])
        caps = G.tie_caps(G.genx_days(make_genx()), DataFrame(genx_rep=[1, 2]), quebec, tie_map)
        @test nrow(caps) == 48
        @test all(==(1826), caps.Source_HQ_NE_35_import) && all(==(1826), caps.Source_HQ_NE_35_export)
        @test all(==(1000), caps.Source_HQ_NECEC_35_import)               # held to the run's own, lower limit
        @test all(==(1930), caps.Source_HQ_ON_103_import) && all(==(0), caps.Source_HQ_ON_103_export)
    end

    @testset "matched days stay within the window" begin
        gx = G.genx_days(make_genx())
        load = repeat(collect(range(0.5, 1.0; length=24)), 365) .* gx.peak
        dm = G.match_days(load, gx.peak, gx; window=45)
        @test nrow(dm) == 365
        # with only two GenX days (10 Jan, 19 Jul), a day in early January must use the January one
        @test dm.genx_rep[6] == 1 && dm.genx_rep[201] == 2
        @test count(<=(45), dm.days_apart) > 0
        # GenX's day 200 is 19 July 2012, the same month and day as local day 200 (19 July 2019); on a 365-day year
        # it would be 20 July
        @test gx.dates[2] == Date(2012, 7, 19) && dm.genx_date[200] == "07-19" && dm.days_apart[200] == 0
        gx2001 = G.genx_days(make_genx(); first_day=Date(2001, 1, 1))
        @test G.match_days(load, gx.peak, gx2001; window=45).days_apart[200] == 1
    end

    @testset "the default tie map covers the test run and Hydro-Québec's other ties" begin
        tie_map = G.read_table(G.default_tie_map())
        @test Set(vcat(G.sources(DATA).source, QUEBEC_TIES)) == Set(tie_map.source) && allunique(tie_map.source)
        shared = tie_map[.!ismissing.(tie_map.genx_lines), :]
        for g in groupby(shared, :genx_lines)
            @test isapprox(sum(g.share), 1.0; atol=1e-5)                  # shared lines are split in full
        end
    end

    @testset "the default tie map: fixed limits, and PJM_Rest to the western Sources" begin
        tie_map = G.read_table(G.default_tie_map())
        fixed = Dict(r.source => G.map_fixed(r) for r in eachrow(tie_map) if G.map_fixed(r) !== nothing)
        @test fixed == Dict("Source_PJM_75" => (1000.0, 1000.0), "Source_PJM_HTP_VFT_81" => (1230.0, 315.0),
                            "Source_HQ_NE_35" => (1826.0, 1826.0), "Source_HQ_NECEC_35" => (1200.0, 1200.0),
                            "Source_HQ_ON_103" => (1930.0, 1930.0))
        pjm_rest = tie_map[[!ismissing(x) && occursin("PJM_Rest", x) for x in tie_map.genx_lines], :]
        @test pjm_rest.source == ["Source_PJM_66", "Source_PJM_67"]
        @test isapprox(pjm_rest.share, [315, 660] ./ 975; atol=1e-6)    # in proportion to the static limits
        line_map = G.read_table(G.default_line_map())                    # build --transmission uses the same shares
        for line in ("NY_Z_A_to_PJM_Rest", "NY_Z_C&E_to_PJM_Rest")
            rows = line_map[line_map.genx_line .== line, :]
            @test Dict(zip(rows.target, rows.share)) == Dict(zip(pjm_rest.source, pjm_rest.share))
        end
    end
end
