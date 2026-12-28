# Design: units and buses

This note gives the reasons behind the rules in [How units are placed](../placement.md), and the checks made on them.
The header comment of `src/siting.jl` states the rules as the code applies them.

In this note:

- The *study* is a GenX study of New York with 30 representative days, and the *least-cost case* is its least-cost
  solution under current policy. The numbers below are from it.
- `test_run` is ACORN's example run.

## Zones and buses

GenX's solution gives the zone of its capacity, but not the bus. Only new wind and solar can also have sites. In ACORN
runs of the study's solutions, the limits between zones were the main constraints on power flows, so the bus within a
zone matters less. That is why simple rules decide the bus.

New storage, distributed solar and hydrogen are spread in proportion to load. `--within-zone anchor` puts each zone's
storage and distributed solar at one bus instead, and hydrogen at the buses of the gas units it is matched to.

Units take the coordinates of their bus, except wind and solar units placed from sites and offshore wind, which take
those of their sites.

## Rules for every kind of unit

- Every random step takes a seed, so that a build can be repeated.
- Every GenX technology has a class, and an unknown one is an error. A new resource can't drop out unnoticed.
- A GenX zone with several NYISO zones is matched as one pool, because GenX has one capacity for all of them.
  `--split-combined` splits it between them by existing gas capacity.
- Each site of a wind or solar resource goes to its own nearest bus, by great-circle distance. A resource's sites can
  be far apart, so its first site can't stand for all of them.
- A site in a zone without a bus is an error, so that no capacity is lost.

## Gas

GenX chooses a total capacity, not units, and its costs don't depend on how the total splits into units. A difference of
part of a unit from its gas capacity is therefore accepted. A unit is retired or copied only if that brings the pool
closer to GenX. Retiring units until the excess is covered would leave larger differences. In the least-cost case:

| Pool | Difference from GenX, retiring until the excess is covered | With the package's rule |
|---|---|---|
| F | +284 MW | +41 MW |
| J | -352 MW | +3 MW |
| K | -39 MW | +21 MW |

GenX has 3,507 MW of gas in F and 3,815 MW in J. GenX has 16 MW in zone B, where the two existing units have 66 MW each,
so both are retired.

In-service dates come from NYISO's 2026 Gold Book, matched by NYISO's unit number (PTID). Four gas units have no date
and count as the oldest. All oil, kerosene and coal units are retired, because the least-cost case has none in New York.

The fitted heat-rate curves have a no-load term, `HeatRateLM_0`, which is negative for 38 of the 227 existing units.
GenXTools keeps the fitted values, because ACORN's default dispatch uses them for the heat rate at full output.

## Nuclear

In every solution of the study, GenX keeps all of New York's existing nuclear: 581 MW in B (Ginna) and 2,777 MW in C&E
(FitzPatrick and Nine Mile Point 1 and 2). The rule for retiring reactors has therefore not changed any of those runs.

**New units.** A new nuclear unit in the study's GenX cases is 2,000 MW, and a pool's new nuclear can be several times
that. One unit per pool is the default because ACORN's dispatch without unit commitment treats several units as it
treats one. `--nuclear-units sampled` is for analyses in which units fail one at a time. The minimum output of 30% in
`Pmin` is that of `test_run`'s new units.

**Cost.** Each unit takes GenX's cost for the resource it stands for. In the least-cost case, uranium costs 0.82 $/MMBtu
in every hour and the heat rate is 10.45 MMBtu/MWh. With variable operating and maintenance costs of 2.47 $/MWh for
existing nuclear and 2.86 $/MWh for new nuclear, that gives about 11.04 and 11.43 $/MWh.

**Minimum output.** `floor_practice` = 0.6 is about the lowest output of the units at Ontario's Bruce station when there
is a surplus of power. A unit there can cut its output by up to 300 MW: some of the steam bypasses the turbine, and the
reactor stays at full power. New York's reactors have not been run this way. The value stands for the assumption that
they will be, as wind and solar grow. `floor_engineering` = 0.5 is the lowest output at which European utilities require
a new light-water reactor design to run continuously.

ACORN 1.6.0 takes the opposite view by default: a unit without a `floor_practice` runs at full output. A run from
GenXTools therefore behaves differently from ACORN's example until you set `ny_nuclear_floor`
([Nuclear](../placement.md#nuclear)).

## Hydrogen

In the least-cost case, all 10,870 MW of New York's hydrogen is converted from gas units: 140 MW in F, 1,650 MW in G-I,
5,973 MW in J and 3,108 MW in K.

The heat rate (6.08 MMBtu/MWh) and price (29.26 $/MMBtu) are those of `test_run`, which took them from GenX. Each
hydrogen resource is also matched to gas units. By default the match only fills `hydrogen_report.csv`.
`--hydrogen-heat-rate plant` and `--within-zone anchor` use it.

## Storage and distributed solar

GenX's two battery technologies stay separate units, because one unit with their summed power and energy would have a
different duration from either.

All 8,971 MW of distributed solar in the least-cost case is existing capacity. It is spread by load all the same.

## Wind and utility solar

The table of sites repeats a resource's capacity on each of its rows and gives each site's own capacity as `cpa_mw`. The
sites of a resource usually add up to about its capacity: within 1% for 80% of the study's resources above 1 MW, but
more than 5% above it for 13%, and up to 8.4 times for small ones. This is why the sites are scaled.

The table's `iter` is not documented. In the study's table, `iter` 0 is the least-cost case, 1 to 30 are the `Min`
solutions of iterations 1 to 30, and 31 to 60 the `Max` solutions. This was found by comparing capacities. `build` makes
the same comparison instead of relying on it.

Some sites of New York's resources are in neighboring states: 6,376 of 31,878 MW in the least-cost case. They are
dropped, and the sites in New York scaled up, so that New York's capacity stays in New York.

## Offshore wind

GenX's offshore capacity goes to projects that have a contract or operate: Empire Wind 1 in zone J, and Sunrise Wind
and South Fork Wind in zone K. Projects with a canceled contract or without an award are left out of the table. GenX
sets the total, so in the least-cost case Empire Wind 1's site has 6,048.7 MW. `test_run` has 3,024 MW at each of buses
81 and 82 instead.

- The choice of site matters little. [Kabir et al. (2024)](https://doi.org/10.1016/j.renene.2024.120013) found that the
  location of offshore wind had little effect on prices and load shedding.
- K's two sites are at the same bus, so the split between them only decides how much of K's offshore wind has each
  lease area's weather.
- Each connection goes to a bus by its borough or county. The buses' coordinates are approximate: by them, the bus
  nearest to Empire Wind 1's connection at Gowanus is 82, but the cables that feed Gowanus end at 81.

## Hydro and pumped storage

`test_run` has one hydro plant in each GenX zone that has hydro, with GenX's conventional and small hydro capacity in
the least-cost case, so scaling its plants gives the same table for that case.

Pumped storage in F is at bus 40, as in `test_run`. ACORN's network has a bus named GILBOA (38), but in zone E, while
the Gold Book lists the Gilboa units in F. The choice of bus within F is an assumption.

## Biomass and flexible demand

GenX has 171 MW of biomass in the least-cost case, and doesn't say where in a pool the plants are. Each pool's biomass
is split over its NYISO zones by load, with one steam unit per zone at the bus with the most load.

Flexible demand is 1,219 MW: 1,200 MW of electric vehicle charging and 19 MW of water heating in homes. It is left out
of the run, because ACORN has its own option for flexible demand, `flexible_demand`. With it, the model can serve part
of the load of electric vehicles and heat pumps earlier or later.

## Summer and winter ratings

A unit's GenX capacity is taken as its winter rating, because the study's GenX inputs appear to use winter capacities.
GenX has 2,359.8 MW of existing gas steam units on Long Island. That is the sum of their winter capacities on Form
EIA-860. Their summer capacities sum to 2,349.4 MW.

- New units and Ontario's units are not in the EIA's data. Their GenX capacity is assumed to be a winter rating too. New
  units take the ratio of existing units of their type, and Ontario's take New York's.
- GenX counts the same capacity in summer and winter. A run with ACORN's `thermal_derating` set to `"ambient"` or
  `"both"` therefore has less thermal capacity in hot hours than GenX planned with.
