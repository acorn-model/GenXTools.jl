# Design: modeled neighbors

This note gives the reasons behind the command `neighbors`. [Modeled neighbors](../neighbors.md) says how to use it. The
*least-cost case* is the least-cost solution, under current policy, of a GenX study of New York.

## Regions

GenX has two zones in PJM, and only the eastern one and part of the other border New York. The package keeps them apart
as `PJM_East` and `PJM_Rest`.

By default a region's load and units follow the ratings of its buses' lines to New York. Bus 132 (Juniata) has no such
line and gets nothing. For PJM this puts load and generation in the wrong places, because its generators are not spread
like its ties to New York. `--bus-shares` exists for this.

## Heat rates and costs

GenX's capacity table gives neither heat rates nor costs. The heat rates by technology are assumptions without a
published source.

**Hydrogen** units are priced as in New York: heat rate times GenX's hydrogen price, without variable operating and
maintenance cost. Each takes its own heat rate from GenX, 9.72 MMBtu/MWh for a combustion turbine and 6.08 for a
combined cycle. At 29.26 $/MMBtu that is 284.4 and 177.9 $/MWh. New York's units all take 6.08.

**Nuclear** units are priced from GenX, as New York's are.

**Nuclear floors.** New England's and PJM's units take the values used for New York ([Nuclear](siting.md#nuclear)).
GenX has all of Ontario's nuclear as one resource, 13,204 MW in the least-cost case. Its `floor_practice` averages two
values by capacity: 0.6 for the Bruce station, and 0.97 for the other stations and new units, which run at full power.
The result is 0.79 in the least-cost case. `floor_engineering` is 0.6 for every unit in Ontario, a limit of the CANDU
design: after a larger cut, the reactor has to stop and can't restart for up to two days.
[Reference tables](../../src/data/README.md) gives the sources.

## Merging units

An approximate merit order is enough for the neighbors, so their units can be merged.

- **`--thermal type`** keeps gas combined cycles and combustion turbines apart, because they run at different times. Gas
  steam units join the combustion turbines: they are a small share of the gas fleet and have the turbines' heat rate. In
  the least-cost case, 98 units become 50. In New England the gas units become 19,385 MW of combined cycles at 6.98
  MMBtu/MWh and 1,532 MW of turbines at 10.5. In `PJM_Rest` they become 42,478 MW at 7.02 and 29,739 MW at 10.41.
- **`--storage bus`** sums power and energy, so the merged unit's duration is the average of its parts. ACORN gives all
  storage in the neighbors the same efficiency and costs, so nothing else is merged. In the least-cost case, 28 units
  become 11.

## Load growth

ACORN's load for the neighbors is at the level of 2019, so it has to grow to the year of the GenX solution. The option
`--growth` has three values.

**`ny`** gives every region New York's growth, without electric vehicles. It needs no more data.

**`efs`** scales New York's growth in each part of the load by the region's growth relative to New York's, from the
Electrification Futures Study (EFS). It leaves out electric vehicles too:

```
factor(m) = 1 + (base - 1) g_other + res g_res R(m)/B(m) + com g_com C(m)/B(m)
```

- `base`, `res` and `com` are the multipliers in New York's `load_scaling`.
- `B(m)`, `R(m)` and `C(m)` are New York's baseline, residential heat-pump and commercial heat-pump load in month `m`.
- Each `g` is the region's growth in that part of the load divided by New York's. Growth is the increase from 2018 to
  the EFS year, as a fraction of the total in 2018.

A region is a set of whole states. EFS has no data for the District of Columbia or for Ontario. Ontario takes New York's
factors.

**`genx`** makes the load match the demand that GenX planned for. The factor is GenX's demand in a month over the
region's load in 2012 weather. Without this, a region's generators can be sized for a much larger load than the one
ACORN gives it. With New York's factors, Ontario's load was 151.6 TWh in 2012 weather, while GenX had built for 219.0
TWh. Ontario then had a large surplus and exported at its tie limits. GenX's demand is taken to include the load that
distributed solar serves, because GenX has distributed solar as a resource. New York's load is fitted to GenX's demand
on the same basis.

GenX's hours are in local time and those of the load series in UTC, on another calendar. The two are compared row by
row. Matching them by date and local time instead would change a month's factor by at most 1.5%.

**`--additive-growth`** is for growth that varies little through the day. A factor scales the load's peaks along with
its average. With the factor alone, Ontario's peak was 38.5 GW in 2012 weather and 41.2 GW in 1994 weather. That is well
above the peak that Ontario's system operator (IESO) forecasts for about the same energy. Most of the growth it
forecasts is from electric vehicles, data centers and industry. With the growth added as a constant, the peaks were 34.7
and 36.1 GW. A constant is still an approximation: it is too low overnight and too high at midday.

## Capacity in Ontario

GenX can retire Ontario's gas units, but has no candidates for new gas units there. The least-cost solutions of the
study's four policies retire 2.6 to 4.2 GW. Two options deal with this:

- `--restore-retired` gives the capacity back, so that every solution keeps the same existing units in Ontario.
- `--firm` adds turbines up to a capacity requirement, such as the system operator's own.

In a test with 1994 weather, Ontario would shed 396 GWh of load with GenX's fleet, 70 GWh with the gas units restored,
and 4 GWh with the turbines added as well.

The added turbines burn gas by default, because the system operator's plans take new gas units as candidates and leave
out hydrogen. Hydrogen and renewable natural gas are there to test how the fuel changes the emissions of New York's
imports.
