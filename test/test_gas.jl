# Natural-gas matching to a GenX solution, after acorn-julia (tests/test_gas.py of the Python package).

const ZONAL = Dict(z => [z] for z in ["A", "C", "E", "K"])          # one pool per zone, as acorn-julia matches

function gas_fleet_table()
    rows = [("a1", "A", 100.0, 10.0, Date(2005)), ("a2", "A", 200.0, 8.0, Date(1990)), ("a3", "A", 50.0, 12.0, missing),
            ("c1", "C", 300.0, 9.0, Date(2010)), ("e1", "E", 100.0, 9.0, Date(1970)),
            ("k1", "K", 80.0, 11.0, Date(2000)), ("o1", "A", 500.0, NaN, missing)]
    return DataFrame(Name=first.(rows), zone=[r[2] for r in rows], Pmax=[r[3] for r in rows],
                     COST_1=[r[4] for r in rows], in_service=Union{Missing, Date}[r[5] for r in rows],
                     FuelType=[n == "o1" ? "Fuel Oil 2" : "Natural Gas" for n in first.(rows)])
end

pool_row(report, pool) = report[findfirst(==(pool), report.pool), :]

"""How far above its target the Python version's duplication left a one-pool fleet of units `pmax` (MW) that is
`short` MW below it: units drawn with numpy's `default_rng(seed)` and copied until the shortfall is covered."""
function python_duplication(pmax, short, seed)
    rng, added = G.NPRandom.default_rng(seed), 0.0
    while added < short
        added += pmax[G.NPRandom.integers(rng, length(pmax)) + 1]
    end
    return added - short
end

"""A one-zone gas pool (zone K) of units with the given sizes (MW), in service in the given years."""
function gas_pool(pmax, years)
    n = length(pmax)
    return DataFrame(Name=["u$i" for i in 1:n], zone=fill("K", n), Pmax=Float64.(pmax), COST_1=fill(10.0, n),
                     in_service=Union{Missing, Date}[Date(y) for y in years], FuelType=fill("Natural Gas", n))
end

@testset "gas" begin
    @testset "combined zones are split by existing gas" begin
        t = G.split_combined_zones(Dict("C&E" => 200.0, "A" => 50.0), gas_fleet_table())
        @test t["C"] ≈ 150.0 && t["E"] ≈ 50.0 && t["A"] == 50.0
    end

    @testset "highest_cost_first retires until the reduction is reached" begin
        kept, rep = G.match_gas(gas_fleet_table(), Dict("A" => 200.0, "C" => 300.0, "E" => 100.0, "K" => 80.0);
                                method="highest_cost_first", pools=ZONAL)
        # A has 350 MW, needs -150: retire a3 (cost 12, 50 MW) then a1 (cost 10, 100 MW)
        @test Set(kept.Name[kept.zone .== "A"]) == Set(["a2"])
        @test pool_row(rep, "A").units_retired == 2
        @test !("o1" in kept.Name)                                    # oil never kept
    end

    @testset "oldest_first takes undated units first, then the oldest" begin
        kept, _ = G.match_gas(gas_fleet_table(), Dict("A" => 300.0); pools=ZONAL)
        # A has 350 MW against a 300 MW target: a3 (no date, 50 MW) is retired first and closes the gap
        @test Set(kept.Name[kept.zone .== "A"]) == Set(["a1", "a2"])
        kept, rep = G.match_gas(gas_fleet_table(), Dict("A" => 200.0); pools=ZONAL)
        # against 200 MW, a3 leaves 100 MW to retire; a2 (1990, 200 MW) is exactly twice that and stays, since
        # retiring it would leave A as far below the target as keeping it leaves A above; a1 (2005) closes the gap
        @test Set(kept.Name[kept.zone .== "A"]) == Set(["a2"]) && pool_row(rep, "A").error_mw == 0
    end

    @testset "a pool like K keeps its newest unit when retiring it would leave the pool farther from its target" begin
        # 34 units in service from 1956 to 1989 (3,365.2 MW, the sizes of K's units other than Caithness) and one of
        # 373 MW from 2009, against a 335.2 MW target: retiring the 34 leaves 37.8 MW still to retire, and retiring the
        # 373 MW unit would leave the pool 335.2 MW short
        old = [53.0, 209, 201, 410, 410, 24, 22, 22, 24, 22, 22, 23, 41.8, 41.8, 41.8, 41.8, 411, 413, 61, 111, 46, 49,
               49, 50, 49, 60, 48, 49, 47, 48, 51, 50, 83, 81]
        pool = gas_pool([old; 373.0], [1956:1989; 2009])
        kept, rep = G.match_gas(pool, Dict("K" => 335.2); pools=Dict("K" => ["K"]))
        @test kept.Name == ["u35"]
        @test pool_row(rep, "K").units_retired == 34 && pool_row(rep, "K").error_mw ≈ 37.8
    end

    @testset "a large old unit is kept when a smaller newer one closes the gap" begin
        # 450 MW against a 350 MW target: retiring the 300 MW unit of 1970 would leave the pool 200 MW short, so it
        # stays, and the 100 MW unit of 2000 is retired instead; the 50 MW unit of 2010 stays, since the gap is closed
        kept, rep = G.match_gas(gas_pool([300, 100, 50], [1970, 2000, 2010]), Dict("K" => 350.0);
                                pools=Dict("K" => ["K"]))
        @test Set(kept.Name) == Set(["u1", "u3"]) && pool_row(rep, "K").error_mw == 0
    end

    @testset "retirement is never farther from the target than the best run of oldest units, beyond tolerance" begin
        # 300 random pools of 1 to 10 units (1 to 500 MW) with random targets below their capacity; a run is the
        # first k units of the order, as the Python version retired them
        rng, worse = G.NPRandom.default_rng(7), []
        for _ in 1:300
            n = G.NPRandom.integers(rng, 10) + 1
            pmax = [Float64(G.NPRandom.integers(rng, 500) + 1) for _ in 1:n]
            target = Float64(G.NPRandom.integers(rng, Int(sum(pmax))))
            pool = gas_pool(pmax, 1950 .+ (1:n))                       # oldest first is the order u1, u2, ...
            _, rep = G.match_gas(pool, Dict("K" => target); pools=Dict("K" => ["K"]))
            best_run = minimum(abs(sum(pmax) - sum(pmax[1:k]) - target) for k in 0:n)
            abs(pool_row(rep, "K").error_mw) <= max(best_run, 0.01) || push!(worse, (pmax, target))
        end
        @test isempty(worse)
    end

    @testset "a combined zone retires across its zones by age" begin
        kept, rep = G.match_gas(gas_fleet_table(), Dict("C&E" => 300.0);
                                pools=Dict("C&E" => ["C", "E"], "A" => ["A"], "K" => ["K"]))
        # C&E has 400 MW against a 300 MW target: e1 (1970, zone E) is older than c1 (2010, zone C)
        @test Set(kept.Name[in(["C", "E"]).(kept.zone)]) == Set(["c1"])
        @test pool_row(rep, "C&E").kept_mw_by_zone == "C 300; E 0"
        # with acorn-julia's split (C 225, E 75), each zone's one unit is more than twice its gap (300 MW against 75 in
        # C, 100 against 25 in E), so both units stay; acorn-julia retires both
        t = G.split_combined_zones(Dict("C&E" => 300.0), gas_fleet_table())
        kept, _ = G.match_gas(gas_fleet_table(), Dict(z => t[z] for z in ["C", "E"]); pools=ZONAL)
        @test Set(kept.Name[in(["C", "E"]).(kept.zone)]) == Set(["c1", "e1"])
    end

    @testset "targets must name pools" begin
        @test_throws AssertionError G.match_gas(gas_fleet_table(), Dict("C" => 300.0))   # C is part of the C&E pool
    end

    @testset "a unit is retired only if retiring it brings the pool closer to its target" begin
        kept, _ = G.match_gas(gas_fleet_table(), Dict("A" => 300.0); method="highest_cost_first", pools=ZONAL)
        @test Set(kept.Name[kept.zone .== "A"]) == Set(["a1", "a2"])     # need -50: a3 (50 MW) exactly
        kept, _ = G.match_gas(gas_fleet_table(), Dict("A" => 320.0); method="highest_cost_first", pools=ZONAL)
        # need -30: retiring a3 leaves A 20 MW short, closer than the 30 MW over of keeping it
        @test sum(kept.Pmax[kept.zone .== "A"]) == 300
        kept, _ = G.match_gas(gas_fleet_table(), Dict("A" => 330.0); method="highest_cost_first", pools=ZONAL)
        # need -20: retiring a3 would leave A 30 MW short, and a1 and a2 are larger, so all three stay
        @test sum(kept.Pmax[kept.zone .== "A"]) == 350
    end

    @testset "duplication copies units while that brings the pool closer, with unique names" begin
        kept, rep = G.match_gas(gas_fleet_table(), Dict("K" => 250.0); seed=1, pools=ZONAL)
        k = kept[kept.zone .== "K", :]
        # 80 + 2 x 80 = 240 MW is 10 MW short, nearer the target than the 70 MW over of a third copy
        @test sum(k.Pmax) == 240 && allunique(k.Name)
        @test pool_row(rep, "K").units_duplicated == 2
    end

    @testset "a pool like F stops 35.8 MW short where the Python version overshot by 291.2 MW" begin
        # F's 11 units (3,181 MW) against a target 318.8 MW above them. With seed 188 the Python version drew and
        # copied 140, 143 and 327 MW (291.2 MW over); after the first two, 35.8 MW is left and no unit is less than
        # twice that (the smallest is 78 MW), so copying stops before the third draw
        f = [78.0, 143, 84, 304, 140, 390, 378, 392, 618, 327, 327]
        @test python_duplication(f, 318.8, 188) ≈ 291.2
        kept, rep = G.match_gas(gas_pool(f, 1990:2000), Dict("K" => 3499.8); seed=188, pools=Dict("K" => ["K"]))
        @test pool_row(rep, "K").units_duplicated == 2 && pool_row(rep, "K").error_mw ≈ -35.8
        @test sort(kept.Pmax[endswith.(kept.Name, r"_DUP_\d")]) == [140, 143]
    end

    @testset "a unit of exactly twice the shortfall is not copied, and copying stops when no unit can help" begin
        for seed in 0:20                                                # whatever the draws, only the 50 MW unit helps
            _, rep = G.match_gas(gas_pool([100, 50], [1990, 2000]), Dict("K" => 200.0); seed,
                                 pools=Dict("K" => ["K"]))
            @test pool_row(rep, "K").units_duplicated == 1 && pool_row(rep, "K").error_mw == 0
        end
        _, rep = G.match_gas(gas_pool([100], [1990]), Dict("K" => 150.0); pools=Dict("K" => ["K"]))
        @test pool_row(rep, "K").units_duplicated == 0 && pool_row(rep, "K").error_mw == -50
    end

    @testset "duplication is never farther from the target than the Python version's, beyond tolerance" begin
        # 300 random pools of 1 to 8 units (1 to 500 MW), shortfalls of 1 to 1,500 MW and seeds; one pool, so both
        # rules start from the same draws
        rng, worse = G.NPRandom.default_rng(11), []
        for _ in 1:300
            n = G.NPRandom.integers(rng, 8) + 1
            pmax = [Float64(G.NPRandom.integers(rng, 500) + 1) for _ in 1:n]
            short, seed = Float64(G.NPRandom.integers(rng, 1500) + 1), G.NPRandom.integers(rng, 10_000)
            _, rep = G.match_gas(gas_pool(pmax, 1950 .+ (1:n)), Dict("K" => sum(pmax) + short); seed,
                                 pools=Dict("K" => ["K"]))
            abs(pool_row(rep, "K").error_mw) <= max(python_duplication(pmax, short, seed), 0.01) + 1e-9 ||
                push!(worse, (pmax, short, seed))
        end
        @test isempty(worse)
    end

    @testset "scale zero retires all gas" begin
        kept, _ = G.match_gas(gas_fleet_table(), Dict(z => 0.0 for z in ["A", "C", "E", "K"]); pools=ZONAL)
        @test nrow(kept) == 0
    end

    @testset "the default fleet reads and maps to ACORN's columns" begin
        f = G.read_fleet()
        @test nrow(f) == 227 && allunique(f.Name)
        @test "zone" in names(f) && "bus_id" in names(f)
        # the fitted no-load terms are kept, negative ones included
        @test f.HeatRateLM_0 == G.read_table(joinpath(G.DATA, "existing_thermal_fleet.csv")).HeatRateLM_0
        @test (count(<(0), f.HeatRateLM_0), count(>(0), f.HeatRateLM_0)) == (38, 83)
    end

    @testset "ten units' curves, capacities and ramps are corrected, and nothing else" begin
        fleet_file = joinpath(G.DATA, "existing_thermal_fleet.csv")
        new, old = G.read_table(fleet_file), G.read_table(PYTHON_FLEET)
        fix = G.read_table(joinpath(G.DATA, "heat_rate_corrections.csv"))
        curve = ["HeatRateLM_1", "HeatRateLM_0", "HeatRateQM_2", "HeatRateQM_1", "HeatRateQM_0"]
        size = ["Pmax", "Pmin", "maxRampAgc", "maxRamp10", "maxRamp30", "maxRamp60"]
        rest = Not([curve; size])
        @test names(new) == names(old) && isequal(new[:, rest], old[:, rest])
        changed = [any(new[i, c] != old[i, c] for c in [curve; size]) for i in 1:nrow(old)]
        @test sort(new.PTID[changed]) == sort(fix.PTID)
        # the other 217 rows are nygrid2sienna's lines, character for character
        @test readlines(fleet_file)[[true; .!changed]] == readlines(PYTHON_FLEET)[[true; .!changed]]
        for r in eachrow(fix)
            was, is = only(eachrow(old[old.PTID .== r.PTID, :])), only(eachrow(new[new.PTID .== r.PTID, :]))
            @test is.Name == r.Name
            @test (was.Pmax, is.Pmax) == (r.record_pmax, r.pmax)
            m = is.Pmax / was.Pmax
            @test all(isapprox(is[c], m * was[c]; rtol=1e-8) for c in size)
            # at each fraction of Pmax, the fitted line's and quadratic's heat rates are the old ones over the divisor
            line(u, x) = u.HeatRateLM_1 + u.HeatRateLM_0 / x
            quadratic(u, x) = u.HeatRateQM_2 * x + u.HeatRateQM_1 + u.HeatRateQM_0 / x
            @test all(isapprox(f(is, x * is.Pmax) * r.divisor, f(was, x * was.Pmax); rtol=1e-8)
                      for f in (line, quadratic), x in (0.3, 0.6, 1.0))
            ismissing(r.record_mwh) && continue                 # Astoria 3 and 5, whose output was counted twice
            # the corrected curve, over the hours the unit ran, averages the plant's EIA-923 heat rate
            average = is.HeatRateLM_1 + is.HeatRateLM_0 * r.record_hours / (m * r.record_mwh)
            @test average ≈ r.eia_fuel_mmbtu / r.eia_net_mwh rtol = 0.005
            # net generation above the recorded gross output is what shows that the record is incomplete
            @test r.eia_net_mwh > 1.15 * r.record_mwh
        end
    end

    @testset "the default method with the corrected capacities" begin
        targets = Dict("A" => 250.0, "B" => 50.0, "C&E" => 1700.0, "F" => 3500.0, "G-I" => 800.0, "J" => 3800.0,
                       "K" => 900.0)
        kept = [G.match_gas(G.add_in_service(G.read_fleet(p)), targets)[1] for p in (nothing, PYTHON_FLEET)]
        bethlehem = [only(eachrow(k[k.Name .== "Bethlehem Energy Center", :])) for k in kept]
        @test [b.heat_rate for b in bethlehem] ≈ [6.573280608, 9.794188106]
        @test [b.Pmax for b in bethlehem] == [893.1, 618.0]
        # zone F keeps less of its other capacity, and stays as close to its target
        others = [sum(k.Pmax[(k.zone .== "F") .& (k.Name .!= "Bethlehem Energy Center")]) for k in kept]
        @test others[1] < others[2]
        @test all(abs(sum(k.Pmax[k.zone .== "F"]) - targets["F"]) < 100 for k in kept)
    end

    @testset "names compared as Python's difflib compares them" begin
        @test G.sequence_ratio("abcd", "bcde") == 0.75
        @test G.sequence_ratio("Jamestown 5", "Jamestown 6") == 2 * 10 / 22
    end

    @testset "in-service dates from the Gold Book" begin
        f = G.add_in_service(G.read_fleet())
        date(name) = only(f.in_service[f.Name .== name])
        @test date("Independence") == Date(1994, 11, 1)              # through the PTID alias table
        @test date("Jamestown 5") == Date(1951, 8, 1)                # PTID 1658 covers Jamestown 5 and 6: by name
        @test date("Jamestown 6") == Date(1968, 8, 1)
        @test ismissing(date("Binghamton (RET - 1/9/18)"))           # retired 2018, not in the 2026 Gold Book
    end
end
