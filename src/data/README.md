# Reference tables

The package's functions read these tables, unless you give your own ([Inputs](../../docs/inputs.md)). Each section says
what a table holds, how the package uses it and where its numbers come from.

## Existing generators

**`existing_thermal_fleet.csv`** has New York's 227 existing thermal units, with their heat rates, ramp limits and
capacities. `gas.jl` keeps, retires and copies its gas units.

- Source: `Data/clcpa2040/config/thermal_config.csv` of
  [nygrid2sienna](https://github.com/NatLabRockies/nygrid2sienna) (commit cbf9ca0). BSD 3-Clause, Copyright (c) 2025
  Alliance for Sustainable Energy, LLC.
- Ten units are corrected: their heat-rate curves, capacities, minimum outputs and ramp limits
  ([Corrected heat rates](../../docs/design/heat-rates.md)).

**`heat_rate_corrections.csv`** has the divisor of each corrected unit's curve and its capacity before and after. For
the eight combined cycles it also has the fuel, generation and hours behind the divisor. Only the tests read it, to
check the fleet table.

**`retired_generators_2025.csv`** has the PTIDs (NYISO's unit numbers) of 52 units that nygrid2sienna marks as
unavailable in its 2040 cases. `gas --pre-retire` can read it.

**`existing_nuclear.csv`** has New York's four existing nuclear units: Ginna, FitzPatrick, and Nine Mile Point 1 and 2.

- Source: `runs/test_run/config/gen/nuclear_config.csv` of ACORN.jl (commit f1d2d07), with each unit's PTID added.
- `siting.jl` retires them oldest first, by their dates in `goldbook_2026_in_service.csv`.

## In-service dates

**`goldbook_2026_in_service.csv`** has the zone, PTID, name and in-service date of 688 units. By default, `gas.jl`
retires gas units in the order of these dates.

- Source: Tables III-2a and III-2b of NYISO's
  [2026 Load & Capacity Data report](https://www.nyiso.com/load-capacity-data-report-gold-book-), the Gold Book.
  `goldbook.jl` read them from the output of `pdftotext -layout`.

**`goldbook_ptid_aliases.csv`** is for seven fleet units whose plants the Gold Book lists under other PTIDs. It maps
each to the PTID of the plant's first unit. Every unit of these plants has the same date.

With these, 107 of the 111 gas units have a date. The other four are Arthur Kill Cogen, Binghamton, Nassau Energy and
Ravenswood 01. They are not in Table III-2, and all four are in `retired_generators_2025.csv`.

## GenX's lines

These three maps were made for one GenX network. Check them before you use another.

**`genx_tie_map.csv`** says where `ties.jl` takes the hourly limits of each of ACORN's ties from. A tie has either the
names of GenX's lines and the tie's share of their summed flow, or one import and one export limit for every hour
(`fixed_import_mw` and `fixed_export_mw`).

- GenX's two lines to `PJM_Rest`, from A and C&E, go to ACORN's two western PJM ties in proportion to the ties' limits:
  315 MW at bus 66, whose branch runs to Homer City, and 660 MW at bus 67, whose branch runs to East Towanda.
- Three PJM ties that GenX's network lacks have fixed limits. [Ties that GenX leaves
  out](../../docs/design/transmission.md#ties-that-genx-leaves-out) gives their sources.
- Hydro-Québec's ties to New England and Ontario, which don't end in New York, also have fixed limits. [The design
  note](../../docs/design/transmission.md#hydro-québecs-ties-to-new-england-and-ontario) gives them.

**`genx_line_map.csv`** says which of ACORN's limits each GenX line's new capacity changes, for `transmission.jl`. The
limit is that of an interface, named by its `zones`, or of a tie. A line that ACORN doesn't model has `none`.

- A line has a row for each interface it crosses. The lines from C&E and F to G-I also cross UPNY-SENY
  (`E-G+F-G+ISONE-G`), and those from G-I and J to K cross ConEd-LIPA (`I-K+J-K`).
- GenX's line from ISO-NE to G-I would cross UPNY-SENY too. It changes only the limits of ACORN's ISO-NE tie, which
  connects at F as well as G.
- The shares of the PJM lines are those of `genx_tie_map.csv`.
- With `how` = `add`, the line's new capacity is added to the limit. With `total`, the limit is set to GenX's existing
  plus new capacity. Two rows have `total`: the tie from Hydro-Québec to New York City (the Champlain Hudson Power
  Express, CHPE), and the interface between `PJM_East` and `PJM_Rest`.

**`genx_interface_map.csv`** is for `--interface-limits genx`. It maps GenX's lines between New York's zones, and its
line from `PJM_East` to `PJM_Rest`, to the interfaces that take their capacity as limits. GenX's lines from C&E to F and
to G-I both map to `E-F+E-G`, which gets their sum.

## Interface limits

Both tables have ACORN's columns: `index`, `rating_lb`, `rating_ub` and `zones`. A limit of -9999 or 9999 stands for no
limit. Interface 14, between `PJM_East` and `PJM_Rest`, is not in NYISO's assessments. It has GenX's existing capacity,
9,980 MW.

**`interface_limits_rna2026.csv`** (`rna2026`, the default) has NYISO's limits for 2030 to 2034.

- Source: [2026 Reliability Needs
  Assessment](https://www.nyiso.com/documents/20142/59749217/2026-RNA-Appendices-Final.pdf/ba8f75b7-0fea-53ee-6308-27db5a1edad0),
  Appendices, Fig. 13 (page 38). The interfaces that it leaves out come from Fig. 15 (page 40).
- Where NYISO gives a summer and a winter limit, the table has the winter one.
- The limits assume that Propel NY, a transmission project on Long Island, is in service.
- They are those of ACORN's `test_run`, except interface 14. ACORN's
  [inputs page](https://acorn-model.github.io/ACORN.jl/stable/inputs/) lists them by interface.

**`interface_limits_rna2020.csv`** (`rna2020`) has NYISO's limits for 2024 to 2030, on the same interfaces.

- Source: [2020 Reliability Needs
  Assessment](https://www.nyiso.com/documents/20142/2248793/2020-RNAReport-Nov2020.pdf/64053a7b-194e-17b0-20fb-f2489dec330d),
  Fig. 46 (page 63). It gives summer limits only.
- The 220 MW from Long Island toward New York City holds with both Barrett steam units available (Appendices, Fig. 24,
  page 55).
- The limits include the AC Transmission projects from 2024.

## Summer and winter ratings

**`seasonal_ratings.csv`** has the summed summer and winter capacity (MW) and the number of thermal generators, by region
(New York, New England and PJM) and unit type. `ratings.jl` gives each unit its summer rating from the ratio of the two.

- Source: [Form EIA-860](https://www.eia.gov/electricity/data/eia860/) for 2024, sheet Operable, by balancing authority.
  Public domain.

**`rating_temperatures.csv`** has the temperatures (°C) at which the summer and winter ratings hold, for New York's
zones and the neighbors' four regions. `build` copies it to the run's `config/gen/`.

- Each is the mean temperature at the hour of the grid operator's summer or winter peak, over the summers of 2021 to
  2024 and the winters that start in those years.
- The peaks are those of hourly demand: EIA-930 for NYISO, ISO-NE and PJM, and IESO's hourly demand reports for Ontario.
- The temperatures are population-weighted averages from ERA5 (Copernicus Climate Change Service, CC BY 4.0,
  https://doi.org/10.24381/cds.adbb2d47; modified).

## Sizes of new nuclear units

**`eia860_nuclear_units_2019.csv`** has the 96 US reactors that were operating at the end of 2019: plant, state,
generator ID (`unit`), summer and winter capacity (`mw` and `winter_mw`) and first year of operation.
`build --nuclear-units sampled` draws the sizes of new units from `mw`.

- Source: [Form EIA-860](https://www.eia.gov/electricity/data/eia860/) for 2019 (`3_1_Generator_Y2019.xlsx`, sheet
  Operable, technology "Nuclear", status "OP"). [Public domain](https://www.eia.gov/about/copyrights_reuse.php).
- To use another fleet, give `--nuclear-unit-sizes` a table with at least the columns `plant`, `unit` and `mw`.

## Offshore wind sites

**`offshore_sites.csv`** has the offshore wind projects that connect to zone J or K and have a contract or are
operating. GenX's solution sets each zone's total, and the table says where it goes.

`build` splits each GenX offshore resource over its zone's rows in proportion to `mw`. Each unit is placed at the row's
bus and takes the row's coordinates for its weather series. Projects with canceled contracts or without an award are
left out ([design note](../../docs/design/siting.md#offshore-wind)).

- **`latitude` and `longitude`** are the area-weighted centroid of the lease area's largest polygon, from the [Offshore
  Wind Lease
  Outlines](https://services7.arcgis.com/G5Ma95RzqJRPKsWL/ArcGIS/rest/services/Wind_Lease_Boundaries__BOEM_/FeatureServer/8)
  of the Bureau of Ocean Energy Management (BOEM), last edited 2025-08-05. Empire Wind 1 shares its lease with Empire
  Wind 2, so its centroid is that of its own part in the [Project Phase
  Areas](https://services7.arcgis.com/G5Ma95RzqJRPKsWL/arcgis/rest/services/Offshore_Wind_Proposed_Projects_Phase_Areas/FeatureServer/0),
  last edited 2024-12-05.
- **`poi`** is the point of interconnection, from BOEM's [Cable
  Interconnections](https://services7.arcgis.com/G5Ma95RzqJRPKsWL/ArcGIS/rest/services/Offshore_Wind_-_Proposed_or_Installed_Cable_Interconnections/FeatureServer),
  last edited 2024-10-09.
- **`mw`** is 810 for Empire Wind 1 and 924 for Sunrise Wind, from NYSERDA's awards of 2024-02-29, and 132 for South
  Fork Wind, from its announcement of 2024-03-14. NYSERDA's figures come from summaries of its announcements, not the
  documents themselves.
- **`status`** is as of 2026-12-14.
- **`bus_id`** is the bus in ACORN's network that stands for the connection. Gowanus, in Brooklyn, goes to bus 81, which
  the cables from Goethals to Gowanus connect. By the buses' approximate coordinates, bus 82 is nearer. Holbrook and
  East Hampton, both in Suffolk County, go to bus 80 (Northport).

BOEM's data are in the
[public domain](https://www.boem.gov/renewable-energy/mapping-and-data/renewable-energy-gis-data).

## Minimum output of nuclear units

**`nuclear_output_floors.csv`** has the lowest output of nuclear units, as a fraction of their available capacity, by
region and group of reactors. `build` and `neighbors` write the values as `floor_practice`, from how stations are run,
and `floor_engineering`, from the design of the reactors ([design note](../../docs/design/siting.md#nuclear)).

A region's value is the mean of its rows, weighted by `mw`. A row without `mw` stands for the rest of the region's
nuclear capacity in the GenX solution.

**New York, New England and PJM** have light-water reactors, existing and new:

- `floor_practice` = 0.6 is about the lowest output of the units at Ontario's Bruce station. They can cut output by up
  to 300 MW each: steam bypasses the turbine, and the reactor stays at full power. Sources: IAEA, *Non-baseload
  Operation in Nuclear Power Plants: Load Following and Frequency Control Modes of Flexible Operation*, Nuclear Energy
  Series NP-T-3.23, 2018, p. 140; IESO, *2015 Year-End Data*.
- `floor_engineering` = 0.5 is the bottom of the range over which the European Utility Requirements ask a new
  light-water design to run continuously, 50 to 100% of rated power. A design may allow less, typically down to 20%.
  Source: OECD-NEA, *Technical and Economic Aspects of Load Following with Nuclear Power Plants*, 2011, p. 17.

**Ontario** has CANDU reactors. GenX has one nuclear resource for the province, so the table has two rows:

- **Bruce** has 6,300 MW, from IESO's [Supply Overview](https://www.ieso.ca/Power-Data/Supply-Overview), read on
  2026-12-16. Its `floor_practice` is 0.6, as above.
- **Darlington, Pickering and any new nuclear** have 0.97. Ontario Power Generation's units are "designed to operate at
  full power as baseload" (OPG, *2025 Management's Discussion and Analysis*, p. 7), and new nuclear is assumed to run as
  they do.
- `floor_engineering` = 0.6 is the same for both. After a cut from full power to about 60%, a CANDU unit's adjuster rods
  can offset the xenon that builds up. After a larger cut the unit stops, and can't restart for up to two days. Sources:
  CNSC, *Science and Reactor Fundamentals: Reactor Physics*, 2003, p. 95; U.S.-Canada Power System Outage Task Force,
  *Final Report on the August 14, 2003 Blackout in the United States and Canada*, 2004, p. 123.
