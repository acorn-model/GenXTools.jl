# Design of the siting modules

Written before `buses`, `cpa`, `siting`, `build` and `series` existed. For each kind of resource it gives what
acorn-julia does (`runs/mod_RE_mod_elec_iter0/construct_inputs.ipynb` and `src/python/`), what ACORN.jl's `test_run`
contains, and the rule first proposed. Some of those proposals were replaced (storage and offshore wind, for instance).
The last seven sections record the decisions, a proposal for flexible demand, the rules added while implementing them,
and the port to Julia; the header comment of `src/siting.jl` states the rules as implemented. ACORN.jl was formerly
named sienna_ny, and the package was first written in Python. The sections written before the port keep the old names:
sienna_ny for ACORN.jl, and `siting.py` and `gas.py` for `src/siting.jl` and `src/gas.jl`.

Terms used below:
- A pool is named by its GenX zone and covers that zone's NYISO load zones: C&E covers C and E, G-I covers G, H and I,
  and each of the other six covers one NYISO zone.
- The least-cost case is Iter 0 (MGA = Results) of the inputs_p3 base study (`inputs_p3_base`), the solution in the
  case directory `genx_lc`.
- A CPA is a candidate project area in GenX's downscaling of new wind and solar; MGA is modeling to generate
  alternatives.

## Differences from acorn-julia

The package follows acorn-julia's coupling of GenX to ACORN
([acorn-julia](https://github.com/srikrishnan-lab/acorn-julia), `src/python/prepare_inputs.py` and
the `runs/*/construct_inputs.ipynb` notebooks), with these differences:
- every random step takes a seed;
- every GenX technology has a named class, and an unknown one is an error (acorn-julia's `resource_mapping` puts
  hydrogen, rooftop PV and three of GenX's five flexible-demand technologies in "other", and its notebook builds no
  inputs from these or from its water_heating and transportation classes). Here hydrogen gets units and rooftop PV
  counts as distributed solar;
- gas units are retired oldest first, by NYISO Gold Book in-service date, across each GenX zone (C&E and G-I as one
  pool each). acorn-julia retires the highest-cost units after splitting the combined zones by existing gas capacity;
  both are available (`--method highest_cost_first`, `--split-combined`);
- a gas unit is retired only if retiring it brings its pool's gas capacity closer to GenX's, so a pool keeps a large
  unit when retiring it would leave the pool further below GenX's capacity than keeping it leaves the pool above.
  acorn-julia retires units until the retired capacity covers the excess, so the last unit it retires can take the pool
  below GenX's capacity by up to that unit's size. Where GenX has more gas than a pool's units, units are drawn at
  random and a drawn unit is copied only if that brings the pool closer to GenX's capacity. acorn-julia copies drawn
  units until the shortfall is covered, so the last copy can take the pool above GenX's capacity by up to that unit's
  size;
- for new onshore wind and utility solar, each candidate project area (CPA) of a cluster that lies in New York
  becomes a site, and the cluster's New York CPAs are scaled to sum to its capacity; acorn-julia keeps only the first
  CPA of each utility solar cluster, so the whole cluster sits at one point, and builds no new onshore wind;
- the nearest bus is found by great-circle distance with latitude and longitude in the right order, and a pool with
  no bus is an error (acorn-julia uses Euclidean distance on longitude and latitude, and drops such sites silently);
- units sit at bus coordinates rather than at random points inside zone polygons (wind and solar placed from CPAs
  take the capacity-weighted centroid of their CPAs as coordinates for the weather series), so the package does not
  need geopandas or the NYISO zone shapefile;
- it reads a GenX case directory as well as the combined table of an MGA (modeling to generate alternatives) study.

## What ACORN reads

| File (`config/gen/`) | Columns ACORN uses | GenX class |
|---|---|---|
| `thermal_config.csv` | Name, bus_id, zone, FuelType, UnitType, Pmin, Pmax, maxRamp10, HeatRateLM_1, HeatRateLM_0, summer_mw, winter_mw | natural_gas (`gas.py`) |
| `nuclear_config.csv` | Name, bus_id, Pmin, Pmax, maxRamp10, COST_1, summer_mw, winter_mw | nuclear |
| `hydrogen_config.csv` | name, bus_id, zone, pmin, pmax, hydrogen_heat_rate, hydrogen_fuel_price, summer_mw, winter_mw | hydrogen |
| `rating_temperatures.csv` | region, summer_c, winter_c: the temperatures at which the ratings hold | |
| `pumped_config.csv` | name, bus_id, zone, power_mw, energy_mwh | pumped_hydro |
| `storage_config.csv` | Name, bus_id, zone, EndCap, EndEnergyCap (efficiency fixed at 0.92) | battery |
| `wind_config.csv`, `solar_upv_config.csv` | Name, bus_id, zone, Pmax (plus latitude, longitude for the series) | onshore_wind_*, offshore_wind, solar_* |
| `solar_dpv_config.csv` | Name, zone, Pmax (each unit's series, column Name of `solar_<year>.csv`, is subtracted from its zone's load) | distributed_generation, rooftop_pv |
| `hydro_config.csv` | Name, bus_id, zone, Pmax, is_small | hydro |

Wind, solar and hydro also need hourly series per unit (`wind_<year>.csv`, ...). Those come from weather, in a
separate repository still to be set up. The siting module will write the site list that repository reads: one row
per site with Name, class, NYISO zone, bus_id, latitude, longitude and Pmax (MW).

## Resources

**Storage (battery).** acorn-julia sends C&E at random to C or E and G-I to G. It places three random points inside
that NYISO zone's polygon, gives each a third of EndCap and EndEnergyCap, and assigns each to the nearest bus of any
type in the zone. test_run has 3 sites in each of A, B, C, E, F, J and K, and none in D or G. Proposed: each GenX
zone's battery capacity is split equally over a fixed number of sites placed at random, with a seed, across the
pool's NYISO zones. battery_moderate and battery_8hour_moderate stay separate units so that their duration survives.

**Hydrogen.** acorn-julia's `resource_mapping` puts hydrogen in "other", so it builds no hydrogen units. test_run has
one unit per NYISO zone at one bus (J at 81, K at 80), with a heat rate of 6.08 MMBtu/MWh and a fuel price of
$29.26/MMBtu, entered by hand. In the least-cost case all 10,870 MW of NY hydrogen is `retrofitngcc`, GenX's retrofit
of existing gas units (F 140, G-I 1,650, J 5,973, K 3,108 MW). Proposed: one unit per pool and technology. Retrofits
could sit at the buses of the gas units `gas.py` retires in the same pool, and new builds at a chosen bus per pool.
Heat rates and fuel prices would come from the GenX case's Thermal.csv and Fuels_data.csv.

**Pumped hydro.** acorn-julia drops it. test_run has A (bus 54, NIAGARA W, 240 MW) and F (bus 40, NEW SEATHED,
1,166.7 MW), each with 15.5 hours of energy, entered by hand; both equal the least-cost case. Proposed: GenX's EndCap
and EndEnergyCap per pool, at the bus of the existing plant in that pool (Lewiston in A, Blenheim-Gilboa in F), and an
error if GenX puts pumped hydro in a pool with no plant. ACORN's `bus_config.csv` has a bus 38 named GILBOA in
zone E, while the Gold Book lists Gilboa 1 to 4 in F; test_run uses bus 40.

**Nuclear.** acorn-julia keeps zone C's units by hand. test_run has Ginna, FitzPatrick and Nine Mile Point 1 and 2,
plus NewNuclear_G (bus 73, 3,104 MW) and NewNuclear_K (bus 80, 744 MW) with Pmin = 0.3 Pmax, from an undocumented
source. In the least-cost case GenX's existing nuclear (`nuclear_1`) equals the existing units: 581.3 MW in B (Ginna)
and 2,777 MW in C&E (FitzPatrick and Nine Mile Point 1 and 2). Proposed: existing nuclear matched to the existing
units by pool, as gas is, and new nuclear (`nuclear_nuclear_moderate`) as one unit per pool at a chosen bus, with
Pmin = 0.3 Pmax as in test_run.

**Distributed solar.** acorn-julia places `distributed_generation` at ten random points per zone. Its
`resource_mapping` puts rooftop PV (`respv`, `commpv`) in "other", so it is dropped; rooftop PV is 0 MW in the
least-cost case. test_run's distributed solar (8,971 MW) equals the least-cost case zone by zone. Proposed: both
classes, as sites spread over each pool.

**Utility solar and new onshore wind.** acorn-julia places existing capacity (`solar_photovoltaic`,
`onshore_wind_turbine`) at one random point per zone. New capacity comes from the CPA table: acorn-julia keeps CPAs in
New York (`state == 'New York'`), then only the first row of each cluster (`drop_duplicates(subset=['Resource',
'Zone'])`), so a whole cluster sits at one CPA. In the Mod_RE_Mod_Elec case that puts 5,523 MW of zone A utility PV at
one point. `iter == 1` is hard-coded, and acorn-julia has no step for new onshore wind. test_run's onshore wind exceeds
GenX's existing onshore wind in A, B, C&E, D, F and G-I, so it includes new wind, and acorn-julia's notebook did not
build it. test_run's utility solar equals the least-cost case in B, D, F, G-I and K, and its wind in B and F.

The CPA table repeats each cluster's EndCap on every one of its CPA rows, and `cpa_mw` gives each CPA's own capacity.
A cluster's CPA rows usually sum to about its EndCap: within 1% for 80% of the inputs_p3 clusters above 1 MW, but
more than 5% over for 13%, and up to 8.4 times for small clusters. In acorn-julia's Mod_RE_Mod_Elec table the zone A
cluster above has 5,532.7 MW of CPAs for 5,523.4 MW. The inputs_p3 base table holds every solution: its `iter` 0 is
the least-cost case, 1 to 30 are the Min solutions at Iter 1 to 30, and 31 to 60 the Max solutions at Iter 1 to 30
(iter = Iter + 30). This mapping comes from matching cluster EndCap between the two tables; we found no documentation
of it. Of the CPA rows on NY clusters, 10,765 of 60,616 lie in Pennsylvania, Massachusetts, Vermont or New Hampshire;
in the least-cost case they hold 6,376 of 31,878 MW of `cpa_mw`.

Proposed: one site per CPA, with Pmax = `cpa_mw` scaled so that the cluster sums to its EndCap. The sites at each bus
are then merged into one ACORN unit, whose coordinates for the weather series are the capacity-weighted centroid
of its sites. A GenX case directory without CPA output needs a fallback (see decisions).

**Offshore wind.** acorn-julia makes one point per GenX row: a random point in the zone, moved 10 to 40 km offshore
at a bearing of 125 to 145 degrees. Proposed: the same, unless a list of lease areas and their points of
interconnection is supplied, in which case each pool's capacity goes to the buses at those points.

**Large and small hydro.** acorn-julia uses GO-DEEEP's hydro plants and their weekly output (acorn-julia's
`data/hydro/godeeep-hydro/`), not GenX's hydro capacity. test_run's `hydro_config.csv` has one plant per GenX zone
whose Pmax equals GenX's conventional plus small hydro capacity in that zone in the least-cost case (A 2,436.0,
B 318.1, C&E 339.1, D 838.5, F 381.0, G-I 28.0 MW). Proposed: write `hydro_config.csv` from GenX's hydro capacity per
pool, as test_run's numbers suggest, keeping test_run's plants, buses and is_small flags (see decisions).

## Bus assignment

acorn-julia (`utils.py` `nearest_neighbor_lat_lon`) restricts candidates to buses in the site's zone. For wind and
utility solar (the default `PV_bus_only=True`) it also restricts them to PV buses (`BUS_TYPE == 2`); storage and
distributed solar use buses of any type. Within the zone it finds the nearest bus by Euclidean distance on
(longitude, latitude) in radians. Its other branch, unused by the notebook, uses scikit-learn's haversine metric but
passes (longitude, latitude), where scikit-learn expects (latitude, longitude). A site whose zone has no candidate bus
is skipped without a warning, so its capacity drops out.

Proposed: great-circle distance with the coordinates in the right order, candidates from ACORN's `bus_config.csv`
(busIdx, zone, xcoord, ycoord) within the site's NYISO zone, and an error when a zone has no candidate bus.

Random points inside zones need the NYISO load-zone polygons (acorn-julia's `NYISO_Load_Zone_Dissolved.shp`) and
geopandas. To avoid a geopandas dependency, sampling could instead draw from the bus coordinates of each zone, or the
polygons could be an optional extra.

## Decisions on siting

1. Units sit at bus coordinates, not at random points inside zone polygons.
2. Hydrogen goes to the locations of retired gas units, with either their heat rate or the value in sienna_ny's
   `FULL_SIMULATION.jl`. Where gas is not retired in a zone and GenX builds new hydrogen instead of retrofits, gas
   plants are sampled from the existing fleet for the plant parameters.
3. We have found that buses matter less than zones, since the interface limits are the main binding constraints.
4. Wind and solar clusters can be allocated in proportion to the resources at the zone's buses, or evenly over them;
   each CPA going to its nearest bus also works.
5. CPAs outside New York are dropped.
6. Rooftop PV counts as distributed solar.
7. Hydro is scaled to GenX's capacity per pool.
8. Luan Brito built test_run's GenX-derived configs; which GenX solution they came from is not known.
9. Pumped hydro in F stays at bus 40, as in test_run; which of F's buses it uses matters little.

## Decisions on heat rates, gas, biomass and flexible demand

1. Hydrogen units use a heat rate of 6.08 MMBtu/MWh, the value in `FULL_SIMULATION.jl`'s commented-out parameters
   and in test_run. The file's header comment gives 6.38 MMBtu/MWh for combined cycle.
2. Gas units stay retired whole, so a pool's gas capacity can differ from GenX's (least-cost case: F has 284 MW more
   than GenX, J 352 MW less, and B none of GenX's 16 MW). GenX does not compute capital costs for individual units,
   so the difference is accepted.
3. Biomass (171 MW in the least-cost case) is left out because it is small.
4. Flexible demand (1,219 MW in the least-cost case) will be a virtual battery (the proposal below, item 3), built on a
   later fork of sienna_ny, not this one. Update: ACORN.jl's `flexible_demand` option (v0.3.0) instead lets the model
   serve part of the EV and residential heat-pump load earlier or later, with NYSERDA's values for 2040 by default.
   GenX's flexible-demand capacity is therefore still not written.

## Decision on new generation within a zone

1. Hydrogen, or other new generation, is distributed within a zone in proportion to load. GenX says only which zone
   the capacity is in; test_run's placement of all of zone J's hydrogen (6,855 MW) at bus 81, where no plant stood
   historically, is arbitrary.

## Decisions on offshore wind and missing ties

1. Offshore wind takes its weather series from the lease areas of the projects whose points of interconnection are in
   zone J or K and that have a contract or are operating: Empire Wind 1 (point of interconnection in J), Sunrise Wind
   and South Fork Wind (in K). Each unit sits at the ACORN bus of its project's point of interconnection.
2. Only GenX's offshore wind capacities are used: GenX sets each pool's total, and the table of lease sites only says
   where it goes. So projects with canceled contracts or without an award are left out of the table.
3. The specific sites matter little: Kabir et al. (2024) found that the location of offshore wind had little effect on
   prices and load shedding, and tests in acorn-julia showed little sensitivity to the offshore sites'
   coordinates.

   Kabir, E., Srikrishnan, V., Liu, M. V., Steinschneider, S., & Anderson, C. L. (2024). Quantifying the impact of
   multi-scale climate variability on electricity prices in a renewable-dominated power grid. Renewable Energy.
   https://doi.org/10.1016/j.renene.2024.120013

4. GenX's network has no line for the Hudson Transmission Project (HTP) or the Linden VFT, both from PJM_East into J, or
   for the Ramapo tie from PJM into G-I. The GenX team said that the missing lines were not intended and are likely an
   artifact of the regional aggregation. ACORN's Sources for these ties take the ties' physical limits in every hour
   instead of GenX's flows: HTP 915 MW, from NYSERDA's expansion plan (NYISO's Technical Bulletin 223, recertified
   2026-09-08, gives 660 MW; GenX does not model HTP, so it has no option to expand it), Linden VFT 315 MW and Ramapo
   1,000 MW.

## Flexible demand (proposal; virtual battery chosen, for a later fork)

This proposal was not built; ACORN.jl's `flexible_demand` option took its place ("Decisions on heat rates, gas, biomass
and flexible demand", item 4).

In the least-cost case, New York's flexible demand is 1,200 MW of light-duty EV charging (`trans_light_duty_1`) and
19 MW of residential water heating (`res_water_heat_1`); the other three flexible-demand technologies (residential
and commercial space heating and cooling, commercial water heating) are zero. All of it is existing capacity that
GenX left unchanged (StartCap = EndCap).

1. Get GenX's flexible-demand inputs, which the local copies of the case lack: each resource's
   `Max_Flexible_Demand_Delay`, `Max_Flexible_Demand_Advance` and `Flexible_Demand_Energy_Eff`, and its hourly
   profile from `Generators_variability.csv`.
2. Check whether ACORN's load already includes this demand. GenX's flexible demand only moves demand between
   hours, so its baseline profile is part of `Demand_data.csv` (PowerGenome adds it to the regional load).
   ACORN's load includes `load_ev` (scaled by 0.2166 in test_run). If the scaled EV energy matches GenX's EV
   energy, ACORN already has this demand, and only its timing needs to become flexible.
3. PowerSimulations 0.33.5 has no formulation that shifts load in time: StaticPowerLoad is fixed, and
   PowerLoadInterruption and PowerLoadDispatch curtail load at a cost. Flexible demand could be represented in two
   ways:
   - A virtual battery per zone, written to `storage_config.csv` and sited as storage is. Its power is the flexible
     capacity, its energy that times the maximum delay, its efficiency GenX's, and its state of charge returns to the
     starting value at the end of each simulation step (each day's problem). This needs two changes to ACORN: a
     per-unit storage efficiency in place of the fixed 0.92, and an end-of-step energy target for these units only.
     The battery limits only the energy deferred at any time. It does not limit how long each MWh waits, or how much
     demand is deferred in an hour, which GenX caps at that hour's flexible demand (the profile in step 1).
   - A custom PowerSimulations formulation with GenX's flexible-demand constraints. It reproduces GenX's
     representation but needs a new device model in ACORN.
4. Run one year with flexible demand and the same year without it, and compare load shedding and hydrogen use.

## Rules added while implementing

- Wind and solar placed from CPAs keep the capacity-weighted centroid of their cluster's CPAs at each bus as coordinates
  for the weather series, instead of the bus's. This rule has not been reviewed.
- With CPA output, each CPA goes to its nearest bus in its pool. Clusters with no CPA in New York and existing wind and
  solar are spread in proportion to the reference run's capacity of that kind in the pool, or evenly where it has none.
  So is offshore wind under `--offshore-sites none` (GenX's CPA table has no offshore clusters), which leaves it at
  onshore bus coordinates. These rules have not been reviewed.
- Offshore wind ("Decisions on offshore wind and missing ties"): each GenX offshore wind cluster in a pool is split over
  the pool's rows of `src/data/offshore_sites.csv` in proportion to their `mw`, one unit per cluster and site, named
  `<technology>_<site>`. `src/data/README.md` gives the table's sources.
  - J has one site, Empire Wind 1 at bus 81, so all of J's offshore wind goes there: 6,048.7 MW in the least-cost case,
    where test_run has 3,024 MW at each of buses 81 and 82. Buses matter less than zones, because the interface limits
    are the main binding constraints ("Decisions on siting", item 3).
  - K's two sites, Sunrise Wind (924 MW) and South Fork Wind (132 MW), both go to bus 80, so the split by `mw`
    only decides how much of K's offshore wind takes each lease area's weather. The least-cost case has no offshore
    wind in K.
  - Points of interconnection go to buses by borough or county (Brooklyn 81, Suffolk 80), not to the nearest bus by
    `bus_config.csv`'s coordinates, which are approximate (the nearest bus to Gowanus by those coordinates is 82).
  - GenX offshore wind in a pool with no site is an error, as is a site whose bus is not one of the run's buses in
    the site's pool.
- Storage, distributed solar and hydrogen are spread over each pool's buses in proportion to their baseline load
  ("Decision on new generation within a zone"). This replaces the location in "Decisions on siting", item 2 (the
  retired gas units' buses), and the largest-load bus for storage and distributed solar; the matching to gas units in
  that item is kept for the heat rate. Each bus gets its baseline load's share of the pool's, which splits the capacity
  across the pool's NYISO zones by their load and, within each zone, across its buses by the buses' load. Buses with no
  baseline load get none. The decision names hydrogen and other new generation; storage and distributed solar get the
  same split, although all 8,971 MW of distributed solar in the least-cost case is existing capacity. New nuclear stays
  one plant per pool, at the bus given below, and wind and solar keep the rules above. Battery technologies stay
  separate units, so each keeps its duration.
- Each hydrogen technology in a pool is still matched to gas units, for the report and for `--hydrogen-heat-rate plant`.
  A retrofit is matched to the gas units gas.py retires in the pool. New hydrogen, and retrofits in a pool where no gas
  retires, are matched to gas units sampled from the existing fleet: first units of the technology's type (combined
  cycle, or combustion turbines and jet engines) in the pool, then any gas units in the pool, then units elsewhere in
  New York. New hydrogen is matched to sampled units in every pool, including pools where gas retires; item 2 of
  "Decisions on siting" sampled them only where no gas retires. Every hydrogen unit has a heat rate of 6.08 MMBtu/MWh,
  or, with `--hydrogen-heat-rate plant`, the capacity-weighted heat rate of the matched units. This rule has not been
  reviewed.
- Gas retirement: gas units are still retired whole and in order (oldest first by default), but a unit is retired only
  if retiring it brings its pool's gas capacity closer to GenX's; otherwise it stays, and the next unit is considered.
  gas.py retired units in order until the retired capacity covered the excess, so the last unit retired could take the
  pool below GenX's capacity by up to its size. In the least-cost case, J now keeps 3 MW more than GenX's 3,815 MW,
  where it had 352 MW less ("Decisions on heat rates, gas, biomass and flexible demand", item 2), and K 21 MW more,
  where it had 39 MW less.
- Gas duplication: where GenX has more gas than a pool's units, units are still drawn at random and copied whole, but a
  drawn unit is copied only if copying it brings the pool's gas capacity closer to GenX's, above or below; otherwise the
  next unit is drawn. gas.py copied drawn units until the shortfall was covered, so the last copy could take the pool
  above GenX's capacity by up to its size. In the least-cost case, F now has 41 MW more than GenX's 3,507 MW, where it
  had 284 MW more ("Decisions on heat rates, gas, biomass and flexible demand", item 2).
- Nuclear retirement: existing nuclear units are retired oldest first, by Gold Book
  in-service date, each only if retiring it brings the pool's nuclear closer to GenX's existing nuclear (the rule for
  gas), so a pool can keep a reactor and end above GenX's capacity, by at most half that reactor's size. siting.py
  retired units until the retired capacity covered the excess. GenX keeps all of New York's existing nuclear in the
  least-cost and MGA solutions of the base and policy studies, so the nuclear written for them is unchanged.
- `--within-zone anchor` instead puts storage and distributed solar at each zone's largest-load bus, and hydrogen at the
  buses of its matched gas units, in proportion to their capacity, or split by zone load where the units lie outside the
  pool. Under `--hydrogen-heat-rate plant`, each hydrogen unit then takes the heat rate of the matched units at its bus
  when they are in the pool, and of all the matched units otherwise. This option has not been reviewed.
- New nuclear goes to the bus of the pool's oldest kept nuclear unit, else the pool's largest-load bus;
  `--nuclear-bus POOL=BUS` chooses another. This rule has not been reviewed.
- New nuclear is one unit per pool by default, as siting.py wrote it, so the parity tests still compare it with the
  Python version's. `--nuclear-units sampled` instead splits it into units whose sizes are drawn from existing reactors
  (`docs/usage.md`, "New nuclear units"). This option has not been reviewed.
- Nuclear's cost (this replaces the last sentence of the neighbors' hydrogen item below, which kept nuclear's fixed
  cost): each nuclear unit, in New York and in the neighbor regions, takes GenX's cost: the fuel
  price, averaged over the hours of `Fuels_data.csv`, times the heat rate, plus variable O&M. The neighbors' nuclear
  units also take their GenX resource's heat rate. In Current_Policy_p3 that is about $11.04/MWh for existing nuclear
  and $11.43/MWh for new nuclear. ACORN had priced New York's nuclear at $1.10/MWh and neighbors.py the neighbors' at
  $9/MWh, neither with a source. Biomass keeps its fixed cost.
- Summer and winter ratings, for ACORN's option `thermal_ratings`: every thermal unit, in New York and in the neighbor
  regions, gets a winter rating (`winter_mw`) equal to its capacity. Its summer rating (`summer_mw`) is the winter
  rating times the ratio of summer to winter capacity of the region's existing generators of its type
  (`src/ratings.jl`, `seasonal_ratings.csv`).
  - We take a unit's capacity as its winter rating because the study's GenX inputs appear to use EIA's winter
    capacities. In the inputs_p3 base study, GenX's existing capacity of Long Island's gas steam units (2,359.8 MW) is
    the sum of their winter capacities on Form EIA-860; their summer capacities sum to 2,349.4 MW. New York's existing
    gas units take their `Pmax` from the fleet table, but `gas.jl` keeps units whose total matches GenX's capacity.
  - New units and Ontario's units aren't in EIA's data. We assume that their GenX capacity is a winter rating too. New
    units take the ratios of existing ones, and Ontario's units take New York's.
  - GenX counts the same capacity in summer, so a run with `thermal_ratings` has less thermal capacity in hot hours
    than GenX planned with.
- Nuclear output floors: New York's nuclear units and the neighbors' get `floor_practice`,
  taken from how nuclear stations are run, and `floor_engineering`, set by reactor design, each a fraction of available
  capacity; ACORN's `output_floor` key chooses one. New York does not get a floor of 1.0: as more wind and solar come
  on, its plants may be run differently. New York, ISO-NE and PJM take the practice floor of Bruce (0.6), the Ontario
  station that follows load, and as the engineering floor the European Utility Requirements' minimum for continuous
  operation (0.5). Ontario's other stations, Darlington and Pickering, run at full power as baseload (practice 0.97),
  and every CANDU unit has an engineering floor of 0.6, its poison-out limit. GenX lumps Ontario's 13,204 MW of nuclear
  into one resource, so IESO takes Bruce's 6,300 MW (as IESO's Supply Overview lists it) at 0.6 and the rest at 0.97, a
  practice floor of 0.79; new nuclear in Ontario is assumed to run as Darlington and Pickering do. The values and their
  sources are in `src/data/nuclear_output_floors.csv` and `src/data/README.md`.
- PJM ties ("Decisions on offshore wind and missing ties", item 4): the fixed limits are the columns `fixed_import_mw`
  and `fixed_export_mw` of `src/data/genx_tie_map.csv`, and `ties` holds each to the Source's static limit.
  `--fixed-cap` sets a Source's cap in both directions, in place of GenX's flows or the tie map's fixed limits.
  - The directions, to be confirmed: HTP carries imports only, as Technical Bulletin 223 says, and Linden VFT and Ramapo
    have the same limit in both directions. HTP and Linden VFT share ACORN's Source at bus 81, so it imports up to 1,230
    MW and exports up to 315 MW; Ramapo's Source, at bus 75, carries 1,000 MW each way.
  - GenX's two lines to PJM_Rest, from A (550 MW) and C&E (500 MW), stand for the western ties. ACORN has two western
    PJM Sources, both in zone C: bus 66 (WATERCURE, whose branch runs to Homer City; static limit 315 MW) and bus 67
    (WRHL, whose branch runs to East Towanda; static limit 660 MW). The two lines' summed flow is split between them in
    proportion to those static limits, so together they carry up to 975 MW of GenX's 1,050 MW. This replaces the Python
    version's split over three Sources, which gave Ramapo's 2,000/2,975 (67%) of that flow. `build --transmission`
    splits new capacity on these lines in the same shares (`src/data/genx_line_map.csv`).
  - In the least-cost case, GenX has 1,763 MW of line capacity between PJM and New York in each direction (550, 500 and
    660 MW, plus the 53 MW it builds from K to PJM_East). With these limits, ACORN's PJM Sources can import up to 3,865
    MW in an hour and export up to 2,950 MW (weather year 2012, with Neptune at its static 660 MW). So ACORN can import
    2,102 MW more from PJM than GenX planned with, all of it on the three ties that GenX's network lacks.
- GenX's calendar: GenX's hours are the 8,760 hours of 2012 from 1 January (EST), with 29
  February, so they end on 30 December. `ties` dates GenX's representative days from 1 January 2012 and counts the days
  between a GenX day and an ACORN day by month and day (29 February as 28 February). The Python version dated them on
  a 365-day year, a day late from March; the parity cases pass `--genx-first-day 2001-01-01` to keep its dates. For
  the least-cost case in 2012 weather, 13 of the 365 days then match another representative day.
- PJM_East and PJM_Rest: `neighbors` keeps GenX's two PJM zones apart, as the regions PJM_East
  (ACORN's buses 124 and 125) and PJM_Rest (132, 134 and 138), where it had summed them as PJM. Juniata (bus 132) has no
  tie to New York, so its tie-rating share of PJM_Rest's load and capacity is 0. The buses' shares of PJM_East's and
  PJM_Rest's load and capacity follow generation rather than tie ratings, so `neighbors` takes a table of shares
  (`--bus-shares`) for the regions it lists. The table is ny-energy-transition's `data/neighbors/pjm_bus_shares.csv`,
  from its `workflow/runs/pjm_bus_shares.jl`; with it, Juniata
  takes 0.248 of PJM_Rest's load and capacity. Both regions' gas units take the NG_A2E price, as PJM's did. GenX's line
  from PJM_East to PJM_Rest (9,980 MW existing) sets ACORN's interface between the two regions (`IF_14`, the six
  branches between their buses) to its existing plus new capacity; the least-cost solution and all 61 rows of
  inputs_p3's MGA expansion table build 798 MW, for 10,778 MW.
- Neighbors' hydrogen: the neighbor regions' hydrogen units are costed on New York's basis. They are priced as ACORN
  prices New York's, heat rate times hydrogen price with no variable O&M, but each takes its GenX resource's
  Heat_Rate_MMBTU_per_MWh (9.72 for hydrogen_fframe_ct and 6.08 for hydrogen_hframe_cc, retrofits included), where New
  York's units all take 6.08 ("Decisions on heat rates, gas, biomass and flexible demand", item 1). At the case's
  hydrogen price ($29.26/MMBtu in Current_Policy_p3) a combustion turbine costs $284.4/MWh and a combined cycle
  $177.9/MWh; neighbors.py had fixed $150 and $100 with heat rates of 9.7 and 6.4. Nuclear and biomass keep their fixed
  costs.
- Neighbors' load growth: `neighbors --growth` chooses how the neighbor regions' load grows
  from its 2019 level, through `monthly_factors.csv`. `ny`, the default, gives every region New York's monthly factors,
  as before. `efs` scales New York's growth in each component by the region's growth in an EFS scenario relative to
  New York's: factor_r(m) = 1 + (base - 1) g_other + res g_res R(m)/B(m) + com g_com C(m)/B(m), where base, res and com
  are New York's levels, R(m)/B(m) and C(m)/B(m) New York's monthly ResStock and ComStock load over its baseline, and
  g_c the region's increase in component c from 2018 to the model year, as a fraction of its 2018 total, over New
  York's. The scenario is study.toml's (High electrification, Moderate technology, 2040). Regions are whole states:
  ISONE is the six New England states, PJM_East New Jersey, Delaware and Maryland (EFS has no rows for the District of
  Columbia), PJM_Rest Pennsylvania, Ohio, West Virginia, Virginia and Illinois. IESO, outside EFS, keeps New York's
  factors. As in New York's factors, light-duty vehicles are left out; the neighbors' EV load can be added as a
  series of its own. With `efs` the file has a region column, which ACORN reads from
  v0.4.0 on.
- Neighbors' thermal units by fuel and unit type: the neighbors' thermal units can be merged
  into one representative unit per fuel and UnitType at each bus (`thermal = "type"`), for an approximate merit order
  and a smaller model; exact dispatch of the neighbors' fleets is not needed. Gas combined cycles and combustion
  turbines stay apart because they peak differently. Gas steam units, a small share of the gas fleet with the
  turbines' heat rate, count as combustion turbines (`MERGED_UNIT_TYPE`); the steam units of other fuels keep their
  UnitType. Pmax and the ramps are summed, and the heat rates and COST_1, the columns ACORN prices a unit by, are
  averaged weighted by Pmax. Each fuel has one fuel price column in a region, so the merged unit keeps it. For the
  least-cost solution, 98 units become 50; ISONE's gas combined cycles are 19,385 MW at 6.98 MMBtu/MWh and its
  turbines 1,532 MW at 10.5, and PJM_Rest's are 42,478 MW at 7.02 and 29,739 MW at 10.41. `units`, one unit per
  technology and bus, stays the default.
- Neighbors' storage by bus: the neighbors' storage units can be merged into one unit per bus
  (`storage = "bus"`), with the bus's summed power (EndCap) and energy (EndEnergyCap), so a bus's batteries and pumped
  storage become one unit whose duration is their energy over their power. ACORN builds every neighbor storage unit
  with New York's efficiency and costs, so no other parameter is merged. For the least-cost solution, 28 units become
  11. `units` stays the default.
- Neighbors' load from GenX's demand: `--growth genx` scales each region's network load
  (NYLoadModel.jl's `neighbor_load_<year>.csv`, which ACORN reads) to the GenX case's demand in the region's zone,
  month by month; other weather years keep the network's variation with temperature. factor_r(m) is GenX's demand in
  month m over the network load in 2012 weather, both summed over the same hours (`genx_factors`), so in 2012 weather
  the load equals GenX's demand in each month. New York's load is fitted to GenX's demand the same way, but over the
  year: its levels make its load in 2012 weather equal GenX's New York demand. Since GenX's demand is gross of
  distributed PV, New York's load and the neighbors' are both gross of it. With New York's factors, ACORN's IESO load
  in 2012 weather was 151.6 TWh, against the 219.0 TWh that IESO's GenX portfolio was built for, so in ACORN the
  portfolio had a large surplus and exported at its tie limits. GenX's demand is 1.45-1.85 times IESO's network load
  by month, 1.23-1.46 times ISONE's, 1.21-1.56 times PJM_East's and 1.13-1.27 times PJM_Rest's (Current_Policy_p3 and
  HighHydrogen_p3, whose demand is the same). GenX's demand includes the regions' EV charging, so the neighbors' EV
  load is not added on top.

  `genx_factors` takes row k of Demand_data.csv as the hour of row k of neighbor_load_2012.csv. GenX's hours are local
  standard time and its US zones' weekends fall on 2012's calendar (29 February kept). Computing the factors with
  GenX's hours dated by 2012's calendar in local time, instead of matched by row, would change a month's factor by
  1.5% at most in any region (0.4% on average). With each series' weekly pattern divided out, the daily means of
  GenX's demand on 2012's calendar correlate with the network's daily means in 2012 weather at 0.79 (ISONE), 0.81
  (PJM_East) and 0.88 (PJM_Rest), but at 0.44 for IESO. GenX's IESO demand (zone 13) has its weekends where a year
  starting on a Saturday (2011 or 2022) puts them, and its hour k correlates with ACORN's IESO series (UTC) at hour
  k + 5 at 0.64, against 0.11 at hour k. The factors still give ACORN's IESO load GenX's monthly energy, but GenX's
  IESO days do not correspond to 2012's.
- Additive growth: `--additive-growth` lists regions whose growth to GenX's demand is added
  to their network load as a constant MW in each month (`add_mw` in `monthly_factors.csv`, with a factor of 1) instead
  of scaling it. In 2012 weather the month's energy is the same either way, but the load's hourly variation stays as
  large as in the network load. Scaling IESO's network load by 1.45-1.85 to GenX's 219.0 TWh gave ACORN Ontario peaks
  of 41.2 GW in 1994 weather and 38.5 GW in 2012 weather. IESO's own forecast for 2040 has about the same energy,
  219.7 TWh, but a peak of 30.8 GW in normal weather (2026 Annual Planning Outlook, reference scenario, Figure 18).
  Its growth from 2027 averages 7.2 GW, from 6.5 GW in summer to 8.5 GW in January, and comes mostly from EVs, data
  centers and industry. In the APO's hourly forecast, the growth averaged over the year is largest overnight (about
  8.4 GW) and smallest at midday (about 6.4 GW), so a constant MW in each month understates it overnight and
  overstates it at midday. With the growth added, Ontario's peak is 34.7 GW in 2012 weather and 36.1 GW in 1994
  weather. The meta-repository sets it for IESO only.
- Restored retirements: GenX's IESO zone can retire gas but has no candidates for new
  capacity, so the least-cost solutions of the study's four policies retire 2.6 to 4.2 GW of Ontario's gas. IESO's
  2040 plan keeps 6.1 GW of existing gas under new contracts (2026 Annual Planning Outlook). `--restore-retired` gives
  back what GenX retired, so every solution has the same Ontario fleet. The meta-repository sets it for IESO only.
- Capacity requirement: IESO's total resource requirement for 2040 is 35,262 MW, a peak of
  30,825 MW plus a reserve margin of 14.4% for a loss of load expectation of 0.1 days a year, with resources counted at
  its capacity contribution factors (2026 Annual Planning Outlook). With the restored fleet and those factors, GenX's
  Ontario has 33,034 MW of credit in summer and 34,097 MW in winter, so `--firm` adds 2,380 MW of combustion turbines.
  A screen used two of the demonstration's nodes runs. In each hour in which a run shed load, the screen took
  Ontario's load with the growth added, subtracted the load the run served and any capacity added, and counted the
  rest as shed. With GenX's fleet, Ontario shed 396 GWh in 1994 weather; with the gas restored, 70 GWh; with the
  turbines added as well, 4 GWh over 9 hours. In 2012 weather it shed 39 GWh, and almost none with the gas restored.
  Gas is the default fuel because IESO's expansion planning excludes hydrogen-fired generation and takes new gas as a
  candidate. Hydrogen and rng (renewable natural gas) are options for testing how the turbines' fuel changes the CO2
  that New York's imports carry.

## Port to Julia

Every tool of the study is built in Julia, so the Python package `genx_tools` became the Julia package GenXTools. The
port had to write the same files as the Python version, byte for byte, for the genx_lc run and for the synthetic parity
cases in `test/parity/` (`docs/parity.md`); the checks ran on macOS on Apple silicon. Matching bytes rather than values
within a tolerance needed these choices:
- Random draws reproduce numpy's `default_rng(seed)` (`src/nprandom.jl`), not Julia's generators, so that with a given
  seed the Julia version retires, duplicates and samples the gas units the Python version did, and runs built before the
  port can be rebuilt.
- Sums follow numpy's pairwise order and pandas' order for sums by group: pandas 3.1.2 adds a group's first value to the
  pairwise sum of the rest when the rows are sorted by group and hold no NaN, and uses Kahan summation otherwise. The
  order can change the last bit, and the last bit can change a rounded figure in a written file. Other pandas versions
  may choose the algorithm differently, so a Python build with another pandas version can differ from these files in the
  last digits.
- Great-circle distances call the C library's `sin`, `cos` and `asin`, whose results numpy's match on macOS. There, for
  arguments in the range of the genx_lc distance computations, Julia's own `sin` and `cos` differ from them in the last
  bit for 3 to 4% of arguments, and `asin` for 0.8%.
- Floats are written in Python's shortest-repr notation (`1e-05`, `1e+16`), or with the fixed decimals (`%.1f`, `%.2f`,
  `%.4f`) that the Python version gave some files.

`docs/parity.md` lists the outputs that depart from the Python version on purpose.
