# Summer and winter ratings (src/ratings.jl): the ratios, the regions and types that take another's, and the tables that
# carry the ratings.

@testset "ratings" begin
    table = CSV.read(G.default_seasonal_ratings(), DataFrame)
    mw(region, type) = only(eachrow(table[(table.region .== region) .& (table.unit_type .== type), :]))
    @testset "summer_ratio" begin
        cc = mw("NY", "Combined Cycle")
        @test G.summer_ratio("NY", "Combined Cycle") == cc.summer_mw / cc.winter_mw
        @test 0.85 < G.summer_ratio("NY", "Combined Cycle") < 0.9
        @test G.summer_ratio("NY", "Combined Cycle CCS") == G.summer_ratio("NY", "Combined Cycle")
        @test G.summer_ratio("NY", "Jet Engine") == G.summer_ratio("NY", "Combustion Turbine")
        @test G.summer_ratio("PJM_East", "Nuclear") == G.summer_ratio("PJM_Rest", "Nuclear") ==
              mw("PJM", "Nuclear").summer_mw / mw("PJM", "Nuclear").winter_mw
        @test G.summer_ratio("IESO", "Combustion Turbine") == G.summer_ratio("NY", "Combustion Turbine")
        # every region and type that the package builds has a ratio, and none is above 1
        types = [unique(CSV.read(joinpath(G.DATA, "existing_thermal_fleet.csv"), DataFrame).UnitType);
                 [t[2][1] for t in G.NEIGHBOR_THERMAL]]
        @test all(0.8 < G.summer_ratio(r, t) <= 1 for r in keys(G.RATING_REGION), t in types)
        @test throws(() -> G.summer_ratio("NY", "Fuel Cell"), ArgumentError, "type Fuel Cell")
        @test throws(() -> G.summer_ratio("HQ", "Nuclear"), ArgumentError, "region HQ")
    end
    @testset "hydrogen" begin
        @test G.hydrogen_unit_type("hydrogen_fframe_ct_retrofitngct_moderate_0") == "Combustion Turbine"
        @test G.hydrogen_unit_type("hydrogen_hframe_cc_retrofitngcc_moderate_0") == "Combined Cycle"
        # two technologies at one bus: the unit's summer rating is the sum of theirs
        cap = capacity_table(("NY_Z_K_hydrogen_fframe_ct_moderate_0", "hydrogen", 100.0),
                             ("NY_Z_K_hydrogen_hframe_cc_moderate_0", "hydrogen", 300.0))
        units, _ = G.hydrogen(cap, make_buses(), gas_units(), gas_units()[1:0, :])
        u = only(eachrow(units))
        @test u.pmax ≈ u.winter_mw ≈ 400
        @test u.summer_mw ≈ 100 * G.summer_ratio("NY", "Combustion Turbine") +
                            300 * G.summer_ratio("NY", "Combined Cycle")
        @test names(units)[(end - 1):end] == ["summer_mw", "winter_mw"] && !("summer_ratio" in names(units))
        none, _ = G.hydrogen(cap[1:0, :], make_buses(), gas_units(), gas_units()[1:0, :])
        @test names(none) == names(units)
    end
    @testset "neighbors" begin
        row(name, unit, fuel, P) = G.thermal_row(name, "ISONE", "ISONE", 21, 42.0, -72.0, unit, fuel, P, 10.0, 0.0,
                                                 "NG_K")
        units = DataFrame([row("st", "Steam Turbine", "Natural Gas", 100.0),
                           row("ct", "Combustion Turbine", "Natural Gas", 200.0)])
        @test units.winter_mw == units.Pmax == [100.0, 200.0]
        # merged gas steam units keep their own summer rating
        m = only(eachrow(G.merge_thermal(units)))
        @test m.UnitType == "Combustion Turbine" && m.winter_mw == m.Pmax == 300
        @test m.summer_mw ≈ 100 * G.summer_ratio("ISONE", "Steam Turbine") +
                            200 * G.summer_ratio("ISONE", "Combustion Turbine")
    end
    @testset "rating temperatures" begin
        t = CSV.read(G.default_rating_temperatures(), DataFrame)
        @test Set(t.region) == Set([string.('A':'K'); first.(G.NEIGHBOR_BUSES)]) && allunique(t.region)
        @test all(25 .< t.summer_c .< 36) && all(-20 .< t.winter_c .< 0)
    end
end
