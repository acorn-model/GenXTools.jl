# A small synthetic GenX case, reference ACORN run and weather year, for the parity tests (docs/design/parity.md).
#
# Every value is an integer or a short decimal computed with integer arithmetic, so the files are the same bytes on
# every platform and Julia version. The Python package's outputs from these inputs are recorded in
# test/parity/python/; test_parity.jl writes the inputs again and checks that GenXTools writes the same outputs.

module Fixture

using Printf

const YEAR = 1983
const NY_ZONES = ["A", "B", "C", "D", "E", "F", "G", "H", "I", "J", "K"]
"""GenX zone numbers of the fixture: NENG_Rest, the eight NY zones, PJM_East, PJM_Rest, HQ and IESO."""
const GENX_ZONE = Dict("NENG_Rest" => 1, "NY_Z_A" => 2, "NY_Z_B" => 3, "NY_Z_C&E" => 4, "NY_Z_D" => 5, "NY_Z_F" => 6,
                       "NY_Z_G-I" => 7, "NY_Z_J" => 8, "NY_Z_K" => 9, "PJM_East" => 10, "PJM_Rest" => 11, "HQ" => 12,
                       "IESO" => 13)
"""GenX's 23 lines in the inputs_p3 network (name and capacity, MW)."""
const LINES = [("NENG_Rest_to_NY_Z_D", 0), ("NENG_Rest_to_NY_Z_F", 800), ("NENG_Rest_to_NY_Z_G-I", 600),
               ("NENG_Rest_to_NY_Z_K", 734), ("NY_Z_A_to_NY_Z_B", 1800), ("NY_Z_A_to_PJM_Rest", 550),
               ("NY_Z_B_to_NY_Z_C&E", 1050), ("NY_Z_C&E_to_NY_Z_D", 1375), ("NY_Z_C&E_to_NY_Z_F", 0),
               ("NY_Z_C&E_to_NY_Z_G-I", 1600), ("NY_Z_C&E_to_PJM_Rest", 500), ("NY_Z_F_to_NY_Z_G-I", 3475),
               ("NY_Z_G-I_to_NY_Z_J", 5400), ("NY_Z_G-I_to_NY_Z_K", 460), ("NY_Z_J_to_NY_Z_K", 800),
               ("NY_Z_K_to_PJM_East", 660), ("PJM_East_to_PJM_Rest", 9980), ("HQ_to_NENG_Rest", 1826),
               ("HQ_to_NY_Z_D", 1000), ("HQ_to_NY_Z_J", 1250), ("IESO_to_NY_Z_A", 1450), ("IESO_to_NY_Z_D", 300),
               ("IESO_to_HQ", 1930)]
"""Calendar days (0-based) that GenX's representative days copy."""
const REP_DAYS = [5, 35, 70, 100, 130, 160, 190, 220, 250, 280, 310, 340]
"""Baseline load of each NYISO zone (MW) and the GenX zone each belongs to."""
const ZONE_LOAD = Dict("A" => 1600, "B" => 1000, "C" => 1700, "D" => 600, "E" => 800, "F" => 1300, "G" => 1100,
                       "H" => 300, "I" => 600, "J" => 6000, "K" => 2400)
const ZONE_GENX = Dict("A" => 2, "B" => 3, "C" => 4, "E" => 4, "D" => 5, "F" => 6, "G" => 7, "H" => 7, "I" => 7,
                       "J" => 8, "K" => 9)
const DAILY = [-20, -25, -28, -30, -28, -20, -5, 10, 20, 25, 28, 30, 30, 28, 26, 25, 28, 32, 35, 30, 20, 10, 0, -10]

"""A deterministic integer in 0:(m - 1) from integer keys."""
function draw(m::Integer, keys::Integer...)
    h = 1469598103
    for k in keys
        h = mod(h * 1099511 + k * 2654435761 + 97, 2^40)
    end
    return mod(h ÷ 7, m)
end

"""The integer `k` written as a decimal with `d` digits after the point (dec(1234, 3) == "1.234")."""
function dec(k::Integer, d::Integer)
    s = lpad(string(abs(k)), d + 1, '0')
    return (k < 0 ? "-" : "") * s[1:(end - d)] * "." * s[(end - d + 1):end]
end

function write_rows(path::AbstractString, header, rows)
    mkpath(dirname(path))
    open(path, "w") do io
        println(io, join(header, ","))
        for r in rows
            println(io, join(r, ","))
        end
    end
end

const MONTH_DAYS = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
"""ACORN's hours: 2019 in UTC, as the series files write them."""
const HOURS = ["2019-$(lpad(m, 2, '0'))-$(lpad(d, 2, '0')) $(lpad(h, 2, '0')):00:00"
               for m in 1:12 for d in 1:MONTH_DAYS[m] for h in 0:23]

"""Seasonal load shape in percent: a summer peak around day 200 and a winter one around day 15."""
season(day) = max(0, 60 - abs(day - 200)) ÷ 2 + max(0, 40 - min(abs(day - 15), 365 - abs(day - 15))) ÷ 3

"""ACORN-side load of one NYISO zone and component in hour h (UTC), in kW (thousandths of MW)."""
function zone_load(z::AbstractString, component::Integer, h::Integer)
    day, hr = divrem(h, 24)
    noise = draw(60, component, findfirst(==(z), NY_ZONES), h)
    shape = 1000 + 10 * DAILY[mod(hr - 5, 24) + 1] + 5 * season(day) + noise
    return ZONE_LOAD[z] * shape ÷ (component == 1 ? 1 : 4)
end

"""GenX demand of one zone in hour h (local), MW."""
function genx_demand(zone::Integer, h::Integer)
    day, hr = divrem(h, 24)
    base = zone in 2:9 ? sum(ZONE_LOAD[z] for z in NY_ZONES if ZONE_GENX[z] == zone) : 3000 + 100 * zone
    return base * (1000 + 10 * DAILY[hr + 1] + 5 * season(day) + draw(40, 7, zone, h)) ÷ 1000
end

"""GenX's capacity rows: resource, GenX zone number, EndCap and EndEnergyCap (MW and MWh, in tenths)."""
const CAPACITY = [
    ("NENG_Rest_naturalgas_hframe_cc_moderate_0", 1, 9000, 0),
    ("NY_Z_A_natural_gas_fired_combined_cycle_1", 2, 1205, 0),
    ("NY_Z_C&E_natural_gas_fired_combined_cycle_1", 4, 15003, 0),
    ("NY_Z_D_natural_gas_fired_combined_cycle_1", 5, 50, 0),
    ("NY_Z_F_natural_gas_fired_combined_cycle_1", 6, 36000, 0),
    ("NY_Z_G-I_natural_gas_fired_combined_cycle_1", 7, 9001, 0),
    ("NY_Z_J_natural_gas_fired_combined_cycle_1", 8, 30007, 0),
    ("NY_Z_J_natural_gas_fired_combustion_turbine_1", 8, 4002, 0),
    ("NY_Z_K_natural_gas_fired_combined_cycle_1", 9, 10004, 0),
    ("NY_Z_A_conventional_hydroelectric_1", 2, 24001, 0),
    ("NY_Z_B_small_hydroelectric_1", 3, 3002, 0),
    ("NY_Z_C&E_conventional_hydroelectric_1", 4, 703, 0),
    ("NY_Z_C&E_small_hydroelectric_1", 4, 2504, 0),
    ("NY_Z_D_conventional_hydroelectric_1", 5, 8005, 0),
    ("NY_Z_F_conventional_hydroelectric_1", 6, 2806, 0),
    ("NY_Z_F_small_hydroelectric_1", 6, 1007, 0),
    ("NY_Z_B_nuclear_1", 3, 5813, 0),
    ("NY_Z_C&E_nuclear_1", 4, 20000, 0),
    ("NY_Z_F_nuclear_nuclear_moderate_0", 6, 300, 0),
    ("NY_Z_G-I_nuclear_nuclear_moderate_0", 7, 30001, 0),
    ("NY_Z_K_nuclear_nuclear_moderate_0", 9, 2502, 0),
    ("NY_Z_F_hydrogen_hframe_cc_retrofitngcc_moderate_0", 6, 1403, 0),
    ("NY_Z_G-I_hydrogen_fframe_ct_moderate_0", 7, 2004, 0),
    ("NY_Z_J_hydrogen_hframe_cc_retrofitngcc_moderate_0", 8, 60005, 0),
    ("NY_Z_K_hydrogen_hframe_cc_moderate_0", 9, 3006, 0),
    ("NY_Z_K_hydrogen_fframe_ct_retrofitngct_moderate_0", 9, 507, 0),
    ("NY_Z_A_hydroelectric_pumped_storage_1", 2, 2400, 28800),
    ("NY_Z_F_hydroelectric_pumped_storage_1", 6, 11671, 140052),
    ("NY_Z_A_battery_moderate_0", 2, 8591, 34364),
    ("NY_Z_B_battery_moderate_0", 3, 8642, 34568),
    ("NY_Z_C&E_battery_moderate_0", 4, 9113, 36452),
    ("NY_Z_C&E_battery_8hour_moderate_0", 4, 1004, 8032),
    ("NY_Z_D_battery_moderate_0", 5, 4005, 16020),
    ("NY_Z_F_battery_moderate_0", 6, 6026, 24104),
    ("NY_Z_G-I_battery_moderate_0", 7, 5997, 23988),
    ("NY_Z_J_battery_moderate_0", 8, 10298, 41192),
    ("NY_Z_K_battery_moderate_0", 9, 7359, 29436),
    ("NY_Z_A_onshore_wind_turbine_1", 2, 1361, 0),
    ("NY_Z_C&E_onshore_wind_turbine_1", 4, 10042, 0),
    ("NY_Z_D_onshore_wind_turbine_1", 5, 6783, 0),
    ("NY_Z_A_landbasedwind_class3_moderate_0_m_primefarmland_0", 2, 7714, 0),
    ("NY_Z_B_landbasedwind_class3_moderate_1_m_primefarmland_0", 3, 1285, 0),
    ("NY_Z_C&E_landbasedwind_class3_moderate_2_m_primefarmland_1", 4, 8456, 0),
    ("NY_Z_G-I_landbasedwind_class3_moderate_0_m_primefarmland_0", 7, 507, 0),
    ("NY_Z_J_offshorewind_class3_moderate_fixed_1_1.0", 8, 15238, 0),
    ("NY_Z_A_solar_photovoltaic_1", 2, 41, 0),
    ("NY_Z_C&E_solar_photovoltaic_1", 4, 432, 0),
    ("NY_Z_K_solar_photovoltaic_1", 9, 863, 0),
    ("NY_Z_A_utilitypv_class1_moderate_1_m_primefarmland_0", 2, 2454, 0),
    ("NY_Z_B_utilitypv_class1_moderate_2_m_primefarmland_1", 3, 16625, 0),
    ("NY_Z_F_utilitypv_class1_moderate_1_m_primefarmland_0", 6, 64076, 0),
    ("NY_Z_G-I_utilitypv_class1_moderate_3_m_primefarmland_1", 7, 4207, 0),
    ("NY_Z_A_distributed_generation_1", 2, 7208, 0),
    ("NY_Z_B_distributed_generation_1", 3, 9259, 0),
    ("NY_Z_C&E_distributed_generation_1", 4, 27230, 0),
    ("NY_Z_D_distributed_generation_1", 5, 2051, 0),
    ("NY_Z_F_distributed_generation_1", 6, 11932, 0),
    ("NY_Z_G-I_distributed_generation_1", 7, 12343, 0),
    ("NY_Z_J_distributed_generation_1", 8, 7614, 0),
    ("NY_Z_K_distributed_generation_1", 9, 12105, 0),
    ("NY_Z_J_respv_class1_moderate_0", 8, 1506, 0),
    ("NY_Z_A_biomass_1", 2, 233, 0),
    ("NY_Z_B_trans_light_duty_1", 3, 707, 0),
    ("NY_Z_K_naturalgas_fframe_ct_moderate_0", 9, 0, 0),
]

"""CPAs: GenX resource, CPA id, state, latitude and longitude (thousandths of a degree) and capacity (tenths of MW).
The G-I wind cluster's CPAs all lie outside New York and are dropped, so its capacity is spread over the pool's buses
in proportion to the reference run's capacity there."""
const CPAS = [
    ("NY_Z_A_landbasedwind_class3_moderate_0_m_primefarmland_0", 101, "New York", 42400, -78700, 3000),
    ("NY_Z_A_landbasedwind_class3_moderate_0_m_primefarmland_0", 102, "New York", 42900, -78300, 2500),
    ("NY_Z_A_landbasedwind_class3_moderate_0_m_primefarmland_0", 103, "Pennsylvania", 41900, -78500, 4000),
    ("NY_Z_B_landbasedwind_class3_moderate_1_m_primefarmland_0", 201, "New York", 42800, -77700, 1300),
    ("NY_Z_C&E_landbasedwind_class3_moderate_2_m_primefarmland_1", 301, "New York", 42950, -75200, 5000),
    ("NY_Z_C&E_landbasedwind_class3_moderate_2_m_primefarmland_1", 302, "New York", 44500, -75100, 2000),
    ("NY_Z_C&E_landbasedwind_class3_moderate_2_m_primefarmland_1", 303, "New York", 42200, -76600, 1500),
    ("NY_Z_G-I_landbasedwind_class3_moderate_0_m_primefarmland_0", 401, "New Jersey", 41000, -74500, 600),
    ("NY_Z_A_utilitypv_class1_moderate_1_m_primefarmland_0", 501, "New York", 43100, -78400, 2454),
    ("NY_Z_B_utilitypv_class1_moderate_2_m_primefarmland_1", 601, "New York", 43200, -77500, 9000),
    ("NY_Z_B_utilitypv_class1_moderate_2_m_primefarmland_1", 602, "New York", 42700, -78200, 7625),
    ("NY_Z_F_utilitypv_class1_moderate_1_m_primefarmland_0", 701, "New York", 42650, -74000, 30000),
    ("NY_Z_F_utilitypv_class1_moderate_1_m_primefarmland_0", 702, "New York", 43050, -73800, 20000),
    ("NY_Z_F_utilitypv_class1_moderate_1_m_primefarmland_0", 703, "Vermont", 43000, -73200, 14076),
    ("NY_Z_G-I_utilitypv_class1_moderate_3_m_primefarmland_1", 801, "New York", 41500, -73700, 4207),
    ("NY_Z_J_offshorewind_class3_moderate_fixed_1_1.0", 901, "New York", 40300, -73600, 15238),
]

"""Reference run units: name, bus, zone, latitude and longitude (thousandths of a degree) and Pmax (tenths of MW)."""
const REF_WIND = [("gen_w0", 55, "A", 42990, -78600, 1000), ("gen_w1", 52, "B", 43300, -77480, 600),
                  ("gen_w2", 43, "E", 42890, -75240, 1500), ("gen_w3", 48, "D", 44840, -74820, 3000),
                  ("gen_w4", 50, "C", 43300, -76330, 2000), ("gen_w5", 47, "E", 44650, -75210, 800)]
const REF_UPV = [("gen_u0", 54, "A", 43120, -78350, 500), ("gen_u1", 63, "C", 42420, -77820, 18615),
                 ("gen_u2", 42, "F", 42700, -73630, 10693), ("gen_u3", 79, "K", 40380, -73260, 400),
                 ("gen_u4", 53, "B", 42890, -77780, 700)]
const REF_DPV = [("gen_d0", 55, "A", 43000, -78590, 900), ("gen_d1", 50, "C", 43310, -76330, 1500),
                 ("gen_d2", 41, "F", 43090, -73780, 700), ("gen_d3", 82, "J", 40745, -73783, 3000),
                 ("gen_d4", 80, "K", 40850, -73145, 2000)]
const REF_HYDRO = [("Niagara", 43142, -79040, "A", 55, "hydro_00", 24360, "False"),
                   ("Rochester", 43176, -77628, "B", 53, "hydro_01", 3181, "True"),
                   ("Oswego", 43300, -76330, "C", 50, "hydro_02", 600, "False"),
                   ("Finger Lakes", 42420, -77820, "C", 63, "hydro_03", 2500, "True"),
                   ("St Lawrence", 44846, -74821, "D", 48, "hydro_04", 8000, "False"),
                   ("Hudson", 43086, -73780, "F", 41, "hydro_05", 2800, "False"),
                   ("Mohawk", 42702, -73628, "F", 42, "hydro_06", 1000, "True")]

"""Write the GenX case, the CPA table, an MGA table, fuel prices, a Gold Book text, the reference run and the weather
year's series under `root` (the test data directory `data` supplies the reference run's grid files)."""
function write_fixture(root::AbstractString, data::AbstractString)
    genx = joinpath(root, "genx")
    rows = [[r, z, dec(c, 1), dec(c, 1), "0.0", dec(c, 1), dec(e, 1), dec(e, 1)] for (r, z, c, e) in CAPACITY]
    total = sum(c for (_, _, c, _) in CAPACITY)
    push!(rows, ["Total", "n/a", dec(total, 1), dec(total, 1), "0.0", dec(total, 1), "0.0", "0.0"])
    write_rows(joinpath(genx, "results", "capacity.csv"),
               ["Resource", "Zone", "StartCap", "RetCap", "NewCap", "EndCap", "EndEnergyCap", "EndChargeCap"], rows)
    # an MGA table of two solutions, the second with every capacity 10% larger
    mga = [[r, z, dec(c * f ÷ 10, 1), dec(e * f ÷ 10, 1), case, it, kind]
           for (case, it, kind, f) in [("MGA_1", 2, "Min", 10), ("MGA_1", 2, "Max", 11)] for (r, z, c, e) in CAPACITY]
    write_rows(joinpath(root, "mga.csv"), ["Resource", "Zone", "EndCap", "EndEnergyCap", "case id", "Iter", "MGA"], mga)

    zones = sort(collect(values(GENX_ZONE)))
    net = []
    for (i, (name, cap)) in enumerate(LINES)
        o, d = split(name, "_to_")
        inc = [z == GENX_ZONE[o] ? 1 : z == GENX_ZONE[d] ? -1 : 0 for z in zones]
        push!(net, vcat([i <= 13 ? "z$i" : "", i], inc, [cap, name]))
    end
    write_rows(joinpath(genx, "system", "Network.csv"),
               vcat(["Network_zones", "Network_Lines"], ["z$z" for z in zones],
                    ["Line_Max_Flow_MW", "transmission_path_name"]), net)
    # the nuclear resources' fuel, heat rate and variable O&M, and the fuel's price, for nuclear_config.csv's COST_1
    write_rows(joinpath(genx, "resources", "Thermal.csv"),
               ["Resource", "Zone", "Fuel", "Heat_Rate_MMBTU_per_MWh", "Var_OM_Cost_per_MWh"],
               ([r, z, "middle_atlantic_uranium", "10.45", occursin("moderate", r) ? "2.86" : "2.47"]
                for (r, z, _, _) in CAPACITY if occursin("nuclear", r)))
    write_rows(joinpath(genx, "system", "Fuels_data.csv"), ["Time_Index", "middle_atlantic_uranium"],
               [[0, "0.0"], [1, "0.8"], [2, "0.84"]])
    write_rows(joinpath(genx, "system", "Demand_data.csv"), vcat(["Time_Index"], ["Demand_MW_z$z" for z in zones]),
               ([h + 1; [genx_demand(z, h) for z in zones]] for h in 0:8759))
    steps = [24 * d + hr for d in REP_DAYS for hr in 0:23]
    balance = [vcat(["BalanceComponent"], repeat(["Generation", "Demand"], length(zones))),
               vcat(["Zone"], repeat(zones; inner=2))]
    for (t, h) in enumerate(steps)
        push!(balance, vcat(["t$t"], vcat([[dec(10 * genx_demand(z, h) + draw(10, z, h), 1),
                                            dec(-10 * genx_demand(z, h), 1)] for z in zones]...)))
    end
    write_rows(joinpath(genx, "results", "power_balance.csv"), balance[1], balance[2:end])
    flows = [vcat(["t$t"], [dec((draw(2001, l, t) - 1000) * cap, 3) for (l, (_, cap)) in enumerate(LINES)])
             for t in eachindex(steps)]
    write_rows(joinpath(genx, "results", "flow.csv"), vcat(["Line"], string.(eachindex(LINES))), flows)

    cpa = []
    for it in 0:1, (i, (r, id, state, lat, lon, mw)) in enumerate(CPAS)
        endcap = only(c for (res, _, c, _) in CAPACITY if res == r) + (it == 0 ? 50 : 0)
        region = join(split(r, "_")[1:3], "_")
        push!(cpa, [i - 1, region, r, GENX_ZONE[region], dec(endcap, 1), it, id, dec(lat, 3), dec(lon, 3), state,
                    dec(mw, 1)])
    end
    write_rows(joinpath(root, "cpa.csv"), ["cluster", "region", "Resource", "Zone", "EndCap", "iter", "CPA_ID",
                                           "latitude", "longitude", "state", "cpa_mw"], cpa)

    write_rows(joinpath(root, "fuel_prices.csv"), ["TimeStamp", "NG_A2E", "NG_F2I", "NG_J", "NG_K", "FO2_UPNY"],
               ([string(lpad(m, 2, '0'), "/", lpad(d, 2, '0'), "/2019"), dec(30000 + draw(9000, w, 1), 4),
                 dec(35000 + draw(9000, w, 2), 4), dec(38000 + draw(9000, w, 3), 4), dec(40000 + draw(9000, w, 4), 4),
                 dec(177400, 4)]
                for (w, (m, d)) in enumerate([(m, d) for m in 1:12 for d in (1, 8, 15, 22)])))
    write_goldbook_text(joinpath(root, "goldbook.txt"))
    write_rows(joinpath(root, "pre_retire.csv"), ["PTID"], [[24138], [24260], [23774], [23514]])

    ref = joinpath(root, "reference")
    mkpath(joinpath(ref, "config", "grid"))
    for f in ("bus_config.csv", "external_interconnects.csv")
        cp(joinpath(data, f), joinpath(ref, "config", "grid", f); force=true)
    end
    bus_rows = split.(readlines(joinpath(data, "bus_config.csv"))[2:end], ",")
    buses = [(parse(Int, l[1]), String(l[end])) for l in bus_rows]
    ny = [(b, z) for (b, z) in buses if z in NY_ZONES]
    for (c, name) in enumerate(["baseline", "resstock", "comstock", "ev"])
        load = [(b, z, z == "E" && b == 47 ? 0 : 1000 + draw(5000, c, b)) for (b, z) in ny]
        totals = Dict(z => sum(l for (_, zz, l) in load if zz == z) for z in NY_ZONES)
        write_rows(joinpath(ref, "config", "load", "load_$(name)_config.csv"),
                   ["zone", "bus_id", c == 1 ? "load_MW" : "bus_load_MW", "total_zonal", "participation_factor",
                    "Name"],
                   ([z, b, l, totals[z], @sprintf("%.6f", l / totals[z]), "$(name)_$(lpad(i - 1, 2, '0'))"]
                    for (i, (b, z, l)) in enumerate(load)))
    end
    write(joinpath(ref, "simulation.json"),
          """{"sim_years": [$YEAR], "load_scaling": {"base": 1.0, "res": 0.076, "com": 0.1, "ev": 0.2166}}\n""")
    gen = joinpath(ref, "config", "gen")
    unit_header = ["Name", "bus_id", "zone", "latitude", "longitude", "Pmax"]
    for (file, units) in [("wind_config.csv", REF_WIND), ("solar_upv_config.csv", REF_UPV),
                          ("solar_dpv_config.csv", REF_DPV)]
        write_rows(joinpath(gen, file), unit_header,
                   ([n, b, z, dec(lat, 3), dec(lon, 3), dec(p, 1)] for (n, b, z, lat, lon, p) in units))
    end
    write_rows(joinpath(gen, "hydro_config.csv"),
               ["plant", "latitude", "longitude", "zone", "bus_id", "Name", "Pmax", "is_small"],
               ([p, dec(lat, 3), dec(lon, 3), z, "$b.0", n, dec(mw, 1), s]
                for (p, lat, lon, z, b, n, mw, s) in REF_HYDRO))

    series = joinpath(root, "series")
    for (c, name) in enumerate(["baseline", "resstock", "comstock", "ev"])
        write_rows(joinpath(series, "load_$(name)_$YEAR.csv"), vcat(["datetime"], NY_ZONES),
                   ([HOURS[h + 1]; [dec(zone_load(z, c, h), 3) for z in NY_ZONES]] for h in 0:8759))
    end
    sun(h) = 12 <= mod(h, 24) <= 22
    write_rows(joinpath(series, "wind_$YEAR.csv"), vcat(["datetime"], first.(REF_WIND)),
               ([HOURS[h + 1]; [dec(draw(1001, 1, u, h), 3) for u in eachindex(REF_WIND)]] for h in 0:8759))
    solar = vcat(first.(REF_UPV), first.(REF_DPV))
    write_rows(joinpath(series, "solar_$YEAR.csv"), vcat(["datetime"], solar),
               ([HOURS[h + 1]; [sun(h) ? dec(draw(1001, 2, u, h), 3) : "0.0" for u in eachindex(solar)]]
                for h in 0:8759))
    write_rows(joinpath(series, "hydro_$YEAR.csv"), vcat(["datetime"], [r[6] for r in REF_HYDRO]),
               ([HOURS[h + 1]; [dec(200 + draw(801, 3, u, h ÷ 24), 3) for u in eachindex(REF_HYDRO)]]
                for h in 0:8759))
    write(joinpath(series, ".hidden"), "not linked\n")
    return root
end

"""A few lines in the layout of `pdftotext -layout` output of the Gold Book's Table III-2, with lines that are not
units, a form feed between pages and a unit name with a non-ASCII character."""
function write_goldbook_text(path::AbstractString)
    lines = [
        "Table III-2 (cont'd)",
        "                                                                     Existing Generating Facilities",
        "    Owner / Operator                Station Unit             Zone  PTID   Town            Cnty  St  In-Service",
        "    Example Power LLC               Riverside 1               A   23512   Buffalo          029   36  1959-08-01   125.0",
        "    Example Power LLC               Riverside 2               A   23513   Buffalo          029   36  1968-03-15   130.0",
        "\fTable III-2 (cont'd)",
        "    Hudson Energy Corp.             Catskill GT  1            G     323   Catskill         039   36  2001-06-01    45.0",
        "    Ñandú Holdings                  Montaña CC                J  323650   Queens           081   36  2016-11-30   540.0",
        "    Not a unit row                  Missing date              K   24000   Hempstead        059   36   n/a",
    ]
    write(path, join(lines, "\n") * "\n")
end

end
