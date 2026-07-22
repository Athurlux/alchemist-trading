# AlchemistEA — Deterministic Strategy Specification

Source of truth: `Alchemist-concepts-in-forex-trading.pdf` (70 pages, "The Alchemist" by While Srp / White SNT, DeepL-translated from Thai).
Every rule below states the PDF basis, the exact programmed condition, and the inputs that control it. Anything not derivable from the PDF is marked **[SUPPLEMENTARY]** and is also listed in `AMBIGUITIES_AND_DECISIONS.md`.

All signal-forming rules use **closed candles only**. The forming candle is used exclusively for: live bid/ask, POI-touch monitoring, spread checks, position protection.

---

## 1. Confirmed swing detection (`SwingDetector.mqh`)

| Aspect | Definition |
|---|---|
| Input timeframe | per instance: `POITimeframe` (H1), `ConfirmationTimeframe` (M15), `EntryTimeframe` (M5) |
| Candle state | closed bars only; a pivot at bar C is confirmed after `SwingRightBars` bars right of C have closed |
| Wick or close | pivot price = wick extreme (high/low of bar C) |
| Pivot high rule | `high[C] ≥ high[C+1..C+left]` (left ties allowed) AND `high[C] > high[C-1..C-right]` (strict right) |
| Pivot low rule | mirror with lows |
| Confirmation timestamp | open time of the bar that closed `right` bars after C — stored, and downstream logic may never act earlier |
| External filter | swing is *external* if distance from the last confirmed opposite swing ≥ `max(MinimumSwingDistancePoints × point, MinimumSwingDistanceATR × ATR(14))`; otherwise flagged *internal* |
| Lookback | `SwingLookbackBars` (default 500) |
| Defaults | `SwingLeftBars=3`, `SwingRightBars=3`, `MinimumSwingDistanceATR=0.5` |
| Reason | The PDF's structure charts label only meaningful swings; the ATR filter reproduces "external" swings without a subjective judgement. **[SUPPLEMENTARY]**: the exact left/right counts are not in the PDF. |

## 2. Market structure — HH/HL/LH/LL, BOS, CHOCH (`StructureEngine.mqh`)

PDF basis: "Market Structure – SMC" pages (HH/HL/LH/LL diagrams with BOS and CHOCH labels).

- **Bullish BOS**: structure is bullish and a **closed** candle closes above the most recent unbroken confirmed external swing high by ≥ break buffer.
- **Bearish BOS**: mirror.
- **Bullish CHOCH**: structure is bearish (or transitional-after-bearish-CHOCH) and a closed candle closes above the **protected swing high** by ≥ buffer.
- **Protected swing selection**: the most recent confirmed, unbroken, external swing high (in a downtrend this is the latest LH). Documented choice; the PDF marks CHOCH at the latest LH/HL.
- Break buffer = `max(StructureBreakBufferPoints × point, StructureBreakBufferATR × ATR(14))`; default `0.05 × ATR`.
- `StructureBreakMode`: `CLOSE_ONLY` (default — a wick-only breach never breaks structure, it only marks the swing *swept*) or `WICK_AND_CLOSE` (both must exceed).
- **Displacement requirement** (default on): breaking candle body ≥ `MinimumDisplacementBodyATR × ATR` (default 0.5). PDF basis: every BOS example shows a large-bodied displacement candle.
- **Bias state machine**: `NEUTRAL → (BOS) → BULLISH/BEARISH`; a CHOCH sets `TRANSITIONAL` (direction remembered); a continuation break in the CHOCH direction promotes to the full trend; an opposite break is a new CHOCH.

## 3. IDM / valid pullback (`IDMEngine.mqh`)

PDF basis: "LIQUIDITY INDUCEMENT" pages (credit Warriors Trader): *IDM is a valid pullback; it shifts to each newer swing until cleared; BOS confirmation requires IDM*.

- IDM (bullish context) = the most recent **minor pivot low** (1-left/1-right, closed-bar confirmed) — the last valid pullback under price.
- IDM **cleared** when a bar's low trades through it (`IDMBreakMode=WICK`, default) or a candle closes through it (`CLOSE`), beyond `IDMBufferPoints`.
- IDM rolls forward: each newer minor pivot replaces the previous un-cleared IDM (exactly the PDF's "spread to the new swing" rule).
- FSM gate: with `UseIDMConfirmation=true` (default), an entry requires an IDM formed and cleared **at/after the liquidity-sweep confirmation**.
- `IDMMinimumPullbackBars`/`IDMMaximumPullbackBars` bound the pullback span. **[SUPPLEMENTARY]**: exact spans are not quantified in the PDF.

## 4. Higher-timeframe bias

- `BiasTimeframe` default `PERIOD_H1` (PDF final setups are anchored on H1 POI).
- Bias = the H1 structure engine's trend state, from completed candles only.
- `BIAS_NEUTRAL` and `BIAS_TRANSITIONAL` do not trade unless `AllowCounterTrendTrading=true` (default false; transitional then trades in the CHOCH direction).

## 5. H1 POI (`POIEngine.mqh`)

PDF basis: final setup pages "H1 POI / M1–M5 entry"; OCL pages; Engulfing OB pages.

Baseline (`POIMode=POI_LAST_OPPOSING_CANDLE`): after a confirmed H1 BOS/CHOCH, walk back from the breaking candle to the **last opposing candle** (bearish candle for a bullish break) — the displacement origin. Zone construction (`POIZoneMode`):

| Mode | Bullish zone |
|---|---|
| `ZONE_FULL_CANDLE` | [low .. high] of the opposing candle |
| `ZONE_BODY_ONLY` (default) | [min(o,c) .. max(o,c)] |
| `ZONE_OPEN_TO_EXTREME` | [low .. open] |
| `ZONE_OPEN_CLOSE_LEVEL` | OCL: open of the first displacement candle ± `OCLBandPoints` |
| `ZONE_CUSTOM_PERCENTAGE` | proximal `POICustomZonePercent`% of the candle range |

Lifecycle: `POIMaxAgeBars` expiry (default 72 H1 bars); touch counter; stale after `POIMaxMitigations` touches when `RequireFreshPOI`; invalidated by a closed candle through the distal edge + `POIInvalidationBuffer` (`InvalidatePOIOnCloseThrough=true`).
`POI_MANUAL_CHART_OBJECT`: user rectangle named `ALCH_MANUAL_POI_BUY` / `_SELL`.

**OCL definition [interpretation]**: the PDF draws OCL at the open/close boundary where the HTF displacement leaves the base ("P-P pattern in HTF; in LTF there is an order block"). Programmed as: *open price of the first displacement candle after the last opposing candle*, extended ±`OCLBandPoints`. Recorded in AMBIGUITIES.

## 6. Liquidity & sweeps (`LiquidityEngine.mqh`)

Sources (independently switchable): confirmed swing highs/lows (confirmation TF), equal highs/lows (two swings within `EqualLevelTolerancePoints`), previous-day H/L, previous-week H/L, Asia high/low.

**Bullish sweep** (buy setup): a closed entry-TF bar's low breaches a sell-side level by ≥ `max(LiquiditySweepMinimumPoints × point, LiquiditySweepMinimumATR × ATR)`; with `SweepReclaimRequired=true` (default) a closed bar within `SweepReclaimBars` must close back **above** the level (same-bar reclaim counts). The level must lie within `LiquiditySweepMaximumDistanceFromPOI` points of the active POI. The sweep wick extreme is stored (stop-loss anchor). Bearish sweep is the mirror.

PDF basis: liquidity-sweep annotations on the Engulfing OB, Classic V/A and final setup pages; Asia-sweep pages.

## 7. Asia range (`SessionEngine.mqh`, optional)

`UseAsiaRange=false` by default. Range = high/low of M5 closed bars between `AsiaStart`/`AsiaEnd` (strategy clock), rebuilt once per strategy day after the session ends, never mixing dates; midnight-crossing sessions supported. The PDF gives Thai-broker session times without a timezone reference, hence the configurable clock (`SessionClockMode`: SERVER / UTC / CUSTOM_OFFSET / NEW_YORK with US-DST). The panel always shows both server and strategy time.

## 8. Quarterly Theory (`QuarterlyTheoryEngine.mqh`, optional)

PDF basis: QT pages — Q1 A, Q2 M, Q3 D, Q4 X; AMDX/XAMD examples; daily quarters = Asia/London/NY-AM/NY-PM; 90-minute microcycles; the "Daye Quarterly Theory" indicator screenshot.

- Generic cycle engine: quarter = position inside a cycle of `CycleMinutes` from a configurable anchor (`QTAnchorHour:Minute`, strategy clock). Modes: DAILY (24h/4), SESSION (6h/4 = 90-min quarters), NINETY_MINUTE (90m/4), CUSTOM.
- **Filter only**: QT can block an otherwise-valid setup (`AllowedEntryQuarters`, default "3" = Distribution, matching the PDF's Q3-entry examples); it never creates a trade.
- `RequireManipulationBeforeDistribution=true`: an entry in Q3/Q4 requires that Q2 price exceeded either extreme of Q1's range this cycle (objective manipulation evidence). **[SUPPLEMENTARY]** definition — the PDF shows but does not quantify "manipulation".
- Disabled by default (`UseQuarterlyTheory=false`) because the PDF's clock reference is uncertain.

## 9. SMT divergence (`SMTEngine.mqh`, optional)

PDF basis: SMT pages with the pair list (XAUUSD–XAGUSD, EURUSD–GBPUSD, AUDUSD–NZDUSD, EURJPY–GBPJPY, AUDJPY–NZDJPY, EURCAD–NZDCAD, USDJPY–USDCHF) and "SMT × QT" Q1–Q2 divergence → Q3 entry examples.

- Bullish SMT (positive relation): primary prints a lower pivot low while the companion's time-matched pivot (± `SMTMaximumTimeDifferenceBars` bars) fails to print a lower low. Bearish is the mirror on highs. `SMT_INVERSE` flips the companion comparison.
- Swings matched **by time**, never by index. Missing companion symbol/history: logged, module degrades; blocks only when `RequireSMTConfirmation=true` (default false).
- Broker suffix supported via `CompanionSymbolSuffix`.

## 10. Trendline Key (`TrendlineEngine.mqh`, optional)

PDF basis: 6 bearish + 6 bullish TL patterns; "the trendline must have been tested twice; on the third test we enter".

- Line anchored on the two most recent confirmed pivots of the proper type (lows for bullish TL). Anchors are immutable — never redrawn with future pivots; drawn line and signal value are the same projection.
- Third touch: a closed bar's wick comes within `max(TrendlineTouchTolerancePoints × point, TrendlineTouchToleranceATR × ATR)` of the projected line; with `RequireRejectionAtThirdTouch=true` the bar must close back on the trend side.
- A close through the line beyond tolerance breaks the line (unless `AllowBrokenTrendline`).
- Gate: with `UseTrendlineKey=true`, entries require a confirmed third touch at/after the sweep. Default off.

## 11. Entry zones — OCL / RBS / SBR / Engulfing OB (`EntryZoneEngine.mqh`)

Built from the confirmed LTF structure shift:

- **EOB**: last opposing candle before the shift, where the shift candle engulfs it (`EngulfingMode`: BODY default / FULL_RANGE) or shift body ≥ `MinimumEngulfingBodyRatio ×` opposing body. Zone = opposing candle body-to-extreme (bullish: [low .. body-high]).
- **OCL**: open of the first displacement candle ± `OCLBandPoints`.
- **RBS/SBR**: the broken LTF structure level ± `BreakRetestTolerancePoints` — RBS after a bullish break, SBR after a bearish break. A level is only RBS/SBR **after** a confirmed close through it (the structure event itself).
- `EZ_BEST_CONFLUENCE` (default): EOB → OCL → RBS/SBR priority.
- Zone expires after `min(EntryZoneExpiryBars, MaximumRetestBars)` entry-TF bars.

PDF basis: SBR/RBS pages ("breaker block"), Engulfing OB pages ("liquidity sweep ⇒ stronger OB"), OCL pages, final setups ("M5 Shift / IDM / Key OCL", "Key SBR").

## 12. Entry sequence (the state machine)

**Buy** (sell = exact inverse), enforced in `SetupStateMachine.mqh`:

1. H1 bias bullish (closed candles).
2. Fresh bullish H1 POI active.
3. Price touches the POI (tick-level monitoring; the only tick-level trigger).
4. Sell-side liquidity sweep confirmed (closed bar, §6) at/after the touch.
5. Bullish LTF CHOCH/BOS confirmed by a closed candle at/after the sweep.
6. IDM condition satisfied (§3) — skipped if disabled.
7. Entry zone built (§11); price retraces into it (closed bar touch) for market entry, or a limit order is placed at the configured zone level.
8. Optional session / QT / SMT / trendline filters pass.
9. Spread, stop-level, freeze-level, margin checks pass.
10. Risk sizing passes (never forcing min-lot beyond risk).
11. One order submitted (idempotent per setup ID).

Invalidation at any stage: POI dies → setup dies; closed candle beyond the sweep extreme → setup dies; per-stage bar timeouts (`POIActiveTimeoutBars`, `SetupExpiryBars`, zone expiry); cooldown (`CooldownBars`) after completion/invalidation. Old sweeps/shifts are never reused (each event must confirm at/after its predecessor's timestamp).

## 13. Stop-loss

Default `SL_MAX_OF_PROTECTIVE_LEVELS`: buy SL = `min(sweep extreme, entry-zone low, POI low) − buffer` (the widest = most protective of the three invalidation anchors), buffer = `max(StopBufferPoints × point, StopBufferATR × ATR)`. Alternative modes per input. Bounds: reject when stop < `MinimumStopATR × ATR` or > `MaximumStopATR × ATR`. Broker stop/freeze levels validated pre-send. Stops are never widened after entry.

## 14. Take-profit

Default `TP_FIXED_RR` with `TargetRiskReward=2.0`, `MinimumAcceptedRR=1.5`. `TP_EXTERNAL_LIQUIDITY`/`TP_PREVIOUS_HIGH_LOW`: nearest un-swept opposing liquidity level, accepted only if ≥ `MinimumAcceptedRR`, else fixed-RR fallback. Partial close (`PartialTakeProfitEnabled`) only executes when both the closed and the remaining volume are broker-valid; impossible partials fall back to the single target (logged once). The PDF's 35–57 RR examples are explicitly **not** the production default.

## 15. Risk sizing

See `RiskManager.mqh` and INPUT_REFERENCE. Process: desired risk money → loss-per-lot via `OrderCalcProfit` (+ commission estimate) → raw volume → normalize **down** to `SYMBOL_VOLUME_MIN/MAX/STEP` → recompute actual loss → reject if loss > risk × (1 + `MaximumRiskOvershootPercent`%). If raw volume < broker minimum and the minimum would exceed tolerance: **skip the trade** (`SkipIfMinimumLotExceedsRisk=true`, default) with `MINIMUM_LOT_EXCEEDS_RISK`. No hardcoded pip values; cent accounts work through account-currency maths automatically.

## 16. "TS" — unresolved

The final setup pages list "LIQUIDITY / TS / TL / QT" and mark `[TS]` in FIBO Storyline diagrams, but the PDF never defines TS. It is recorded as unresolved; `UseTSFilter` exists as a placeholder and **must remain false** (OnInit rejects `true`). No trading logic was invented for it.

## 17. Fibo Circle / Fibo Storyline — analysis-only

The PDF describes a Fibonacci circle (levels 1.893/2) around consolidations and a custom retracement ladder (0.109, 0.127, 0.145, 0.214, 0.232, 0.25, 0.618, 0.636, 0.654, 0.786, 0.804, 0.822) with very large RR targets. No complete, defensible entry rules are derivable, so both are disabled by default and excluded from live entry logic in v1 (`UseFiboCircle`/`UseFiboStoryline` are inert placeholders).


## 18. V2 — Intraday setup families

V2 adds an intraday opportunity engine that trades RBS/SBR continuation, OCL
retest, EOB reaction, sweep reversal, deterministic S/R reaction and (as an
explicitly supplementary rule) Quasimodo, on the entry TF plus M15/M30
context, WITHOUT requiring the full §12 Sniper sequence. The Sniper sequence
itself is unchanged and remains the only trade source when
`EnableIntradayEngine=false`. Family-mandatory vs optional rules, HTF context
classification (aligned/countertrend/neutral), touch entry, structural
invalidation, supersession, normalized quality scoring and setup-intelligence
logging are specified in `V2_SETUP_FAMILIES.md` and
`V2_TOUCH_ENTRY_AND_INVALIDATION.md`.
