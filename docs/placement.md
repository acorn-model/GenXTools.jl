# How units are placed

GenX gives a capacity for each technology in each of its eight New York zones. ACORN needs units with a size, a bus
and operating limits. This page says how `build` gets from one to the other, for each kind of resource.

Three things hold for all of them:

- Every unit sits at a bus of the reference run and in the GenX zone that its capacity belongs to. A GenX zone that
  covers several NYISO zones (C&E and G-I) is treated as one *pool* of buses and units.
- The package decides the unit, its size and its bus. GenX decides the capacity.
- `config/gen/capacity_check.csv` compares the capacity written with GenX's, by pool and kind of resource.

| Resource | Units | Bus | Capacity |
|---|---|---|---|
| Natural gas | existing units, some retired or copied | that of each unit | near GenX's, by whole units |
| Existing nuclear | existing reactors, some retired | that of each reactor | near GenX's, by whole reactors |
| New nuclear | one per pool, or several | that of the pool's oldest kept reactor, else the pool's bus with the most load | GenX's |
| Hydrogen | one per bus | all buses of the pool, by load | GenX's |
| Storage | one per technology and bus | all buses of the pool, by load | GenX's |
| Distributed solar | one per bus | all buses of the pool, by load | GenX's |
| New onshore wind and utility solar, with sites | one per GenX resource and bus | the nearest bus to each site | GenX's |
| Other onshore wind and utility solar | one per GenX resource and bus | the buses of the reference run's units | GenX's |
| Offshore wind | one per GenX resource and lease site | that of the project's connection | GenX's |
| Hydro | the reference run's plants | that of each plant | GenX's, by scaling the plants |
| Pumped storage | one in zone A, one in zone F | 54 (Lewiston) and 40 (Blenheim-Gilboa) | GenX's |
| Biomass | one per NYISO zone | the zone's bus with the most load | GenX's |
| Flexible demand | none | | left out of the run |

*By load* means in proportion to the buses' `load_MW` in the reference run's `load_baseline_config.csv`. A bus without
load gets nothing.

## Natural gas

The new run starts with New York's 111 existing gas units, from the package's table. GenX sets only how much gas
capacity a pool has.

If a pool has more gas than GenX, whole units are retired:

1. The units are put in order, oldest first by default. A unit without an in-service date counts as the oldest.
2. Each unit in turn is retired if that brings the pool closer to GenX's capacity. Otherwise it stays, and the next one
   is considered.
3. Retiring stops when the pool is within 0.01 MW of GenX's capacity or below it.

If a pool has less gas than GenX, existing units are copied. Units of the pool are drawn at random, and a drawn unit is
copied if that brings the pool closer. A copy is named `<Name>_DUP_<n>` and has the same bus, heat rate and ramp limits.

The result differs from GenX's capacity by at most half the size of the pool's largest unit. That is 609 MW in C&E,
whose largest unit has 1,218 MW, and 33 MW in B. Another `--gas-method` can end closer or farther. A pool without gas
units gets none.

All existing units that burn oil, kerosene or coal are left out.

New gas plants in GenX's solution also count toward the target, and appear in the run as kept or copied existing units.
Their heat rates are those of the existing units.

## Nuclear

New York's four existing reactors are kept or retired by the same rule as gas units, oldest first. If GenX has more
existing nuclear than the four reactors, none are added.

New nuclear is one unit in each pool by default, whatever its size. ACORN's default dispatch does not turn units on and
off, so one unit and several behave the same there. Unit sizes matter in a reliability study, where each unit has its
own outages. For that, `--nuclear-units sampled` splits a pool's new nuclear into several units:

1. Reactors are drawn at random from the US reactors that operated in 2019, 519 to 1,401 MW each.
2. The first draw is kept. A later one is kept if it brings the total at least as close to the pool's new nuclear.
   Drawing stops at the first draw that doesn't.
3. The sizes are scaled by one factor, so that they add up to GenX's capacity.

Two solutions with the same new nuclear in a pool get the same units if the seed is the same.
`config/gen/nuclear_drawn_units.csv` lists each unit and the reactor its size came from.

A new unit has 30% of its capacity in the column `Pmin`, which ACORN's default dispatch doesn't use. Each unit, existing
or new, also gets:

- **a cost**, `COST_1` in $/MWh, from GenX: the heat rate times the average fuel price, plus variable operating and
  maintenance cost;
- **two minimum outputs**, as fractions of its available capacity: `floor_practice` = 0.6 and `floor_engineering` = 0.5.

ACORN uses `floor_practice` by default, so New York's nuclear units can go down to 60% of capacity in a run that
GenXTools wrote. ACORN's own example has no such column, and its units run at full output. To get full output, set
ACORN's option `ny_nuclear_floor` to `1.0`. ACORN's
[page on nuclear output](https://acorn-model.github.io/ACORN.jl/stable/nuclear/) discusses the choice, and
[Reference tables](../src/data/README.md) gives the sources of the two values.

## Hydrogen

GenX's hydrogen units, new or converted from gas, are spread over the buses of their pool by load. All of them have the
same heat rate, 6.08 MMBtu/MWh, and fuel price, 29.26 $/MMBtu, unless you set others.

Each GenX hydrogen resource is also matched to gas units: a conversion to the units that the pool retires, and any other
hydrogen to gas units of the same type drawn at random. By default this only fills `hydrogen_report.csv`. With
`--hydrogen-heat-rate plant`, the matched units set the heat rate. With `--within-zone anchor`, they set the buses too,
unless they are outside the resource's pool. That resource's capacity is then split by load between the pool's NYISO
zones, at the bus with the most load in each.

## Storage and distributed solar

Both are spread over the buses of their pool by load. Each GenX storage technology keeps its own units, so that 4-hour
and 8-hour batteries keep their duration. GenX's distributed generation and rooftop solar become one unit per bus.

With `--within-zone anchor`, a pool's capacity goes to one bus in each of its NYISO zones instead, the one with the most
load, and is split between zones by load.

## Onshore wind and utility solar

With a table of sites (`--cpa`), each site of a new resource goes to the nearest bus of its pool:

- Sites outside New York are dropped. The resource's sites in New York are scaled up to its full capacity.
- The sites of one resource at one bus become one unit, `<technology>_<bus>`. Its coordinates, for the weather series,
  are the average of the sites', weighted by capacity.

Other capacity is spread over the pool's buses in proportion to the reference run's wind or utility solar there. This
covers existing wind and solar, resources without a site in New York, and all new capacity if you give no table. If the
reference run has none in the pool, the capacity is spread evenly.

## Offshore wind

Offshore wind goes to the lease sites of the projects that connect to zones J and K and have a contract or are
operating:

| Site | Zone | Bus | Project |
|---|---|---|---|
| `empire_wind_1` | J | 81 | Empire Wind 1, 810 MW |
| `sunrise_wind` | K | 80 | Sunrise Wind, 924 MW |
| `south_fork_wind` | K | 80 | South Fork Wind, 132 MW |

GenX's offshore capacity in a zone is split over the zone's sites in proportion to the projects' size. The projects set
only that split. The total is GenX's, and can be much larger than the projects. Each unit takes the coordinates of the
lease area, so its weather is that of the open sea.

Offshore wind in a zone without a lease site stops `build` with an error. `--offshore-sites` takes another table, and
`--offshore-sites none` spreads offshore wind like the other wind.

A table of sites (`--cpa`) normally has no offshore wind. If yours lists an offshore resource, each of its sites goes to
the nearest bus, and the lease sites are not used for it.

## Hydro and pumped storage

The reference run's hydro plants are scaled so that each pool has GenX's hydro capacity. They keep their names, so the
reference run's hydro series still fit. Pumped storage sits at New York's two existing plants, with GenX's power and
energy. If GenX has hydro or pumped storage in a pool without such a plant, `build` stops with an error.

## Biomass

Each pool's biomass is split over its NYISO zones by load. Each zone gets one unit in `thermal_config.csv`, at the bus
with the most load. Its output costs 35 $/MWh and its heat rate is 13.5 MMBtu/MWh. Both are assumptions, as for [the
neighbors](neighbors.md). A run with biomass needs ACORN 1.8.0 or later.

## Flexible demand

GenX's flexible demand is left out of the run. ACORN's option `flexible_demand`, on by default, lets the model move part
of the load of electric vehicles and heat pumps instead. `capacity_check.csv` lists how much flexible demand GenX has in
each pool.

## Summer and winter capacity

Each gas, biomass, nuclear and hydrogen unit has a winter rating, equal to its capacity, and a summer rating. The summer
rating is the winter rating times the ratio of summer to winter capacity of New York's existing units of the same type.
ACORN uses the ratings only if you set its option `thermal_derating` to `"ambient"` or `"both"`.

## Transmission

Without `--transmission`, the new run keeps the reference run's limits on interfaces and ties.

With it, `build` starts from the limits you choose with `--interface-limits`:

| Value | New York's interface limits |
|---|---|
| `rna2026` (default) | NYISO's limits for 2030 to 2034, from its 2026 Reliability Needs Assessment |
| `rna2020` | NYISO's limits for 2024 to 2030, from its 2020 assessment |
| `genx` | GenX's existing plus new capacity, on the interfaces that GenX has lines for. The others are those of `rna2026` |
| a CSV file | your own, with the columns `index`, `rating_lb`, `rating_ub` and `zones` and the reference run's interfaces |

Then it adds GenX's new lines:

- **Between New York and its neighbors**: each line raises the import and export limits of its tie by its new capacity.
  The tie from Hydro-Québec to New York City is instead set to GenX's existing plus new capacity, which is 0 if GenX has
  no capacity there.
- **Between eastern PJM and the rest of PJM**: the interface between them is set to GenX's existing plus new capacity.
- **Inside New York**: no change by default. NYISO's limits already include the transmission it expects to be in
  service, and GenX may build the same lines. With `--add-genx-builds`, each line raises the limits of every interface
  it crosses. With `genx`, the new lines are already in the limits.

`transmission_expansion.csv` lists each new line and the change it made.

`build` prints the value to give ACORN's option `interface_limits`:

| You used | Set `interface_limits` to |
|---|---|
| `rna2026` or `rna2020`, without `--add-genx-builds` | the same name |
| `--add-genx-builds`, `genx` or a file | `"interfaceflow_limits.csv"` |

ACORN applies the ties' limits to Hydro-Québec's ties in every run. It applies them to the other ties only with
fixed-price trade and a file of hourly limits, such as the one that `ties` writes. Otherwise those ties take NYISO's
limits.

The design notes give the reasons for the rules on [units](design/siting.md) and on [limits](design/transmission.md).
