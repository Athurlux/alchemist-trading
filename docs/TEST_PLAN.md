# AlchemistEA — Test Plan

## 0. Compilation

Environment note: this repository was authored in a Linux devcontainer without
MetaEditor; **compilation has NOT been run here** (stated honestly). Compile with:

1. Copy `trading/MQL5/Experts/AlchemistEA` → `<Terminal>/MQL5/Experts/AlchemistEA`
2. Copy `trading/MQL5/Include/Alchemist`   → `<Terminal>/MQL5/Include/Alchemist`
3. Copy `trading/MQL5/Scripts/AlchemistTests` → `<Terminal>/MQL5/Scripts/AlchemistTests`
4. MetaEditor → open `AlchemistEA.mq5` → Compile (F7). Or CLI:
   `metaeditor64.exe /compile:"MQL5\Experts\AlchemistEA\AlchemistEA.mq5" /log`
5. Zero errors AND zero warnings is the acceptance bar. Compile each test
   script the same way.

## 1. Script-based deterministic tests (run on a demo-connected terminal)

| Script | Covers |
|---|---|
| `TestVolumeNormalization` | down-rounding, min/max clamp, 0.1-min-lot broker, 0.25 step, integer lots, zero/negative/degenerate inputs, float noise |
| `TestRiskCalculation` | OrderCalcProfit availability + linearity; $10/$100/$1k/$10k risk-money scenarios (0.5%); narrow/wide stops; skip-when-min-lot-exceeds-risk; commission inclusion; fixed-lot absolute ceiling |
| `TestSwingDetection` | pivot high/low on synthetic series; strict-right/tie-left rules; wing-boundary cases; 1-wing (IDM) pivots; flat series |
| `TestStructureDetection` | bullish/bearish break under CLOSE_ONLY vs WICK_AND_CLOSE; wick-only false break; buffer edges; exact-level rejection |
| `TestSessionConversion` | trading windows incl. midnight crossing and 24h; QT quarters for daily and 90-minute cycles; pre-anchor rollback; cycle-start consistency |
| `TestIntradayRBSSBR` (v2) | bullish break -> RBS zone / bearish -> SBR; level/tolerance; placement maths; fresh-setup-only via supersession; newer structure supersedes; deterministic IDs |
| `TestIntradayOCL` (v2) | OCL = first displacement candle open; unknown break time rejected; all-directional-leg fallback |
| `TestIntradayEOB` (v2) | body/full-range engulf; EOB zone bounds; non-engulfed last opposing candle rejects |
| `TestSupportResistance` (v2) | pivot clustering, touch counts, seed tolerance, zone padding, degenerate inputs |
| `TestQMDetection` (v2) | full L1/H1/H2 + confirmed neckline close required; buffer; no higher-high -> no QM; insufficient pivots rejected |
| `TestSetupQuality` (v2) | disabled QT/SMT/IDM removed from denominator (N/A != FAILED); renormalization when enabling; validity independent of score; grades |
| `TestTouchEntry` (v2) | **critical touch test**: armed before touch, the touching TICK executes (no candle close); BUY on ASK / SELL on BID; no duplicate execution; consumed entry rejected + dead forever |
| `TestSetupInvalidation` (v2) | **critical supersession + target-before-entry tests** (SELL 3350/TP 3345 scenario); opposite structure; TF isolation; stale events ignored; age expiry; no resurrection |
| `TestSetupRouter` (v2) | duplicate/dead rejection; same-direction confluence; same-family supersession; opposite-vs-commitment priority; sniper overlap; capacity |
| `TestPendingLifecycle` (v2) | submit bookkeeping; fill/removal reconciliation by ticket; invalidation cancels own pending; restart never duplicates (stale ticket -> CANCELLED + dead id); fresh VALIDATED survives restart |

Run each on: a 5-digit FX pair (EURUSD), a 3-digit JPY pair (USDJPY), gold
(XAUUSD), and one suffixed symbol (e.g. `EURUSD.m`) — the risk script reads the
live symbol spec, so this covers tick-size/tick-value variation. Also run
`TestRiskCalculation` on a symbol with 0.1 minimum lot if the broker has one.

## 2. Strategy Tester matrix

Baseline config: model **Every tick based on real ticks**, variable spread,
deposit 1000 USD, leverage 1:100, `SessionClockMode=CLOCK_SERVER_TIME`,
commission set to the broker's real value (also mirror it in
`EstimatedCommissionPerLotRoundTurn`).

| # | Scenario | What to verify |
|---|---|---|
| T1 | EURUSD M5, 6 months, MODE_AUTOTRADE, defaults | trades only after complete sequences; journal shows state transitions in order; no duplicate orders |
| T2 | Same period, MODE_DRY_RUN | identical setup detections, zero orders, hypothetical requests logged |
| T3 | Deposit **10 USD**, defaults | every skipped entry logs `MINIMUM_LOT_EXCEEDS_RISK`; **zero** trades whose expected loss exceeds 0.5%×(1+5%) |
| T4 | Deposit 10 USD, `Alchemist_Small_Account.set` | same guarantee under the small-account preset |
| T5 | XAUUSD, `Alchemist_XAUUSD_Conservative.set` | stop/freeze-level rejections handled; spread-fraction filter active |
| T6 | USDJPY (3-digit) | sizing correct (no pip-value assumptions) |
| T7 | `EntryMethod=ENTRY_LIMIT_AT_ZONE_MIDPOINT` | pendings placed once, expire after `PendingOrderExpiryBars`, cancelled on POI invalidation |
| T8 | `PartialTakeProfitEnabled=true`, min-lot-sized positions | impossible partials logged once, single target used |
| T9 | Daily-loss day (force with high risk% on purpose in a sandbox run) | `DAILY_LIMIT_REACHED` lock, no further entries that strategy day |
| T10 | Optimization: only `TargetRiskReward` (1.5–3), `MinimumDisplacementBodyATR` (0.3–0.8), `POIMaxAgeBars` (48–96) | OnTester score behaves (0 for <20 trades / DD≥30%); do NOT optimize visual/risk/execution inputs |

Classification for optimization: **structural** = structure/POI/liquidity/IDM
inputs; **risk** = RiskPercent etc. (fixed by policy, never optimized);
**execution** = spread/retry (never optimized); **visual** = never optimized.

## 2b. V2 Strategy Tester configurations

Model **Every tick based on real ticks**. Primary: XAUUSD M5 with
`Alchemist_XAUUSD_Intraday.set`; also EURUSD M5 and GBPUSD M5 (points-scaled
tolerances reduced accordingly). Cover trending, ranging, high-volatility and
quiet periods. The acceptance goal is CORRECT BEHAVIOUR, not profit.

| # | Configuration | Verify |
|---|---|---|
| V2-A | Legacy Sniper only (`Alchemist_Legacy_Sniper.set`) | v1-equivalent behaviour; zero intraday activity |
| V2-B | Intraday only (Sniper starves: `AllowCounterTrendTrading=false` + neutral H1 period) | families trade independently of H1 POI |
| V2-C | Sniper + Intraday | router prevents duplicate/opposite conflicts; no double order for one market idea |
| V2-D | Signal only | alerts + journal rows, zero orders |
| V2-E | Dry run | full validation + logged requests, zero orders |
| V2-F | $10 deposit | MINIMUM_LOT_EXCEEDS_RISK skips are CORRECT results; no forced min lot |
| V2-G/H | countertrend disabled / enabled | context gate honoured; risk multiplier applied when enabled |
| V2-I | quality gate disabled (default) | valid B/C setups execute; scores journaled |
| V2-J | pending-limit touch mode | one pending per setup; cancelled on invalidation/supersession; server expiry honoured |
| V2-K | market-on-tick touch mode | entry on the touching tick, never on bar close; BUY at ask / SELL at bid |
| V2-L | trade-count | with the intraday preset, >2 sequential valid setups execute in one day when protection allows; never forced to 5 |

For every run inspect: trade family + quality in the setups CSV, entry
timing vs zone touch, SL/TP vs plan, duplicates (none), pending cancellations
with reasons, supersession chains, drawdown, MFE/MAE columns.

## 3. Live-demo checks (manual)

- Restart mid-setup → state restored or cleanly reset (journal says which).
- Restart with open position → adopted into POSITION_MANAGEMENT; BE/trailing continue.
- Restart with pending order → adopted; expiry still honoured.
- Kill terminal during ORDER_SUBMITTED → on restart no duplicate submission (idempotency memory + ticket validation).
- Manual position on the same symbol → EA blocks (`MANUAL_POSITION_BLOCK`), never touches it.
- Panel buttons affect only EA orders/positions; EMERGENCY OFF cancels pendings and blocks new trades.
- Companion symbol absent → SMT degrades with a warning; with `RequireSMTConfirmation=true` setups block with `SMT_NOT_CONFIRMED`.
- Weekend/market-closed → `MARKET_CLOSED`/no-quote rejections, no crash-loop.

## 4. Time handling

- `CLOCK_NEW_YORK_TIME` across a US DST boundary (2nd Sun Mar / 1st Sun Nov): Asia range and QT quarters shift by one hour exactly once.
- Asia session crossing midnight (e.g. 21:00–02:00): range never mixes two dates (T-plan: set window, verify `AsiaRangeDate`).
- Daily/weekly protection anchors roll exactly at strategy midnight / Monday 00:00 strategy time.

## 5. Backtest integrity protocol

IN-SAMPLE: first 60% of the period → parameter selection (structural only).
OUT-OF-SAMPLE: last 40% untouched until final. FORWARD: tester forward mode ≥
25%. Then LIVE DEMO ≥ 4 weeks, then LIVE SMALL CAPITAL. Metrics to record per
phase: trades, win rate, avg win/loss, expectancy, profit factor, max
equity/balance DD, consecutive wins/losses, average/median R, exposure time,
long/short and session breakdown (from the CSV decision log). A result whose
profit is >50% attributable to one trade is rejected (mirrors the OnTester
penalty).
