# AlchemistEA — Ambiguity Register

Every concept where the PDF is visual/discretionary and a programmed interpretation was required. Format: what the PDF shows → what is missing → the conservative programmed decision → configurability.

| # | Concept | PDF shows | Missing | Programmed decision | Config / default |
|---|---|---|---|---|---|
| 1 | **"TS"** | Listed in final setups ("LIQUIDITY / TS / TL / QT") and `[TS]` markers in FIBO Storyline diagrams | Any definition whatsoever | **Unresolved.** Placeholder input only; no logic invented; OnInit rejects `UseTSFilter=true` | `UseTSFilter=false` (forced) |
| 2 | **OCL exact price** | A line at an open/close boundary before displacement; text garbled by machine translation ("P-type silicon" = mistranslation) | Which candle's open/close | Open of the first displacement candle after the last opposing candle, ± band | `OCLBandPoints=30`; POI zone mode selectable |
| 3 | **H1 POI creation** | Final setups mark "H1 POI" on charts | The creation rule | Last opposing candle before the displacement of a confirmed H1 BOS/CHOCH; 5 zone modes; manual-rectangle mode as escape hatch | `POIMode`, `POIZoneMode=BODY_ONLY` |
| 4 | **Swing significance** | Only meaningful swings are labelled | Pivot wing sizes, min swing distance | 3/3 pivots + ATR-based external filter | `SwingLeftBars/RightBars=3`, `MinimumSwingDistanceATR=0.5` |
| 5 | **"Valid pullback" span** | IDM diagrams | Bar counts | Minor 1/1 pivots, span bounded by inputs | `IDMMinimum/MaximumPullbackBars=1/50` |
| 6 | **Displacement** | Every BOS example shows a big-bodied candle | A threshold | Body ≥ 0.5 × ATR(14) | `RequireDisplacementForBOS=true`, `MinimumDisplacementBodyATR=0.5` |
| 7 | **Sweep validity** | Wicks through levels then reversal | Breach depth, reclaim timing | Breach ≥ 5 pts (configurable, ATR option), reclaim close within 3 bars, POI-proximity bound | `LiquiditySweep*`, `SweepReclaim*` |
| 8 | **QT timezone** | Thai-broker session tables (Asia Q1 12:00AM–1:30AM etc.) | The clock those times are in | Configurable strategy clock; QT anchored on it; panel always displays both clocks; module off by default | `SessionClockMode`, `UseQuarterlyTheory=false` |
| 9 | **"Manipulation" evidence (Q2)** | AMDX diagrams with Q2 fake-outs | A measurable test | Q2 exceeded either Q1 range extreme this cycle | `RequireManipulationBeforeDistribution=true` (only active when QT on) |
| 10 | **SMT swing matching** | Two aligned charts | Tolerance for time alignment | Pivot pairs matched by time within N bars | `SMTMaximumTimeDifferenceBars=3` |
| 11 | **Trendline "test"** | 12 pattern sketches, "tested twice, enter on third" | Touch tolerance, rejection definition | Wick within tolerance of the projected line; optional close-back-through rejection; anchors immutable | `Trendline*` inputs, module off by default |
| 12 | **Engulfing OB strength** | "Liquidity sweep ⇒ stronger OB / reversal signal" | Whether sweep is mandatory | Sweep is already mandatory earlier in the sequence (stage 4), so the EOB itself does not re-require one; body-engulf default | `EngulfingMode=BODY`, `MinimumEngulfingBodyRatio=1.0` |
| 13 | **Fibo Circle** | Circle tool (1.893/2) around consolidation → KEY entry | Geometry not reproducible deterministically from the pages | Excluded from live logic in v1 | `UseFiboCircle=false` (inert) |
| 14 | **Fibo Storyline** | Custom retracement ladder + add-on entries, TP 35–57 RR | Objective entry/exit rules | Excluded from live logic in v1; production defaults use RR 2.0 | `UseFiboStoryline=false` (inert) |
| 15 | **Quasimodo (QML)** | Reversal pattern pages | Distinct programmable rule beyond sweep+CHOCH | v1: covered by sweep+CHOCH. **v2: implemented as `QMEngine` with an explicitly documented [SUPPLEMENTARY V2 RULE]** (L1/H1/H2 + confirmed neckline close, shoulder-return zone, SL beyond extreme — see V2_SETUP_FAMILIES.md); NOT claimed to be the PDF's definition. Off by default until tester-validated | `EnableQMSetup=false` |
| 16 | **Classic A / Classic V** | "Extreme of the swing; stronger with liquidity sweep" | Quantification | Covered by swing-extreme liquidity levels + sweep requirement; no separate module | — |
| 17 | **CRT / "SNR inside CRT is not good"** | One garbled sentence (p6) | Everything | Ignored — untranslatable fragment | — |
| 18 | **Session trade counting** | — | PDF says nothing about trade frequency | "Session" approximated as the configured trading window (one window/day in v1) | `MaximumTradesPerSession=1` |
| 19 | **Protected swing for CHOCH** | CHOCH labels at the latest LH/HL | Formal selection rule | Most recent confirmed unbroken external opposite swing | documented in spec §2 |

Decisions #4–#7, #9–#12, #18, #19 are **supplementary implementation rules** (required for determinism, not contradicting the PDF). #13/#14 are deliberate scope exclusions. #1 is an honest unknown.

### V2 additions (2026-07)

| # | Concept | Missing in PDF | Programmed decision | Config / default |
|---|---|---|---|---|
| 20 | Intraday S/R | The PDF has no deterministic S/R definition | Cluster of ≥N confirmed swing pivots within tolerance on M15/M30; close-through invalidation; dead anchors never rebuild. **[SUPPLEMENTARY V2 RULE]** | `SR*` inputs |
| 21 | Sweep for intraday families | Whether every setup needs a sweep | Sweep is mandatory ONLY for the sweep-reversal family; for RBS/SBR/OCL/EOB/SR/QM it is optional confluence (quality points) | family matrix in V2_SETUP_FAMILIES.md |
| 22 | HTF bias for intraday | PDF teaches the H1-anchored sequence only | Bias becomes context (ALIGNED/COUNTERTREND/NEUTRAL) for intraday families, never a global kill switch; Sniper keeps strict v1 behaviour | `AllowIntradayCounterTrend`, `AllowIntradayWhenHTFNeutral` |
| 23 | Intraday entry TF input | Draft asked for a separate IntradayEntryTimeframe | Intraday entry TF = `EntryTimeframe` (one entry clock; avoids duplicate engines and conflicting new-bar events). Context TFs configurable | `IntradayContextTimeframe1/2` |
| 24 | Quality thresholds | No basis for grade cutoffs | Descriptive grades (A+..C); gate OFF by default; thresholds deliberately not optimized to history | `UseQualityGate=false` |
