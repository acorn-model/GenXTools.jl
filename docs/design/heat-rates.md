# Design: corrected heat rates and capacities

`src/data/existing_thermal_fleet.csv` differs from the table it comes from in ten units: their heat-rate curves,
capacities, minimum outputs and ramp limits are corrected. This note says why and how.
`src/data/heat_rate_corrections.csv` has the numbers behind each correction ([Reference
tables](../../src/data/README.md#existing-generators)).

## The problem

The curves come from NYgrid, whose reduced network ACORN uses. They were fitted, for 121 of the 227 units, to hourly
heat input and output in the emissions records of the Regional Greenhouse Gas Initiative (RGGI). For ten units those
records give the wrong output, so the curves and `Pmax`, the highest recorded output, are wrong too.

## Output of a steam turbine left out

Eight combined cycles report the output of their combustion turbines but not all the output of their steam turbine.
Their net generation on Form EIA-923 is 1.2 to 1.5 times the recorded gross output. Net output cannot be above gross,
and at the other combined cycles it is mostly 0.90 to 0.99 times gross.

Each curve is divided by the ratio of its mean heat rate while the unit ran (`HeatRateLM_1 + HeatRateLM_0 * record_hours
/ record_mwh`) to the plant's EIA-923 heat rate (total fuel over net generation) in the same years. The ratio is rounded
to two decimals. In the table, Pmax is in MW and the heat rates are in MMBtu/MWh at the higher heating value.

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

## Output counted twice

The records give Astoria 3 and 5 (zone J, listed with oil as the main fuel) twice their real output: 756 and 776 MW at
most, for units with winter capacities of 373 and 384 MW. With their output halved, the plant's net generation is 0.92
times gross. Their curves are divided by 0.5, and their `Pmax` goes to 376 and 387 MW. `gas.jl` retires every oil unit,
so this changes no fleet.

## Capacity

`Pmax` is the nameplate capacity on Form EIA-860 for 2019, summed over the plant's combined-cycle generators (over the
unit itself for Astoria 3 and 5). `ratings.jl` uses it as the winter rating. Nameplate is within 5% of winter capacity
at seven of the ten units, but 9% above it at Brooklyn Navy Yard, 12% at Batavia and 17% at Carr Street.

The original `Pmax` of other combined cycles is mostly close to nameplate: at the 24 plants with a fitted curve it is
0.80 to 1.21 times nameplate, with a median of 0.99. The median ratio is also 0.99 to winter capacity, and 1.14 to
summer capacity. Summer capacity is well below nameplate at some of the corrected plants: 815 MW at Bethlehem and 250 MW
at Brooklyn Navy Yard. `Pmin` and the four ramp limits are multiplied by the same ratio as `Pmax`.

## How the curves are scaled

The rate at Pmax is `HeatRateLM_1 + HeatRateLM_0 / Pmax`, the rate at which ACORN's `full_load_dispatch` prices a unit.
The curves are scaled so that the heat rate at each fraction of `Pmax` is the original curve's rate divided by the
divisor. With `d` the divisor and `m` the new `Pmax` over the old, `HeatRateLM_1` and `HeatRateQM_1` are divided by `d`,
`HeatRateLM_0` and `HeatRateQM_0` are multiplied by `m / d`, and `HeatRateQM_2` is divided by `m * d`.

## What the rates measure

The combined cycles' corrected rates are net. The other fitted rates are gross: at seven other combined-cycle plants the
curves average 3 to 9% below the EIA-923 rate. All of a cogeneration plant's fuel counts toward its electricity, as in
the other units' curves.

## Units checked and left as they are

The low `HeatRateLM_1` of Astoria CC 1 and 2 (5.1) and Astoria East Energy CC1 and CC2 (5.8 and 5.5) is the curve's
slope, not a mean heat rate. Over the hours each unit ran, its curve averages 6.9 to 7.1. The records average 6.8 to 7.2
gross, and the plants' EIA-923 rates are 7.55 and 7.30 net. Nassau Energy (K, 53 MW) and KIAC JFK (J, 120 MW) also have
net generation above the recorded gross output, by 12 and 3%, but their curves' mean heat rates differ from their
EIA-923 rates by only 2 and 7%.

## Sources

- Annual fuel use and net generation: Form EIA-923, 2018 to 2021 (2018 to 2020 for Brooklyn Navy Yard), from the U.S.
  Energy Information Administration's [bulk electricity file](https://api.eia.gov/bulk/ELEC.zip), read on December 22,
  2026. The series are `ELEC.PLANT.CONS_TOT_BTU.<plant>-ALL-ALL.A` and `ELEC.PLANT.GEN.<plant>-ALL-ALL.A`. Public
  domain.
- Capacities: [Form EIA-860](https://www.eia.gov/electricity/data/eia860/) for 2019 (`3_1_Generator_Y2019.xlsx`, sheet
  Operable). Public domain.
- Hourly records: NYgrid's `Data/thermalGenHourly_<year>.csv` (commit 47698b6), 2018 to 2021.
