# add_transmission: a GenX solution's builds widen the reference run's limits.

"""A reference run with an interface table that differs from the default in two limits and the test interconnects, a
GenX Network.csv and a combined expansion table of two solutions, in a scratch directory. Returns (run, network,
expansion)."""
function transmission_fixture()
    dir = scratch()
    grid = mkpath(joinpath(dir, "ref", "config", "grid"))
    # the default table that add_transmission starts from has E-G 2300 and I-J 4400
    reflim = replace(read(G.interface_table(G.default_interface_limits()), String),
                     "6,-1600,2300,E-G" => "6,-1600,3300,E-G", "10,-9999,4400,I-J" => "10,-9999,5172,I-J")
    write(joinpath(grid, "interfaceflow_limits.csv"), reflim)
    write(joinpath(grid, "interfaceflow_mapping.csv"), "index,mapping,sign\n1,53-55,-1\n1,54-52,1\n")
    cp(joinpath(DATA, "external_interconnects.csv"), joinpath(grid, "external_interconnects.csv"))
    write(joinpath(dir, "Network.csv"), """
        Network_zones,Network_Lines,transmission_path_name,Line_Max_Flow_MW
        z1,6,NY_Z_A_to_PJM_Rest,550
        z2,10,NY_Z_C&E_to_NY_Z_G-I,1600
        z3,13,NY_Z_G-I_to_NY_Z_J,5400
        z4,16,NY_Z_K_to_PJM_East,660
        z5,17,PJM_East_to_PJM_Rest,9980
        z6,20,HQ_to_NY_Z_J,0
        z7,99,Unmapped_line,100
        z8,,,
        """)
    rows = ["Line,New_Trans_Capacity,Cost_Trans_Capacity,case id,Iter,MGA"]
    for (line, min, max) in [(6, 100, 0), (10, 999.99999, 0), (13, 2.4e-5, 0), (16, 53, 0), (17, 798, 0), (20, 1250, 0),
                             (99, 0, 40)]
        push!(rows, "$line,$min,0,MGA_0.1_1,1,Min", "$line,$max,0,MGA_0.1_1,1,Max")
    end
    write(joinpath(dir, "expansion.csv"), join(rows, "\n") * "\n")
    return joinpath(dir, "ref"), joinpath(dir, "Network.csv"), joinpath(dir, "expansion.csv")
end

limits(out) = G.read_table(joinpath(out, "config", "grid", "interfaceflow_limits.csv"))
interconnects(out) = G.read_table(joinpath(out, "config", "grid", "external_interconnects.csv"))

@testset "transmission" begin
    run, network, expansion = transmission_fixture()
    out = joinpath(dirname(run), "out")
    quiet(f) = redirect_stdout(f, devnull)

    report = quiet(() -> G.add_transmission(expansion, run, out; network, mga="Min", add_genx_builds=true))
    lim = limits(out)
    bounds(l, zones) = Tuple(l[l.zones .== zones, [:rating_lb, :rating_ub]][1, :])
    @testset "add_genx_builds: interfaces widen both ways from the 2026 RNA limits, unlimited bounds stay" begin
        @test nrow(lim) == 16
        @test bounds(lim, "E-G") == (-2600.0, 3300.0)
        @test bounds(lim, "E-F+E-G") == (-4400.0, 6150.0)
        @test bounds(lim, "E-G+F-G+ISONE-G") == (-9999.0, 6500.0)     # UPNY-SENY
        # 2.4e-5 MW rounds to 0, and -9999 is unlimited
        @test bounds(lim, "I-J") == (-9999.0, 4400.0)
        @test bounds(lim, "K-J") == (-800.0, 1150.0)
        @test bounds(lim, "I-K+J-K") == (-3625.0, 3250.0)             # ConEd-LIPA: no build into K
    end
    @testset "PJM_East to PJM_Rest: GenX's existing plus new capacity" begin
        @test Tuple(lim[lim.zones .== "PJM_East-PJM_Rest", [:index, :rating_lb, :rating_ub]][1, :]) ==
              (14, -10778.0, 10778.0)
    end
    @testset "or from another table on the same interfaces" begin
        own = joinpath(dirname(run), "own")
        quiet(() -> G.add_transmission(expansion, run, own; network, mga="Min", add_genx_builds=true,
                                       interface_limits=joinpath(run, "config", "grid", "interfaceflow_limits.csv")))
        @test bounds(limits(own), "E-G") == (-2600.0, 4300.0)
        quiet(() -> G.add_transmission(expansion, run, own; network, mga="Min", interface_limits="rna2020",
                                       add_genx_builds=true))
        l = limits(own)
        @test bounds(l, "E-G") == (-2600.0, 3300.0)
        @test bounds(l, "E-G+F-G+ISONE-G") == (-9999.0, 8150.0)
        @test bounds(l, "K-J") == (-320.0, 505.0)
        other = joinpath(dirname(run), "other.csv")
        write(other, "index,rating_lb,rating_ub,zones\n6,-1600,2300,E-G\n")
        @test throws(() -> G.add_transmission(expansion, run, own; network, mga="Min", interface_limits=other),
                     ArgumentError, "list different interfaces")
        @test throws(() -> G.add_transmission(expansion, run, own; network, mga="Min", interface_limits="rna2018"),
                     ArgumentError, "interface_limits must be one of \"rna2020\", \"rna2026\", \"genx\" or a CSV file")
    end
    ext = interconnects(out)
    row(name, bus) = ext[(ext.name .== name) .& (ext.bus_id .== bus), :][1, :]
    @testset "interconnects: added in shares, or set to GenX's total" begin
        @test (row("PJM_HVDC_Neptune", 79).if_min_mw, row("PJM_HVDC_Neptune", 79).if_max_mw) == (-713.0, 713.0)
        @test row("PJM", 66).if_max_mw ≈ 315 + 0.323077 * 100
        @test row("PJM", 67).if_min_mw ≈ -(660 + 0.676923 * 100)
        @test (row("PJM", 75).if_min_mw, row("PJM", 75).if_max_mw) == (-2000.0, 2000.0)  # Ramapo: no PJM_Rest share
        @test (row("HQ_J", 81).if_min_mw, row("HQ_J", 81).if_max_mw) == (-1250.0, 1250.0)
        @test row("PJM_HTP_VFT", 81).if_max_mw == 1320
        @test ext.border_branches[1] == "29-37,35-73"
    end
    @testset "the report lists each limit a built line reaches" begin
        @test sort(unique(report.line)) == [6, 10, 16, 17, 20]
        @test nrow(report) == 8                       # line 6 reaches two PJM rows and line 10 three interfaces
        @test only(report[report.line .== 17, :table]) == "interface"
        @test only(report[report.line .== 17, :change_mw]) == 798.0
        @test only(report[report.line .== 20, :change_mw]) == 0.0
        @test isfile(joinpath(out, "config", "grid", "transmission_expansion.csv"))
        @test read(joinpath(out, "config", "grid", "interfaceflow_mapping.csv")) ==
              read(joinpath(run, "config", "grid", "interfaceflow_mapping.csv"))
    end
    @testset "by default New York's interfaces keep the table's limits" begin
        tab = joinpath(dirname(run), "table")
        r = quiet(() -> G.add_transmission(expansion, run, tab; network, mga="Min"))
        l, base = limits(tab), G.read_table(G.interface_table("rna2026"))
        ny = l.zones .!= "PJM_East-PJM_Rest"
        @test l.zones == base.zones
        @test (l.rating_lb[ny], l.rating_ub[ny]) == (Float64.(base.rating_lb[ny]), Float64.(base.rating_ub[ny]))
        @test bounds(l, "PJM_East-PJM_Rest") == (-10778.0, 10778.0)
        @test isequal(interconnects(tab), ext)
        built = r[r.line .== 10, :]
        @test sort(built.target) == ["E-F+E-G", "E-G", "E-G+F-G+ISONE-G"]
        @test all(built.change_mw .== 0) && all(occursin.("not added", built.note))
        @test nrow(r) == nrow(report)
    end
    @testset "ACORN's interface_limits for the run" begin
        @test G.acorn_interface_limits() == "rna2026"
        @test G.acorn_interface_limits("rna2020") == "rna2020"
        @test G.acorn_interface_limits("rna2026", true) == "interfaceflow_limits.csv"
        @test G.acorn_interface_limits("genx") == "interfaceflow_limits.csv"
        @test G.acorn_interface_limits(joinpath(run, "config", "grid", "interfaceflow_limits.csv")) ==
              "interfaceflow_limits.csv"
    end
    @testset "building again starts from the reference run" begin
        quiet(() -> G.add_transmission(expansion, run, out; network, mga="Min", add_genx_builds=true))
        @test limits(out) == lim
    end
    @testset "a total of 0 MW closes the interconnect" begin
        maxout = joinpath(dirname(run), "max")
        map_ = joinpath(dirname(run), "map.csv")
        write(map_, read(G.default_line_map(), String) * "Unmapped_line,none,,,0,\n")
        quiet(() -> G.add_transmission(expansion, run, maxout; network, mga="Max", line_map_path=map_))
        x = interconnects(maxout)
        @test x[x.name .== "HQ_J", :if_max_mw] == [0.0]
        l = limits(maxout)                                  # and no build keeps GenX's existing capacity
        @test Tuple(l[l.zones .== "PJM_East-PJM_Rest", [:rating_lb, :rating_ub]][1, :]) == (-9980.0, 9980.0)
    end
    @testset "errors" begin
        @test throws(() -> G.add_transmission(expansion, run, joinpath(dirname(run), "e"); network, mga="Max"),
                     ArgumentError, "Unmapped_line gains 40.0 MW")
        @test throws(() -> G.add_transmission(expansion, run, run; network, mga="Min"), ArgumentError,
                     "must differ from the reference run")
        @test throws(() -> G.add_transmission(expansion, run, out; mga="Min"), ArgumentError, "network")
        @test throws(() -> G.add_transmission(expansion, run, out; network), ArgumentError, "matches 2 solutions")
    end
end

"""GenX's inputs_p3 Network.csv (every line) and the least-cost Current Policy solution's builds, in `dir`. Returns
(network, expansion)."""
function genx_network(dir)
    lines = [(1, "NENG_Rest_to_NY_Z_D", 0), (2, "NENG_Rest_to_NY_Z_F", 800), (3, "NENG_Rest_to_NY_Z_G-I", 600),
             (4, "NENG_Rest_to_NY_Z_K", 734), (5, "NY_Z_A_to_NY_Z_B", 1800), (6, "NY_Z_A_to_PJM_Rest", 550),
             (7, "NY_Z_B_to_NY_Z_C&E", 1050), (8, "NY_Z_C&E_to_NY_Z_D", 1375), (9, "NY_Z_C&E_to_NY_Z_F", 0),
             (10, "NY_Z_C&E_to_NY_Z_G-I", 1600), (11, "NY_Z_C&E_to_PJM_Rest", 500), (12, "NY_Z_F_to_NY_Z_G-I", 3475),
             (13, "NY_Z_G-I_to_NY_Z_J", 5400), (14, "NY_Z_G-I_to_NY_Z_K", 460), (15, "NY_Z_J_to_NY_Z_K", 800),
             (16, "NY_Z_K_to_PJM_East", 660), (17, "PJM_East_to_PJM_Rest", 9980), (18, "HQ_to_NENG_Rest", 1826),
             (19, "HQ_to_NY_Z_D", 1000), (20, "HQ_to_NY_Z_J", 0), (21, "IESO_to_NY_Z_A", 1450),
             (22, "IESO_to_NY_Z_D", 300), (23, "IESO_to_HQ", 1930)]
    write(joinpath(dir, "Network_p3.csv"), "Network_zones,Network_Lines,transmission_path_name,Line_Max_Flow_MW\n" *
          join(["z$l,$l,$p,$mw" for (l, p, mw) in lines], "\n") * "\n")
    built = Dict(8 => 151.42399, 10 => 999.99999, 12 => 6.6e-7, 13 => 2.4e-5, 16 => 53, 17 => 798, 18 => 1200,
                 20 => 1250)
    write(joinpath(dir, "network_expansion_p3.csv"), "Line,New_Trans_Capacity,Cost_Trans_Capacity\n" *
          join(["$l,$(get(built, l, 0.0)),0" for (l, _, _) in lines], "\n") * "\n")
    return joinpath(dir, "Network_p3.csv"), joinpath(dir, "network_expansion_p3.csv")
end

@testset "transmission with interface_limits = \"genx\"" begin
    run, small_network, small_expansion = transmission_fixture()
    network, expansion = genx_network(dirname(run))
    out = joinpath(dirname(run), "genx")
    quiet(f) = redirect_stdout(f, devnull)
    report = quiet(() -> G.add_transmission(expansion, run, out; network, interface_limits="genx"))
    lim = limits(out)
    bounds(zones) = Tuple(lim[lim.zones .== zones, [:rating_lb, :rating_ub]][1, :])
    @testset "GenX's existing plus new capacity, the same both ways" begin
        @test bounds("A-B") == (-1800.0, 1800.0)
        @test bounds("B-C") == (-1050.0, 1050.0)
        @test bounds("D-E") == (-1526.4, 1526.4)            # 1,375 MW existing and 151.4 MW built
        @test bounds("F-G") == (-3475.0, 3475.0)            # 6.6e-7 MW rounds to 0
        @test bounds("I-J") == (-5400.0, 5400.0)
        @test bounds("I-K") == (-460.0, 460.0)
        @test bounds("K-J") == (-800.0, 800.0)
        @test bounds("PJM_East-PJM_Rest") == (-10778.0, 10778.0)
    end
    @testset "C&E's lines to F and to G-I set E-F+E-G; the rest keep the limits of rna2026" begin
        @test bounds("E-F+E-G") == (-2600.0, 2600.0)         # F: 0 MW existing; G-I: 1,600 MW existing, 1,000 built
        @test bounds("E-F") == (-9999.0, 4125.0)
        @test bounds("E-G") == (-1600.0, 2300.0)             # rna2026's, not the reference run's 3,300 MW
        @test bounds("C-E") == (-9999.0, 4975.0)
        @test bounds("G-H") == (-9999.0, 7575.0)
        @test bounds("H-I") == (-9999.0, 8450.0)
        @test bounds("E-G+F-G+ISONE-G") == (-9999.0, 5500.0)
        @test bounds("I-K+J-K") == (-3625.0, 3250.0)
    end
    @testset "interconnects widen as with the tables" begin
        ext = interconnects(out)
        neptune = ext[ext.name .== "PJM_HVDC_Neptune", :][1, :]
        @test (neptune.if_min_mw, neptune.if_max_mw) == (-713.0, 713.0)
    end
    @testset "the report puts each interface's change on one of its lines" begin
        r = report[report.target .== "E-F+E-G", :]
        @test sort(r.line) == [9, 10]
        @test sum(r.change_mw) == 2600.0 - 5150.0
        @test only(report[report.target .== "B-C", :change_mw]) == 1050.0 - 2000.0
        @test isempty(report[(report.table .== "interface") .& (report.target .== "E-G"), :])
    end
    @testset "errors" begin
        @test throws(() -> G.add_transmission(expansion, run, out; network, interface_limits="genx",
                                              add_genx_builds=true), ArgumentError, "already in GenX's limits")
        @test throws(() -> G.add_transmission(small_expansion, run, joinpath(dirname(run), "g2");
                                              network=small_network, mga="Min", interface_limits="genx"),
                     ArgumentError, "GenX line NY_Z_A_to_NY_Z_B, for A-B, is not in Network.csv")
    end
end

@testset "command line: build takes --transmission and --network" begin
    a = G.parse_args(["build", "--genx", "g", "--run", "r", "--out", "o", "--transmission", "t", "--network", "n"],
                     G.cli_settings(; testing=true))["build"]
    @test (a["transmission"], a["network"]) == ("t", "n")
    @test a["interface-limits"] == G.default_interface_limits()
    @test a["add-genx-builds"] == false
    @test a["offshore-sites"] == G.default_offshore_sites()
    g = G.parse_args(["build", "--genx", "g", "--run", "r", "--out", "o", "--interface-limits", "genx"],
                     G.cli_settings(; testing=true))["build"]
    @test g["interface-limits"] == "genx"
    t = G.parse_args(["build", "--genx", "g", "--run", "r", "--out", "o", "--add-genx-builds",
                      "--interface-limits", "rna2020"], G.cli_settings(; testing=true))["build"]
    @test (t["add-genx-builds"], t["interface-limits"]) == (true, "rna2020")
end
