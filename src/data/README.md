Reference data for the package's functions (files in `src/`).

- `existing_thermal_fleet.csv`: `Data/clcpa2040/config/thermal_config.csv` from NatLabRockies/nygrid2sienna (commit
  cbf9ca0; BSD 3-Clause, Copyright (c) 2025 Alliance for Sustainable Energy, LLC): the 227 existing NY thermal units
  with heat rates, ramps and buses of the reduced NYgrid network that ACORN uses. Used by `gas.jl`.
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
- `genx_line_map.csv`: for each line of GenX's `Network.csv` in the inputs_p3 base study, the ACORN interface (by
  the `zones` label of nygrid2sienna's table) or interconnect Source that its new capacity widens, or `none` for a line
  ACORN doesn't model; for `transmission.jl`. The PJM shares are `genx_tie_map.csv`'s. Two rows set a limit to GenX's
  existing plus new capacity (`how` = `total`): CHPE's interconnect and ACORN's interface between PJM_East and
  PJM_Rest. Check it before using another GenX network.
- `genx_interface_map.csv`: for `transmission.jl` with `interfaces="genx"`, maps each of GenX's lines between New
  York's zones, and its line from PJM_East to PJM_Rest, to the ACORN interface (by its `zones` label) whose limits are
  set to the line's existing plus new capacity. GenX's lines from C&E to F and to G-I both map to `E-F+E-G`, which gets
  the sum of the two. Check it before using another GenX network.
- `interface_limits_2030.csv`: `Data/clcpa2040/config/interfaceflow_limits_2030.csv` from nygrid2sienna (same
  source and license as `existing_thermal_fleet.csv`), interfaces 1 to 12, in ACORN's columns (`index`, `rating_lb`,
  `rating_ub`, `zones`), with ACORN's interfaces 13 (its K-J branch, ±175 MW) and 14 (between PJM_East and PJM_Rest,
  at GenX's existing 9,980 MW) added. nygrid2sienna leaves flow from B to A and from C to B unlimited; the table gives
  them NYISO's limits for 2030 to 2036, as ACORN's `test_run` does: 2,050 MW from B to A and 2,900 MW from C to B
  (NYISO, 2026 Reliability Needs Assessment, Appendices, Fig. 15; 2,900 MW is the winter limit, 2,550 MW the summer
  one). `transmission.jl` adds GenX's builds to these limits.
- `existing_nuclear.csv`: the four existing NY nuclear units (Ginna, FitzPatrick, Nine Mile Point 1 and 2) as
  ACORN's `runs/test_run/config/gen/nuclear_config.csv` has them (commit f1d2d07 of acorn-model/ACORN.jl),
  with each unit's PTID added from `goldbook_2026_in_service.csv`. `siting.jl` retires them oldest first, by their
  in-service dates in that file.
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
