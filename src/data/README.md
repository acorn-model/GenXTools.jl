Reference data for the package's functions (files in `src/`).

- `existing_thermal_fleet.csv`: `Data/clcpa2040/config/thermal_config.csv` from NatLabRockies/nygrid2sienna (commit
  cbf9ca0; BSD 3-Clause, Copyright (c) 2025 Alliance for Sustainable Energy, LLC): the 227 existing NY thermal units
  with heat rates, ramps and buses of the reduced NYgrid network that ACORN uses. The heat-rate curves, capacities,
  minimum outputs and ramp limits of ten units are corrected (below). Used by `gas.jl`.
- `heat_rate_corrections.csv`: the ten units' divisors and capacities before and after (below), with the fuel,
  generation and hours behind the divisors of the eight combined cycles. The package does not read it; the tests check
  the fleet table against it.
- `retired_generators_2025.csv`: PTIDs nygrid2sienna marks unavailable in its 2040 cases (same source). Optional
  input to `gas --pre-retire`.
- `goldbook_2026_in_service.csv`: zone, PTID, station-unit name and in-service date of the 688 units read from Table
  III-2 (III-2a and III-2b) of NYISO's 2026 Load & Capacity Data report (Gold Book,
  https://www.nyiso.com/load-capacity-data-report-gold-book-), read from `pdftotext -layout` output by
  `goldbook.jl`. By default (`--method oldest_first`), `gas.jl` retires gas units in order of these dates.
- `goldbook_ptid_aliases.csv`: fleet PTIDs whose plants the 2026 Gold Book lists under other PTIDs (Independence,
  Bethlehem, Saranac and Lockport unit by unit; Fortistar and KIAC as behind-the-meter units), each mapped to the PTID
  of the plant's first unit (every unit of these plants has the same in-service date). With these, 107 of the 111 gas
  units in `existing_thermal_fleet.csv` have a date. The other four (Arthur Kill Cogen, Binghamton, Nassau Energy,
  Ravenswood 01) are not in Table III-2. All four are in `retired_generators_2025.csv`; the 2026 Gold Book lists
  Arthur Kill Cogen as deactivated on 2024-03-02, and Binghamton's fleet name records its retirement (1/9/18).
- `genx_tie_map.csv`: for `ties.jl`. For each ACORN interconnect Source, either the GenX external lines whose summed
  flow feeds it and the Source's share of that sum, or the Source's fixed import and export limits for every hour
  (`fixed_import_mw`, `fixed_export_mw`). Drafted for the least-cost solution of the inputs_p3 base study; check it
  before using another GenX network. GenX's two lines to PJM_Rest, from A and C&E, go to ACORN's two western PJM
  Sources, bus 66 (WATERCURE, whose branch runs to Homer City) and bus 67 (WRHL, whose branch runs to East Towanda, bus
  138 or `E TOMANO` in `bus_config.csv`), in proportion to their static limits (315 and 660 MW). The fixed limits are
  for the three PJM ties that GenX's network lacks (`docs/design.md`, "PJM ties"). HTP has 915 MW, from
  NYSERDA's expansion plan, for imports only; NYISO's Technical Bulletin 223 (recertified 2026-09-08) gives HTP 660 MW
  and says it carries imports only. Linden VFT has 315 MW and Ramapo (bus 75) 1,000 MW, each in both directions. HTP and
  Linden VFT share ACORN's Source at bus 81, which imports up to 1,230 MW and exports up to 315 MW.
- `genx_line_map.csv`: for each line of GenX's `Network.csv` in the inputs_p3 base study, the ACORN interfaces (by the
  `zones` labels of the interface tables) or interconnect Source that its new capacity widens, or `none` for a line
  ACORN doesn't model; for `transmission.jl`. A line has a row for each interface it crosses: the lines from C&E and F
  to G-I also cross UPNY-SENY (`E-G+F-G+ISONE-G`), and those from G-I and J to K cross ConEd-LIPA (`I-K+J-K`). GenX's
  line from ISO-NE to G-I would cross UPNY-SENY too, but it widens only ACORN's ISO-NE interconnect, which in ACORN
  connects at F as well as G; none of the least-cost or MGA solutions of the four inputs_p3 policies (244 in all) builds
  it. The PJM shares are `genx_tie_map.csv`'s. Two rows set a limit to GenX's existing plus new capacity (`how` =
  `total`): CHPE's interconnect and ACORN's interface between PJM_East and PJM_Rest. Check it before using another GenX
  network.
- `genx_interface_map.csv`: for `transmission.jl` with `interface_limits="genx"`, maps each of GenX's lines between New
  York's zones, and its line from PJM_East to PJM_Rest, to the ACORN interface (by its `zones` label) whose limits are
  set to the line's existing plus new capacity. GenX's lines from C&E to F and to G-I both map to `E-F+E-G`, which gets
  the sum of the two. Check it before using another GenX network.
- `interface_limits_rna2026.csv` (`"rna2026"`, the default of `transmission.jl`): NYISO's limits for 2030 to 2034 from
  its 2026 Reliability Needs Assessment
  (https://www.nyiso.com/documents/20142/59749217/2026-RNA-Appendices-Final.pdf/ba8f75b7-0fea-53ee-6308-27db5a1edad0):
  the table of transfer limits in the Appendices' Fig. 13 (page 38), and for the interfaces it leaves out, the topology
  for 2030 to 2036 in Fig. 15 (page 40). Where NYISO gives a summer and a winter limit, the table has the winter one.
  The limits are those of ACORN's `test_run` except interface 14 (between PJM_East and PJM_Rest), here at GenX's
  existing 9,980 MW; ACORN.jl's `docs/inputs.md` lists them by interface. They assume Propel NY, the Long Island public
  policy transmission project, in service. The columns are ACORN's (`index`, `rating_lb`, `rating_ub`, `zones`), and
  -9999 is unlimited.
- `interface_limits_rna2020.csv` (`"rna2020"`): NYISO's limits for 2024 to 2030 from its 2020 Reliability Needs
  Assessment, the topology in Fig. 46 (page 63)
  (https://www.nyiso.com/documents/20142/2248793/2020-RNAReport-Nov2020.pdf/64053a7b-194e-17b0-20fb-f2489dec330d),
  on the same interfaces, with interface 14 at 9,980 MW. That assessment gives summer limits only. ConEd-LIPA's 220 MW
  toward New York City holds with both Barrett steam units available (Appendices, Fig. 24, page 55). The limits include
  the AC Transmission projects from 2024. nygrid2sienna's 2030 table
  (`Data/clcpa2040/config/interfaceflow_limits_2030.csv`) has the same forward limits on its 12 interfaces but differs
  in four reverse ones: C to B (1,600 MW here, unlimited in nygrid2sienna's), E to D (1,600 and 1,100 MW), G to F
  (unlimited and 5,400 MW) and I to H (unlimited and 8,450 MW).
- `existing_nuclear.csv`: the four existing NY nuclear units (Ginna, FitzPatrick, Nine Mile Point 1 and 2) as
  ACORN's `runs/test_run/config/gen/nuclear_config.csv` has them (commit f1d2d07 of acorn-model/ACORN.jl),
  with each unit's PTID added from `goldbook_2026_in_service.csv`. `siting.jl` retires them oldest first, by their
  in-service dates in that file.
- `seasonal_ratings.csv`: the summed net summer and winter capacity (MW) of the thermal generators on Form EIA-860's
  Operable sheet for 2024, by region (balancing authority NYIS, ISNE or PJM) and unit type, with the number of
  generators (https://www.eia.gov/electricity/data/eia860/; public domain). ny-energy-transition's
  `workflow/ratings/seasonal_ratings.jl` writes it. `ratings.jl` gives each unit its summer rating from the ratio of
  the two.
- `rating_temperatures.csv`: the temperatures (°C) at which summer and winter ratings hold in New York's zones and the
  four neighbor regions: the mean temperature at the hour of the grid operator's summer and winter peaks, for the
  summers of 2021 to 2024 and the winters that start in those years. ny-energy-transition's
  `workflow/ratings/rating_temperatures.jl` writes it from hourly demand (EIA-930 for NYISO, ISO-NE and PJM; IESO's
  hourly demand reports for Ontario) and population-weighted temperatures from ERA5 (Copernicus Climate Change Service,
  CC BY 4.0, https://doi.org/10.24381/cds.adbb2d47; modified). `build` copies it to the run's config/gen/.
- `eia860_nuclear_units_2019.csv`: the 96 nuclear generators, one per reactor, that EIA's Form EIA-860 for 2019 lists as
  operating (`3_1_Generator_Y2019.xlsx`, sheet Operable, Technology "Nuclear", Status "OP";
  https://www.eia.gov/electricity/data/eia860/), with each reactor's plant, state, generator ID (`unit`), summer
  capacity (`mw`), winter capacity (`winter_mw`) and first year of operation (`operating_year`). EIA's data are in the
  public domain (https://www.eia.gov/about/copyrights_reuse.php). `siting.jl` draws the sizes of new nuclear units from
  `mw` with `build --nuclear-units sampled`. The table is the fleet at the end of 2019. As of December 2026, Indian
  Point 2 and 3 and Duane Arnold have shut down, Palisades has shut down and is being prepared to restart, and Vogtle 3
  and 4 have entered service. A table from a later EIA-860, with at least the columns `plant`, `unit` and `mw`, can be
  given with `--nuclear-unit-sizes`.
- `offshore_sites.csv`: one row for each offshore wind project whose point of interconnection (POI) is in zone J or K
  and that has a contract or is operating, for `siting.jl`. GenX's offshore wind capacity sets each pool's total (a pool
  is named by its GenX zone and covers that zone's NYISO load zones), and the table says where it goes: `build` splits
  each GenX offshore wind cluster over its pool's rows in proportion to `mw`, one unit per cluster and row, places those
  units at the row's `bus_id` and gives them the row's `latitude` and `longitude` for the weather series. Projects with
  canceled contracts or without an award are left out (`docs/design.md`, "Decisions on offshore wind and missing ties").
  Written for this package on 2026-12-14 from the sources below; the `source` column says which source gives each row's
  POI and `mw`.
  - `latitude`, `longitude`: the area-weighted centroid of the lease area, computed on a local equirectangular
    projection, from BOEM's Offshore Wind Lease Outlines layer
    (https://services7.arcgis.com/G5Ma95RzqJRPKsWL/ArcGIS/rest/services/Wind_Lease_Boundaries__BOEM_/FeatureServer/8,
    last edited 2025-08-05). Some leases also have small polygons for export-cable easements, so the centroid is of
    each lease's largest polygon. Lease OCS-A 0512 holds both Empire Wind 1 and Empire Wind 2, so Empire Wind 1's
    centroid is that of its phase 1 area in BOEM's Project Phase Areas layer
    (https://services7.arcgis.com/G5Ma95RzqJRPKsWL/arcgis/rest/services/Offshore_Wind_Proposed_Projects_Phase_Areas/FeatureServer/0,
    last edited 2024-12-05).
  - `poi`: BOEM's Proposed or Installed Cable Interconnections layer
    (https://services7.arcgis.com/G5Ma95RzqJRPKsWL/ArcGIS/rest/services/Offshore_Wind_-_Proposed_or_Installed_Cable_Interconnections/FeatureServer,
    last edited 2024-10-09): Gowanus for Empire Wind 1, Holbrook for Sunrise Wind and East Hampton for South Fork
    Wind.
  - `mw`: NYSERDA's awards of 2024-02-29 in its fourth solicitation, whose contracts were signed on 2024-06-04
    (Empire Wind 1, 810 MW; Sunrise Wind, 924 MW), and NYSERDA's announcement of 2024-03-14 that South Fork Wind's 12
    turbines (132 MW) were complete. LIPA buys South Fork Wind's power.
  - `status`: as of 2026-12-14. South Fork Wind has operated since March 2024. Sunrise Wind delivered its first power
    on 2026-12-10 and is expected to reach full operation in the second half of 2027 (Ørsted, reported by
    offshoreWIND.biz on 2026-12-11). Empire Wind 1 is under construction: a preliminary injunction of 2026-01-15
    stayed the Interior Department's suspension of 2025-12-22 (Equinor, 2026-01-15).
  - `bus_id`: the ACORN bus of the POI in the reduced NYgrid network (test_run's `bus_config.csv`). Zone J has two
    buses: 81 (GOETHALS, the 345 kV bus that the New Jersey ties feed) and 82 (AK-3, the J bus with a branch to Long
    Island's bus 79). Gowanus, in Brooklyn, goes to 81, because the Goethals-Gowanus 345 kV cables feed it; the
    buses' coordinates in `bus_config.csv` are approximate, and the nearest bus to Gowanus by them is 82. Zone K has
    two buses: 79 (RAV A-3, where the network's Neptune link ends) and 80 (NORTHPORT, where the network's combined
    Northport-Norwalk and Cross-Sound Cable link, `NPX1385CSC`, ends). Holbrook and East Hampton, both in Suffolk
    County, go to 80.

  BOEM's GIS data are works of the US federal government, in the public domain
  (https://www.boem.gov/renewable-energy/mapping-and-data/renewable-energy-gis-data). NYSERDA's site refused
  automated downloads on 2026-12-14, so NYSERDA's documents were read through search-engine summaries of them rather
  than in full; the summaries gave the figures above.
- `nuclear_output_floors.csv`: the output floors of each region's nuclear units, as fractions of available capacity, by
  group of reactors, for `build` (New York) and `neighbors` (`ISONE`, `PJM_East`, `PJM_Rest` and `IESO`), which write
  them as `floor_practice` and `floor_engineering` (`nuclear_floors` in `floors.jl`). `floor_practice` is taken from how
  nuclear stations are run, and `floor_engineering` is set by reactor design. A region's floor is the mean of its rows
  weighted by `mw`; the row without `mw` stands for the rest of the region's nuclear capacity in the GenX solution.
  Written for this package on 2026-12-16 (`docs/design.md`, "Nuclear output floors"); the `source` column abbreviates
  the sources below.
  - Light-water reactors (New York, ISO-NE and PJM): `floor_practice` 0.6 follows Bruce, Ontario's load-following
    station, whose units can cut output by up to 300 MW each by bypassing steam around the turbine while the reactor
    stays at full power (IAEA, Non-baseload Operation in Nuclear Power Plants: Load Following and Frequency Control
    Modes of Flexible Operation, Nuclear Energy Series NP-T-3.23, 2018, p. 140; IESO, 2015 Year-End Data).
    `floor_engineering` 0.5 is the bottom of the 50-100% range of rated power over which the European Utility
    Requirements ask a new light-water design to run continuously; a design may allow less, typically down to 20%
    (OECD-NEA, Technical and Economic Aspects of Load Following with Nuclear Power Plants, 2011, p. 17). The table
    applies it to the existing units of New York, ISO-NE and PJM as well as to new ones.
  - IESO: GenX has one nuclear resource for Ontario (IESO_Nuclear_1, 13,204 MW in the inputs_p3 base study), so the
    table gives Bruce its own row and the rest of the capacity another. Bruce has 6,300 MW (as IESO lists it in
    Transmission-Connected Generation, https://www.ieso.ca/Power-Data/Supply-Overview, read on 2026-12-16) and takes
    0.6, as above. The rest (Darlington, Pickering and any new nuclear, such as small modular reactors) takes 0.97:
    Ontario Power Generation's units are "designed to operate at full power as baseload" (OPG, 2025 Management's
    Discussion and Analysis, p. 7), and new nuclear is assumed to run as they do. `floor_engineering` is 0.6 for every
    Ontario unit, the CANDU poison-out limit: a CANDU unit's adjuster rods can offset the xenon that builds up after a
    cut from full power to about 60%, but not after a larger cut, and the unit then stops and cannot be restarted for up
    to 2 days (CNSC, Science and Reactor Fundamentals: Reactor Physics, 2003, p. 95; U.S.-Canada Power System Outage
    Task Force, Final Report on the August 14, 2003 Blackout in the United States and Canada, 2004, p. 123).

## Corrected heat rates and capacities

nygrid2sienna's heat-rate curves come from NYgrid, which fitted them, for 121 of the 227 units, to hourly heat input and
output in the emissions records of the Regional Greenhouse Gas Initiative (RGGI). For ten units those records give the
wrong output, so the curves and `Pmax`, the highest recorded output, are wrong too.

**Output of a steam turbine left out.** Eight combined cycles report the output of their combustion turbines but not all
the output of their steam turbine. Their net generation on Form EIA-923 is 1.2 to 1.5 times the recorded gross output.
Net output cannot be above gross, and at the other combined cycles it is mostly 0.90 to 0.99 times gross. Each curve is
divided by the ratio of its mean heat rate while the unit ran
(`HeatRateLM_1 + HeatRateLM_0 * record_hours / record_mwh`) to the plant's EIA-923 heat rate (total fuel over net
generation) in the same years. The ratio is rounded to two decimals. In the table, Pmax is in MW and the heat rates are
in MMBtu/MWh at the higher heating value.

| Unit | Zone | EIA plant | Pmax before | Pmax after | EIA-923 rate | Curve's mean before | Divisor | Rate at Pmax before | Rate at Pmax after |
|---|---|---|---|---|---|---|---|---|---|
| Bethlehem Energy Center | F | 2539 | 618 | 893.1 | 7.00 | 10.42 | 1.49 | 10.20 | 6.84 |
| Brooklyn Navy Yard | J | 54914 | 240 | 322 | 9.61 | 11.42 | 1.19 | 11.28 | 9.48 |
| Lockport | A | 54041 | 153 | 221.3 | 9.25 | 12.68 | 1.37 | 12.74 | 9.30 |
| Flynn | K | 7314 | 111 | 164 | 8.30 | 12.74 | 1.54 | 11.67 | 7.58 |
| Carr St.-E. Syr | C | 50978 | 82 | 122.6 | 8.71 | 12.31 | 1.41 | 11.48 | 8.14 |
| Fortistar - N.Tonawanda | A | 54131 | 51 | 65.7 | 8.61 | 12.09 | 1.40 | 11.14 | 7.96 |
| Batavia | B | 54593 | 43 | 66.2 | 9.56 | 12.50 | 1.31 | 11.73 | 8.96 |
| Sterling | E | 50744 | 43 | 64.2 | 9.70 | 11.61 | 1.20 | 11.06 | 9.22 |

At Carr Street, EIA-923 has 10% less fuel than the hourly records, and at Sterling 13% more. The divisors follow EIA-923
for both fuel and output. Net generation alone is 1.23 and 1.31 times the recorded gross output there.

**Output counted twice.** The records give Astoria 3 and 5 (zone J, listed with oil as the main fuel) twice their real
output: 756 and 776 MW at most, for units with winter capacities of 373 and 384 MW. With their output halved, the
plant's net generation is 0.92 times gross. Their curves are divided by 0.5, and their `Pmax` goes to 376 and 387 MW.
`gas.jl` retires every oil unit, so this changes no fleet.

**Capacity.** `Pmax` is the nameplate capacity on Form EIA-860 for 2019, summed over the plant's combined-cycle
generators (over the unit itself for Astoria 3 and 5). `ratings.jl` uses it as the winter rating. Nameplate is within 5%
of winter capacity at seven of the ten units, but 9% above it at Brooklyn Navy Yard, 12% at Batavia and 17% at Carr
Street. The original `Pmax` of other combined cycles is mostly close to nameplate: at the 24 plants with a fitted curve
it is 0.80 to 1.21 times nameplate, with a median of 0.99. The median ratio is also 0.99 to winter capacity, and 1.14 to
summer capacity. Summer capacity is well below nameplate at some of the corrected plants: 815 MW at Bethlehem and 250 MW
at Brooklyn Navy Yard. `Pmin` and the four ramp limits are multiplied by the same ratio as `Pmax`.

The rate at Pmax is `HeatRateLM_1 + HeatRateLM_0 / Pmax`, the rate at which ACORN's `full_load_dispatch` prices a unit.
The curves are scaled so that the heat rate at each fraction of `Pmax` is the original curve's rate divided by the
divisor. With `d` the divisor and `m` the new `Pmax` over the old, `HeatRateLM_1` and `HeatRateQM_1` are divided by `d`,
`HeatRateLM_0` and `HeatRateQM_0` are multiplied by `m / d`, and `HeatRateQM_2` is divided by `m * d`.

The combined cycles' corrected rates are net. The other fitted rates are gross: at seven other combined-cycle plants the
curves average 3 to 9% below the EIA-923 rate. All of a cogeneration plant's fuel counts toward its electricity, as in
the other units' curves.

Sources: annual fuel use and net generation from Form EIA-923, 2018 to 2021 (2018 to 2020 for Brooklyn Navy Yard), in
the U.S. Energy Information Administration's bulk electricity file (https://api.eia.gov/bulk/ELEC.zip, read on December
22, 2026; series `ELEC.PLANT.CONS_TOT_BTU.<plant>-ALL-ALL.A` and `ELEC.PLANT.GEN.<plant>-ALL-ALL.A`; public domain).
Capacities from Form EIA-860 for 2019 (`3_1_Generator_Y2019.xlsx`, sheet Operable;
https://www.eia.gov/electricity/data/eia860/; public domain). Hourly records from NYgrid's
`Data/thermalGenHourly_<year>.csv` (commit 47698b6), 2018 to 2021.

**Checked and left as they are.** The low `HeatRateLM_1` of Astoria CC 1 and 2 (5.1) and Astoria East Energy CC1 and CC2
(5.8 and 5.5) is the curve's slope, not a mean heat rate. Over the hours each unit ran, its curve averages 6.9 to 7.1.
The records average 6.8 to 7.2 gross, and the plants' EIA-923 rates are 7.55 and 7.30 net. Nassau Energy (K, 53 MW) and
KIAC JFK (J, 120 MW) also have net generation above the recorded gross output, by 12 and 3%, but their curves' mean
heat rates differ from their EIA-923 rates by only 2 and 7%.
