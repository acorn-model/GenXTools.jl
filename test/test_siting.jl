# Buses, CPAs and siting rules on small synthetic cases (tests/test_siting.py of the Python package).

"""Two pools: C&E (zones C and E) and K, with loads and coordinates."""
make_buses() = DataFrame(bus_id=[1, 2, 3, 4, 5], name=["c1", "c2", "e1", "k1", "k2"], zone=["C", "C", "E", "K", "K"],
                         pool=["C&E", "C&E", "C&E", "K", "K"], latitude=[43.0, 42.0, 44.0, 40.8, 40.9],
                         longitude=[-76.0, -76.0, -75.0, -73.0, -72.5], load=[300.0, 100.0, 100.0, 50.0, 0.0])

function capacity_table(rows...)
    parts = [split(r[1], "_"; limit=4) for r in rows]
    return DataFrame(resource=[String(r[1]) for r in rows], genx_zone=[String(p[3]) for p in parts],
                     technology=[String(p[4]) for p in parts], cls=[String(r[2]) for r in rows],
                     EndCap=[Float64(r[3]) for r in rows],
                     EndEnergyCap=[Float64(length(r) > 3 ? r[4] : 0.0) for r in rows])
end

function nuclear_fleet()
    f = DataFrame(Name=["Old", "Mid", "New"], bus_id=[1, 1, 2], PG=[100.0, 200.0, 300.0], Pmax=[100.0, 200.0, 300.0])
    for c in G.NUCLEAR_COLUMNS
        c in names(f) || (f[!, c] = fill(c == "zone" ? "C" : 0.0, 3))
    end
    f.in_service = Union{Missing, Date}[Date(1969), Date(1975), Date(1988)]
    f.pool = fill("C&E", 3)
    return f
end

gas_units() = DataFrame(Name=["cc1", "cc2", "st1", "ct1"], zone=["C", "E", "C", "K"],
                        UnitType=["Combined Cycle", "Combined Cycle", "Steam Turbine", "Combustion Turbine"],
                        bus_id=[1, 3, 2, 4], Pmax=[100.0, 100.0, 50.0, 40.0], heat_rate=[7.0, 8.0, 10.0, 12.0])

function cpa_file()
    rows = []
    for (it, endcap) in [(0, 100.0), (1, 999.0)], (id, state, lat, lon, mw) in [(1, "New York", 43.0, -76.1, 30.0),
                                                                              (2, "New York", 42.1, -76.0, 10.0),
                                                                              (3, "Pennsylvania", 41.9, -76.0, 60.0)]
        push!(rows, (iter=it, Resource="NY_Z_C&E_utilitypv_class1_moderate_1", EndCap=endcap, CPA_ID=id, state=state,
                     latitude=lat, longitude=lon, cpa_mw=mw))
    end
    path = joinpath(scratch(), "cpa.csv")
    CSV.write(path, DataFrame(rows))
    return path
end

lookup(df, key, value, k) = only(df[df[!, key] .== k, value])

@testset "siting" begin
    @testset "haversine: one degree of latitude" begin
        @test isapprox(G.haversine_km(40.0, -75.0, 41.0, -75.0), 111.19; atol=0.01)
    end

    @testset "nearest uses latitude and longitude in order" begin
        bus, km = G.nearest([42.1, 43.9], [-76.0, -75.1], make_buses())
        @test bus == [2, 3]
        @test isapprox(km[1], 11.1; atol=0.1)
    end

    @testset "spread by reference and evenly" begin
        b = make_buses()[make_buses().pool .== "C&E", :]
        @test G.by_reference(90.0, b, Dict(1 => 2.0, 3 => 1.0)) == ([1, 2, 3], [60.0, 0.0, 30.0])
        @test G.by_reference(90.0, b, Dict{Int, Float64}()) == ([1, 2, 3], [30.0, 30.0, 30.0])
    end

    @testset "buses read from a run" begin
        run = scratch()
        mkpath(joinpath(run, "config", "grid"))
        mkpath(joinpath(run, "config", "load"))
        cp(joinpath(DATA, "bus_config.csv"), joinpath(run, "config", "grid", "bus_config.csv"))
        CSV.write(joinpath(run, "config", "load", "load_baseline_config.csv"),
                  DataFrame(zone=["J"], bus_id=[82], load_MW=[5.0], total_zonal=[5.0], participation_factor=[1.0],
                            Name=["base_0"]))
        b = G.read_buses(run)
        @test issubset(Set(b.zone), Set(string.(collect("ABCDEFGHIJK"))))
        @test lookup(b, :bus_id, :load, 82) == 5.0 && lookup(b, :bus_id, :load, 81) == 0.0
        @test lookup(b, :bus_id, :pool, 38) == "C&E"
    end

    @testset "split by zone load places each zone at its largest-load bus" begin
        s = G.split_by_zone_load("C&E", make_buses())
        @test Dict(zip(s.zone, s.share)) == Dict("C" => 0.8, "E" => 0.2)
        @test Dict(zip(s.zone, s.bus_id)) == Dict("C" => 1, "E" => 3)
    end

    @testset "split by bus load spreads each zone over its buses" begin
        s = G.split_by_bus_load("C&E", make_buses())
        @test s.bus_id == [1, 2, 3] && s.share ≈ [0.6, 0.2, 0.2]          # zones C 0.8, E 0.2; C split 3:1
        k = G.split_by_bus_load("K", make_buses())
        @test k.bus_id == [4] && k.share == [1.0]                          # bus 5 has no load
        @test throws(() -> G.split_new("K", make_buses(), "largest"), ArgumentError, "within_zone")
    end

    @testset "storage keeps each technology and its duration" begin
        cap = capacity_table(("NY_Z_C&E_battery_moderate_0", "battery", 100.0, 400.0),
                             ("NY_Z_C&E_battery_8hour_moderate_0", "battery", 10.0, 80.0))
        s = G.storage(cap, make_buses())
        @test nrow(s) == 6 && sum(s.EndCap) ≈ 110.0
        by_bus = combine(groupby(s, :bus_id; sort=true), :EndCap => sum => :mw)
        @test by_bus.bus_id == [1, 2, 3] && by_bus.mw ≈ [66.0, 22.0, 22.0]
        @test all(in([4.0, 8.0]), round.(s.EndEnergyCap ./ s.EndCap; digits=6))
        @test allunique(s.Name)
        s = G.storage(cap, make_buses(); within_zone="anchor")
        @test nrow(s) == 4 && Set(s.bus_id) == Set([1, 3])
    end

    @testset "pumped hydro in a pool without a plant is an error" begin
        cap = capacity_table(("NY_Z_K_pumped_hydro_1", "pumped_hydro", 10.0, 100.0))
        @test throws(() -> G.pumped_hydro(cap, make_buses()), ArgumentError, "no pumped hydro plant")
    end

    @testset "nuclear retires oldest first and places new nuclear" begin
        cap = capacity_table(("NY_Z_C&E_nuclear_1", "nuclear", 500.0),
                             ("NY_Z_C&E_nuclear_nuclear_moderate_0", "nuclear", 1000.0),
                             ("NY_Z_K_nuclear_nuclear_moderate_0", "nuclear", 50.0))
        units, report = G.nuclear(cap, make_buses(); fleet=nuclear_fleet())
        @test lookup(report, :pool, :retired, "C&E") == "Old"
        new = units[startswith.(units.Name, "NewNuclear"), :]
        @test Dict(zip(new.zone, new.bus_id)) == Dict("C" => 1, "K" => 4)    # existing nuclear bus; else largest load
        @test new.Pmin == G.NEW_NUCLEAR_PMIN .* new.Pmax
        units, _ = G.nuclear(cap, make_buses(); fleet=nuclear_fleet(), new_bus=Dict("K" => 5))
        @test 5 in units.bus_id
        @test throws(() -> G.nuclear(cap, make_buses(); fleet=nuclear_fleet(), new_bus=Dict("K" => 1)),
                     ArgumentError, "not in pool")
        @test !("COST_1" in names(units))
        # each unit's COST_1 is that of the GenX resources it stands for, weighted by their EndCap
        cap2 = vcat(cap, capacity_table(("NY_Z_C&E_nuclear_2", "nuclear", 1500.0)))
        costs = Dict("NY_Z_C&E_nuclear_1" => 11.0, "NY_Z_C&E_nuclear_2" => 13.0,
                     "NY_Z_C&E_nuclear_nuclear_moderate_0" => 11.5, "NY_Z_K_nuclear_nuclear_moderate_0" => 12.0)
        units, _ = G.nuclear(cap2, make_buses(); fleet=nuclear_fleet(), costs)
        @test Dict(zip(units.Name, units.COST_1)) == Dict("Old" => 12.5, "Mid" => 12.5, "New" => 12.5,
                                                          "NewNuclear_1" => 11.5, "NewNuclear_4" => 12.0)
        delete!(costs, "NY_Z_K_nuclear_nuclear_moderate_0")
        @test throws(() -> G.nuclear(cap2, make_buses(); fleet=nuclear_fleet(), costs), ArgumentError,
                     "no cost for GenX resource NY_Z_K_nuclear_nuclear_moderate_0")
    end

    @testset "nuclear output floors: a region's rows weighted by capacity" begin
        @test G.nuclear_floors("NY", 3000.0).practice ≈ 0.6 && G.nuclear_floors("NY", 3000.0).engineering ≈ 0.5
        @test G.nuclear_floors("PJM_Rest", 0.0).practice ≈ 0.6                     # no nuclear: the row's floors
        ieso = G.nuclear_floors("IESO", 13203.91)                                  # Bruce at 0.6, the rest at 0.97
        @test ieso.practice ≈ (6300 * 0.6 + (13203.91 - 6300) * 0.97) / 13203.91 && ieso.engineering ≈ 0.6
        @test G.nuclear_floors("IESO", 5000.0).practice ≈ 0.6                     # less than Bruce: Bruce's floor
        @test throws(() -> G.nuclear_floors("HQ", 100.0), ArgumentError, "has no row for HQ")
        path = joinpath(scratch(), "floors.csv")
        CSV.write(path, DataFrame(region=["X", "X"], mw=[missing, missing], floor_practice=[0.5, 0.6],
                                  floor_engineering=[0.4, 0.5]))
        @test throws(() -> G.nuclear_floors("X", 100.0; path), ArgumentError, "more than one of X's rows has no mw")
    end

    @testset "new nuclear as units drawn from existing reactors" begin
        # With one reactor size, every draw is 1,000 MW: for 2,400 MW, the second draw brings the total closer (2,000)
        # and the third would not (3,000), so two units of 1,200 MW; for 2,600 MW, three units of 866.7 MW; for 300 MW,
        # the first draw, scaled to 300 MW
        one = DataFrame(plant=["A"], unit=["1"], mw=[1000.0])
        rng = G.NPRandom.default_rng(0)
        @test length(G.draw_units(2400, one.mw, rng)) == 2
        @test length(G.draw_units(2600, one.mw, rng)) == 3
        @test length(G.draw_units(300, one.mw, rng)) == 1
        cap = capacity_table(("NY_Z_C&E_nuclear_nuclear_moderate_0", "nuclear", 2400.0),
                             ("NY_Z_K_nuclear_nuclear_moderate_0", "nuclear", 300.0))
        units, _, drawn = G.nuclear(cap, make_buses(); fleet=nuclear_fleet(), unit_sizes=one)
        new = units[startswith.(units.Name, "NewNuclear"), :]
        @test new.Name == ["NewNuclear_1_1", "NewNuclear_1_2", "NewNuclear_4_1"]
        @test new.Pmax ≈ [1200, 1200, 300] && new.Pmin ≈ G.NEW_NUCLEAR_PMIN .* new.Pmax
        @test drawn.Name == new.Name && drawn.pool == ["C&E", "C&E", "K"] && drawn.Pmax ≈ new.Pmax
        @test drawn.plant == fill("A", 3) && drawn.unit_mw == fill(1000.0, 3)
        # A DataFrame's generator IDs may be numbers
        _, _, drawn = G.nuclear(cap, make_buses(); fleet=nuclear_fleet(),
                                unit_sizes=DataFrame(plant=["A"], unit=[1], mw=[1000.0]))
        @test drawn.unit == fill("1", 3)

        # The package's reactors: each pool's units add up to its new nuclear, all scaled alike from their reactors, and
        # a pool's units depend only on the seed, the pool and its new nuclear
        sizes = G.read_nuclear_unit_sizes(G.default_nuclear_unit_sizes())
        @test nrow(sizes) == 96 && minimum(sizes.mw) == 519 && maximum(sizes.mw) == 1401
        cap = capacity_table(("NY_Z_C&E_nuclear_nuclear_moderate_0", "nuclear", 3298.0),
                             ("NY_Z_K_nuclear_nuclear_moderate_0", "nuclear", 50.0))
        units, report, drawn = G.nuclear(cap, make_buses(); fleet=nuclear_fleet(), unit_sizes=sizes, seed=7)
        for (pool, mw) in ("C&E" => 3298.0, "K" => 50.0)
            d = drawn[drawn.pool .== pool, :]
            @test sum(d.Pmax) ≈ mw
            @test all(≈(mw / sum(d.unit_mw)), d.Pmax ./ d.unit_mw)
        end
        # The draws stop within half a reactor of the pool's new nuclear; K's 50 MW is below half of any reactor, so
        # its first draw is its only unit
        @test abs(sum(drawn.unit_mw[drawn.pool .== "C&E"]) - 3298) <= maximum(sizes.mw) / 2
        @test count(==("K"), drawn.pool) == 1
        @test Set(drawn.Name) == Set(units.Name[startswith.(units.Name, "NewNuclear")])
        alone, _, drawn_alone = G.nuclear(cap[1:1, :], make_buses(); fleet=nuclear_fleet(), unit_sizes=sizes, seed=7)
        @test drawn_alone == drawn[drawn.pool .== "C&E", :]
        _, _, again = G.nuclear(cap, make_buses(); fleet=nuclear_fleet(), unit_sizes=sizes, seed=7)
        @test again == drawn
        _, _, other = G.nuclear(cap, make_buses(); fleet=nuclear_fleet(), unit_sizes=sizes, seed=8)
        @test other.plant != drawn.plant
        # Without unit sizes, one unit per pool and no draws
        units, _, drawn = G.nuclear(cap, make_buses(); fleet=nuclear_fleet())
        @test units.Name[startswith.(units.Name, "NewNuclear")] == ["NewNuclear_1", "NewNuclear_4"] && nrow(drawn) == 0

        @test throws(() -> G.read_nuclear_unit_sizes(select(one, Not(:mw))), ArgumentError, "has no column mw")
        @test throws(() -> G.read_nuclear_unit_sizes(DataFrame(plant=["A"], unit=["1"], mw=[0.0])), ArgumentError,
                     "not positive")
        @test throws(() -> G.build_run("genx", scratch(), scratch(); nuclear_units="units"), ArgumentError,
                     "nuclear_units is \"pool\" or \"sampled\"")
    end

    @testset "build needs the GenX case for the nuclear costs" begin
        table = joinpath(scratch(), "mga.csv")
        CSV.write(table, DataFrame(Resource=["NY_Z_B_nuclear_1"], Zone=3, EndCap=500.0, var"case id"="MGA_1", Iter=1,
                                   MGA="Max"))
        @test throws(() -> G.build_run(table, scratch(), scratch(); iteration=1, mga="Max"), ArgumentError,
                     "the solution has nuclear: give the GenX case (--case, or genx_case)")
    end

    @testset "nuclear keeps a reactor when retiring it would leave the pool farther from GenX's capacity" begin
        # 600 MW of units (100, 200 and 300 MW, oldest first) against GenX's 450 MW: retiring Old leaves 50 MW to
        # retire, and retiring Mid or New would leave the pool 150 or 250 MW short, so both stay, 50 MW above GenX's
        cap = capacity_table(("NY_Z_C&E_nuclear_1", "nuclear", 450.0))
        _, report = G.nuclear(cap, make_buses(); fleet=nuclear_fleet())
        @test lookup(report, :pool, :retired, "C&E") == "Old" && lookup(report, :pool, :kept_mw, "C&E") == 500
        # against 400 MW, Mid is exactly twice the 100 MW left after Old and stays (a tie keeps the unit)
        _, report = G.nuclear(capacity_table(("NY_Z_C&E_nuclear_1", "nuclear", 400.0)), make_buses();
                              fleet=nuclear_fleet())
        @test lookup(report, :pool, :retired, "C&E") == "Old" && lookup(report, :pool, :kept_mw, "C&E") == 500
    end

    @testset "hydrogen is spread by bus load" begin
        cap = capacity_table(("NY_Z_C&E_hydrogen_hframe_cc_retrofitngcc_moderate_0", "hydrogen", 300.0))
        retired = gas_units()[[2, 3], :]                                      # cc2 at bus 3, st1 at bus 2
        u, report = G.hydrogen(cap, make_buses(), gas_units(), retired)
        @test u.bus_id == [1, 2, 3] && u.pmax ≈ [180.0, 60.0, 60.0]
        @test all(==(G.HYDROGEN_HEAT_RATE), u.hydrogen_heat_rate)
        @test report.sited_at[1] == "bus load; heat rate of retired gas units"
        u, _ = G.hydrogen(cap, make_buses(), gas_units(), retired; heat_rate="plant")
        @test u.hydrogen_heat_rate ≈ fill((100 * 8.0 + 50 * 10.0) / 150, 3)
    end

    @testset "hydrogen retrofits go to retired gas units with anchor" begin
        cap = capacity_table(("NY_Z_C&E_hydrogen_hframe_cc_retrofitngcc_moderate_0", "hydrogen", 300.0))
        retired = gas_units()[[2, 3], :]
        u, report = G.hydrogen(cap, make_buses(), gas_units(), retired; within_zone="anchor")
        @test u.bus_id == [2, 3] && u.pmax ≈ [100.0, 200.0]
        @test all(==(G.HYDROGEN_HEAT_RATE), u.hydrogen_heat_rate)
        @test report.sited_at[1] == "retired gas units"
        u, _ = G.hydrogen(cap, make_buses(), gas_units(), retired; heat_rate="plant", within_zone="anchor")
        @test Dict(zip(u.bus_id, u.hydrogen_heat_rate)) == Dict(2 => 10.0, 3 => 8.0)
    end

    @testset "new hydrogen samples gas units of its type with anchor" begin
        cap = capacity_table(("NY_Z_C&E_hydrogen_hframe_cc_moderate_0", "hydrogen", 150.0))
        u, report = G.hydrogen(cap, make_buses(), gas_units(), gas_units()[1:0, :]; seed=1, within_zone="anchor")
        @test Set(u.bus_id) == Set([1, 3])                                  # both CC units: 100 MW < 150 MW
        @test sum(u.pmax) ≈ 150.0
        @test report.sited_at[1] == "sampled gas units"
        one = capacity_table(("NY_Z_C&E_hydrogen_hframe_cc_moderate_0", "hydrogen", 50.0))
        u, report = G.hydrogen(one, make_buses(), gas_units(), gas_units()[1:0, :]; seed=1, within_zone="anchor")
        @test nrow(u) == 1 && report.plants[1] in ("cc1", "cc2")
    end

    @testset "hydro is scaled per pool" begin
        ref = DataFrame(plant=["p", "q"], latitude=0.0, longitude=0.0, zone=["C", "E"], bus_id=[1.0, 3.0],
                        Name=["h0", "h1"], Pmax=[30.0, 10.0], is_small=[false, true])
        cap = capacity_table(("NY_Z_C&E_conventional_hydroelectric_1", "hydro", 60.0),
                             ("NY_Z_C&E_small_hydroelectric_1", "hydro", 20.0))
        h = G.hydro(cap, ref)
        @test Dict(zip(h.Name, h.Pmax)) == Dict("h0" => 60.0, "h1" => 20.0)
        @test throws(() -> G.hydro(capacity_table(("NY_Z_K_small_hydroelectric_1", "hydro", 5.0)), ref),
                     ArgumentError, "no hydro plant")
    end

    @testset "CPAs: the matching iter, other states dropped, rescaled" begin
        cap = capacity_table(("NY_Z_C&E_utilitypv_class1_moderate_1", "solar_new", 100.0))
        c, it, dropped = G.read_cpas(cpa_file(), cap)
        @test it == 0 && nrow(dropped) == 0
        @test c.CPA_ID == [1, 2] && c.mw ≈ [75.0, 25.0]
    end

    @testset "wind and solar from CPAs and from the reference run" begin
        cap = capacity_table(("NY_Z_C&E_utilitypv_class1_moderate_1", "solar_new", 100.0),
                             ("NY_Z_C&E_solar_photovoltaic_1", "solar_existing", 40.0),
                             ("NY_Z_K_solar_photovoltaic_1", "solar_existing", 10.0))
        c, _, _ = G.read_cpas(cpa_file(), cap)
        ref = DataFrame(Name=["r1"], bus_id=[3], zone=["E"], latitude=44.0, longitude=-75.0, Pmax=[5.0])
        u = G.wind_solar(cap, make_buses(), G.SOLAR, ref, c)
        @test lookup(u, :Name, :Pmax, "utilitypv_class1_moderate_1_1") ≈ 75.0
        @test lookup(u, :Name, :Pmax, "utilitypv_class1_moderate_1_2") ≈ 25.0
        @test lookup(u, :Name, :source, "utilitypv_class1_moderate_1_1") == "cpa"
        @test lookup(u, :Name, :Pmax, "solar_photovoltaic_1_3") ≈ 40.0       # all at the reference run's bus
        @test lookup(u, :Name, :source, "solar_photovoltaic_1_3") == "reference"
        k = u[u.pool .== "K", :]
        @test Set(k.bus_id) == Set([4, 5]) && all(==("even"), k.source) && sum(k.Pmax) ≈ 10.0
    end

    @testset "offshore wind at lease sites, in proportion to their mw" begin
        sites = joinpath(scratch(), "offshore_sites.csv")
        write(sites, """
            site,project,lease,zone,poi,bus_id,mw,latitude,longitude,status
            near,Near,OCS-A 1,K,P1,4,300,40.5,-72.0,proposed
            far,Far,OCS-A 2,K,P2,5,100,40.9,-71.0,proposed
            """)
        off = G.read_offshore_sites(sites)
        @test off.pool == ["K", "K"]
        cap = capacity_table(("NY_Z_K_offshorewind_class3_moderate_fixed_1_1.0", "offshore_wind", 200.0),
                             ("NY_Z_K_landbasedwind_class4_moderate_1", "onshore_wind_new", 10.0))
        ref = DataFrame(Name=["w"], bus_id=[5], zone=["K"], latitude=40.9, longitude=-72.5, Pmax=[1.0])
        u = G.wind_solar(cap, make_buses(), G.WIND, ref; offshore=off)
        o = u[u.cls .== "offshore_wind", :]
        @test o.Name == ["offshorewind_class3_moderate_fixed_1_1.0_" * x for x in ("near", "far")]
        @test o.Pmax ≈ [150.0, 50.0] && o.bus_id == [4, 5] && all(==("lease"), o.source)
        @test (o.latitude, o.longitude) == ([40.5, 40.9], [-72.0, -71.0])     # the lease areas, not the buses
        # with one site in the pool, all of the pool's offshore wind goes there
        one = G.wind_solar(cap[1:1, :], make_buses(), G.WIND, ref; offshore=off[1:1, :])
        @test one.Name == ["offshorewind_class3_moderate_fixed_1_1.0_near"] && one.Pmax ≈ [200.0] && one.bus_id == [4]
        # onshore wind is still spread by the reference run's capacity
        @test only(u[u.cls .== "onshore_wind_new", :Name]) == "landbasedwind_class4_moderate_1_5"
        # without a sites table, offshore wind is spread like the other wind
        @test only(G.wind_solar(cap[1:1, :], make_buses(), G.WIND, ref).Name) ==
              "offshorewind_class3_moderate_fixed_1_1.0_5"
        # a pool with offshore wind and no lease site, and a site whose bus is outside the pool, are errors
        ce = capacity_table(("NY_Z_C&E_offshorewind_class3_moderate_fixed_1_1.0", "offshore_wind", 5.0))
        @test throws(() -> G.wind_solar(ce, make_buses(), G.WIND, ref; offshore=off), ArgumentError,
                     "no lease site is in that pool")
        bad = copy(off); bad.bus_id = [4, 1]
        @test throws(() -> G.wind_solar(cap, make_buses(), G.WIND, ref; offshore=bad), ArgumentError,
                     "bus 1 is not a bus of pool K")
    end

    @testset "the bundled lease sites sit at test_run's buses, in their zones" begin
        off = G.read_offshore_sites()
        buses = G.read_table(joinpath(DATA, "bus_config.csv"); types=Dict("zone" => String))
        zone = Dict(zip(buses.busIdx, strip.(String.(buses.zone))))
        @test all(b -> haskey(zone, b), off.bus_id)
        @test [zone[b] for b in off.bus_id] == String.(off.zone)
        @test Set(off.zone) == Set(["J", "K"])
        @test only(off[off.zone .== "J", :bus_id]) == 81                       # Empire Wind 1, at Gowanus
        @test all(>(0), off.mw)
        @test all(39.0 .< off.latitude .< 41.5) && all(-74.0 .< off.longitude .< -70.0)
    end

    @testset "biomass: one unit per zone at the neighbors' heat rate and cost" begin
        cap = capacity_table(("NY_Z_C&E_biomass_1", "biomass", 30.0), ("NY_Z_C&E_biomass_2", "biomass", 20.0),
                             ("NY_Z_K_biomass_1", "biomass", 10.0), ("NY_Z_K_batteries_1", "battery", 5.0, 20.0))
        u = G.biomass(cap, make_buses())
        @test names(u) == [G.ACORN_COLUMNS; "summer_mw"; "winter_mw"]
        # C and E have 80% and 20% of their pool's load; K's load is at bus 4
        @test Dict(zip(u.Name, u.Pmax)) == Dict("Biomass_1" => 40.0, "Biomass_3" => 10.0, "Biomass_4" => 10.0)
        @test Dict(zip(u.bus_id, u.zone)) == Dict(1 => "C", 3 => "E", 4 => "K")
        @test all(u.UnitType .== "Steam Turbine") && all(u.FuelType .== "Biomass") && all(u.Pmin .== 0)
        @test all(u.HeatRateLM_1 .== 13.5) && all(u.COST_1 .== 35.0)
        @test u.summer_mw ≈ u.Pmax .* G.summer_ratio("NY", "Steam Turbine") && u.winter_mw == u.Pmax
        none = G.biomass(cap[cap.cls .== "battery", :], make_buses())
        @test nrow(none) == 0 && names(none) == names(u)
    end

    @testset "the capacity check groups classes and notes the groups it does not write" begin
        cap = capacity_table(("NY_Z_K_distributed_generation_1", "distributed_generation", 10.0),
                             ("NY_Z_K_respv_class1_moderate_0", "rooftop_pv", 5.0),
                             ("NY_Z_K_biomass_1", "biomass", 3.0),
                             ("NY_Z_K_trans_light_duty_1", "flexible_demand", 4.0))
        written = DataFrame(pool=["K", "K"], group=["distributed_solar", "biomass"], mw=[15.0, 3.0])
        c = G.capacity_check(cap, written)
        @test lookup(c, :group, :difference_mw, "distributed_solar") == 0.0
        @test lookup(c, :group, :note, "distributed_solar") == ""
        @test lookup(c, :group, :difference_mw, "biomass") == 0.0
        @test lookup(c, :group, :note, "biomass") == ""
        @test lookup(c, :group, :note, "flexible_demand") == "ACORN can shift EV and heat-pump load instead"
    end
end
