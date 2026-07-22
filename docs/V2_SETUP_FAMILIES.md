# AlchemistEA v2 — Setup Families

Each family enforces ONLY its own mandatory rules. Optional concepts add
quality-score confidence but are never required merely to accumulate points.
H1 bias classifies every intraday setup as `HTF_ALIGNED` / `COUNTERTREND` /
`HTF_NEUTRAL` — context and quality information, **not** a kill switch
(`AllowIntradayCounterTrend`, `AllowIntradayWhenHTFNeutral`).

Setup IDs are deterministic: `FAMILY-TF-DIR-<structure confirm time>`, e.g.
`RBS-M5-B-1721400000`. The structure confirm time is the generation ID used
for supersession ordering. Terminal IDs enter a dead list and can never trade
again (no resurrection).

## Mandatory vs optional matrix

| Family | Mandatory | Optional (quality only) |
|---|---|---|
| SNIPER | full v1 sequence: H1 bias, H1 POI, POI touch, sweep, LTF shift, IDM (per config), entry zone, filters, risk/broker | — (unchanged from v1) |
| RBS / SBR | confirmed same-TF structure break (BOS or CHOCH); fresh retest zone `broken_level ± IntradayBreakRetestTolerancePoints`; entry/SL/TP with RR ≥ `IntradayMinimumRR`; entry still ahead of price | sweep, IDM, HTF alignment, displacement, SMT, QT |
| OCL | confirmed structure/displacement origin; OCL = open of the first displacement candle ± `IntradayOCLBandPoints` (v1 definition reused); fresh; valid entry/SL/TP | sweep, IDM, HTF alignment, displacement, SMT, QT |
| EOB | deterministic engulfing OB from the v1 engine definition (last opposing candle, body/full-range engulf or body-ratio); zone known BEFORE the retest; fresh; valid entry/SL/TP | sweep, IDM, HTF alignment, displacement, SMT, QT |
| SWEEP REVERSAL | a reference swing swept (wick-through, no break) within `SweepReversalMaxBars` before a confirmed opposite CHOCH; zone = EOB → OCL → break-retest priority; SL beyond the sweep extreme | HTF alignment, IDM, SMT, QT (sweep is mandatory here, so it is excluded from its quality score) |
| S/R | cluster of ≥ `SRMinimumTouches` confirmed pivots within tolerance on M15/M30; zone established BEFORE the entry touch; fresh (close-through kills it, dead anchors never rebuild); valid entry/SL/TP | HTF alignment, sweep, IDM, SMT, QT |
| QM | complete deterministic QM structure (below) + fresh shoulder-return zone + valid entry/SL/TP | HTF alignment, sweep, IDM, SMT, QT |

## QM — [SUPPLEMENTARY V2 RULE]

The source PDF shows Quasimodo pages but defines no deterministic rule
(Ambiguity register #15). The following is therefore an explicitly documented
V2 supplementary definition — it is NOT claimed to come from the source.

Bearish QM (bullish is the exact inverse):
1. confirmed swing low `L1`;
2. confirmed swing high `H1` after `L1`;
3. later confirmed higher high `H2 > H1`;
4. a CLOSED candle after `H2` closes below `L1 − QMBreakBufferPoints`;
5. return zone = `H1 ± max(QMZoneTolerancePoints, QMZoneToleranceATR × ATR)`;
6. armed only after the break close; first fresh touch sells;
7. SL beyond `H2` + buffer; target per the intraday TP mode.

Confirmed pivots only (SwingDetector right-side confirmation); future pivots
are never used. `EnableQMSetup=false` in the shipped presets until tester
validation.

## Quality scoring (validity first, score second)

There is **no** universal "score < N rejects" rule. Validity is decided by the
family-mandatory rules alone; the score grades a *valid* setup:

| Criterion | Weight | Participates when |
|---|---|---|
| HTF alignment | 2 | always (for intraday families) |
| liquidity sweep present | 1 | unless mandatory for the family (sweep reversal) |
| IDM confirmed | 1 | `UseIDMConfirmation=true`, else N/A |
| displacement confirmed | 1 | always |
| SMT divergence | 1 | `UseSMT=true`, else N/A |
| QT window | 1 | `UseQuarterlyTheory=true`, else N/A |

`quality_percent = achieved / available × 100` — a disabled module leaves the
denominator entirely (N/A, never FAILED), so switching SMT/QT off can never
reduce a setup's score, and enabling one later renormalizes the maximum.
Grades A+ (≥90) / A (≥75) / B+ (≥60) / B (≥45) / C are descriptive labels with
no profitability claim. `UseQualityGate=false` by default: valid B/C setups
execute and their scores are recorded for later statistical analysis.

## Targets

Intraday setups may deliberately take smaller predefined profits
(`IntradayTakeProfitMode`): `FIXED_RR`, `NEAREST_STRUCTURE` (nearest unbroken
confirmed opposing swing on the source TF), `NEAREST_LIQUIDITY`,
`FIXED_POINTS` (SYMBOL_POINT-based — no pip assumptions), and `HYBRID`
(structure/liquidity when it yields RR ≥ `IntradayMinimumRR`, else fixed RR).
The EA takes its predefined TP; it never extends a winner emotionally.

## Risk

Sizing is the untouched v1 RiskManager (OrderCalcProfit, round-down, min-lot
skip). Family/context multipliers (`SniperRiskMultiplier`,
`AlignedIntradayRiskMultiplier`, `CounterTrendRiskMultiplier`,
`NeutralContextRiskMultiplier`) transparently scale the desired risk money and
are hard-capped by `MaximumAllowedRiskPercent`. No martingale, no grids, no
averaging down, no risk increase after losses — multipliers are static policy,
never adaptive.
