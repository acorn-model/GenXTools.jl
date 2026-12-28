# Design: ties and interface limits

This note gives the reasons behind `build --transmission` and `ties`. An *interface* is a group of lines between New
York's zones that share one limit. A *tie* connects two neighboring grids, in most cases New York and a neighbor.
[Transmission](../placement.md#transmission) and [`ties`](../commands.md#ties) say what they do. The *least-cost case*
is the least-cost solution, under current policy, of a GenX study of New York.

## New York's interfaces

NYISO's limits are the default because they come from an assessment of the whole system, and because they include the
transmission NYISO expects in service in the years they cover, such as the Propel NY project on Long Island. GenX may
build on the same paths. Adding its new lines to NYISO's limits could count the same line twice, so
`--add-genx-builds` is off by default.

`--interface-limits genx` shows what GenX planned with. Its limits are the same in both directions, and some are below
NYISO's. In the least-cost case they are, in MW:

| Interface | GenX's limit |
|---|---|
| A-B | 1,800 |
| B-C | 1,050 |
| D-E | 1,526 |
| E-F+E-G | 2,600 |
| F-G | 3,475 |
| I-J | 5,400 |
| I-K | 460 |
| K-J | 800 |
| `PJM_East-PJM_Rest` | 10,778 |

GenX has no line for the interfaces inside one of its zones (C-E, G-H and H-I), nor for E-F and E-G on their own. These
keep NYISO's limits, as do the two groups that NYISO limits together: UPNY-SENY, and the lines from Con Edison to Long
Island.

## PJM's two regions

GenX's line from eastern PJM to the rest of PJM has 9,980 MW. The least-cost case adds 798 MW. The interface in ACORN
between the two regions takes the sum, 10,778 MW. NYISO's assessments don't cover it, so ACORN reads this limit from the
run's own table, whatever its option `interface_limits` is.

## Ties that GenX leaves out

GenX's network has no line for the Hudson Transmission Project or the Linden VFT, both from PJM to New York City, or for
the Ramapo tie from PJM to zone G. ACORN has all three. They get fixed limits, the same in every hour:

| Tie | Limit, MW | Direction |
|---|---|---|
| Hudson Transmission Project | 915 | imports only |
| Linden VFT | 315 | both |
| Ramapo | 1,000 | both |

- The 915 MW is from NYSERDA's expansion plan. NYISO's Technical Bulletin 223 (recertified 2026-09-08) gives 660 MW, for
  imports only, so ACORN can import up to 255 MW more here than under NYISO's figure.
- The first two share one tie in ACORN, at bus 81, which therefore imports up to 1,230 MW and exports up to 315 MW.


GenX's two lines to the rest of PJM, from zones A (550 MW) and C&E (500 MW), stand for the western ties. ACORN has two,
both in zone C: bus 66 (315 MW) and bus 67 (660 MW). GenX's flow is split between them in proportion to those limits, so
together they carry up to 975 of GenX's 1,050 MW. New capacity on the two lines is split the same way.

As a result, ACORN can import more from PJM than GenX planned with. In the least-cost case GenX has 1,763 MW of lines
between PJM and New York in each direction. With these limits, ACORN's ties can import up to 3,865 MW and export up to
2,950 MW in an hour (weather of 2012). The three ties that GenX leaves out add 2,230 MW of imports. ACORN's other ties
to PJM can import 128 MW less than GenX's lines, which leaves 2,102 MW more.

## Hydro-Québec's ties to New England and Ontario

A run with modeled neighbors can also include Hydro-Québec's trade with New England and Ontario. ACORN's reference run
doesn't have these ties. You add them as rows of `external_interconnects.csv`, at one of ACORN's buses in each region.

`ties` takes its hourly limits from GenX's flows into New York, and these lines don't end there. The table of ties
therefore gives each one a fixed limit from GenX's capacities, the same in every hour and in both directions:

| Tie | Name in ACORN | Limit, MW |
|---|---|---|
| Québec–New England, lines in service before 2026 | `Source_HQ_NE_35` | 1,826 |
| New England Clean Energy Connect | `Source_HQ_NECEC_35` | 1,200 |
| Québec–Ontario | `Source_HQ_ON_103` | 1,930 |

- GenX has one line from Québec to New England, with 1,826 MW. It may add up to 1,200 MW to that line, which is the
  limit of the New England Clean Energy Connect here.
- If the tie's limit in the run's `external_interconnects.csv` is lower, `ties` uses that.
- Imports flow from Québec into the region of the tie's bus, and exports the other way.
- The number at the end of a name is the bus. For another bus, give `ties` your own table with `--tie-map`.
- ACORN doesn't use these limits for a tie that follows a schedule (its option `scheduled_ties`).

## Matching days

GenX solves representative days, 30 in the study. `ties` gives each day of a weather year the flows of the
representative day with the most similar load. It compares GenX's demand with ACORN's load after distributed solar and
small hydro are subtracted.

GenX's demand is taken to include the load that distributed solar serves, but `ties` compares it with ACORN's load after
distributed solar. This affects only which GenX day is chosen.

Each load is divided by a peak before the comparison: GenX's by its own, ACORN's by `--norm-peak`. With the same
`--norm-peak` for every year and climate, a warmer year's days match GenX's days of higher load.

The recommended peak is the median annual peak of the gross load, before distributed solar and small hydro are
subtracted. It doesn't depend on a run's distributed solar. New York's peaks fall on winter evenings in the least-cost
case, so the two peaks are close: 47,316 MW gross and 46,976 MW net over 1982 to 2019.

## GenX's calendar

GenX's hours are the 8,760 hours from 1 January 2012 in Eastern Standard Time. That year had a 29 February, so they end
on 30 December. `ties` dates GenX's days by that calendar, and counts the days between two dates by month and day, with
29 February as 28 February. Dating them on a year of 365 days would be a day late from March. In the least-cost case,
that would change the representative day of 13 of the 365 days of 2012.
