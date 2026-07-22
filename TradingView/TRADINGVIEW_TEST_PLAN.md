# Alchemist TradingView Indicator — Test Plan

Manual + replay verification plan for `AlchemistIndicator.pine` v1.0.0.
Run the suite on each of: **EURUSD, GBPUSD, XAUUSD (OANDA/FXCM), US100 /
NAS100USD / USTEC equivalent (e.g. CAPITALCOM:US100 or PEPPERSTONE:NAS100),
BTCUSD (e.g. COINBASE:BTC-USD or BINANCE:BTCUSDT)** — whichever tickers your
TradingView plan provides. Do **not** retune inputs per symbol to force
signals; the same defaults must load everywhere.

Recommended baseline chart for all tests: **M5 chart**, defaults
(HTF 60 / Conf 15 / Entry 5), timezone set per broker comparison target.

## 1. Compilation & loading

| # | Test | Steps | Pass criteria |
|---|---|---|---|
| T01 | Pine compilation | Paste the script into the Pine Editor, Save | Compiles with no errors on Pine v6 |
| T02 | Historical chart loading | Add to an M5 EURUSD chart with full history | No runtime errors; dashboard renders; historical POIs/structure labels appear; loading completes in seconds |
| T03 | Long historical datasets | Load the deepest history the plan allows (≥ 20k bars); scroll to the oldest bars | No `array index out of bounds`, no stack/timeout errors; oldest ~`left+right` bars simply produce no pivots (documented warmup) |

## 2. Real-time & repaint safety

| # | Test | Steps | Pass criteria |
|---|---|---|---|
| T04 | Real-time bar processing | Watch a live M5 chart across ≥ 3 entry-TF closes | State/dashboard only change on bar closes; no mid-bar signal appears |
| T05 | Chart refresh | Note all visible signals/labels; press F5 | Every confirmed signal, BOS/CHOCH label, sweep label and POI box reappears identically — nothing disappears or moves |
| T06 | Closed-bar confirmation | Trigger a setup in replay; pause mid-bar on the would-be signal bar | No signal until the bar closes; the signal appears exactly at close |
| T07 | HTF non-repainting | On an M5 chart, compare live HTF BOS/CHOCH events against the same events after a refresh and against an M15 chart of the same script | Event bars identical in all three views (±1 chart bar visibility latency only) |
| T08 | Replay mode | Bar Replay from ≥ 2 weeks back, step through a full setup | The state sequence advances IDLE → … → ENTRY_READY → signal → COOLDOWN with no skipped stages; replay result equals the historical result on the same bars |

## 3. Multi-timeframe & symbol handling

| # | Test | Steps | Pass criteria |
|---|---|---|---|
| T09 | Timeframe switching | Switch the chart through M1 → M5 → M15 → H1 with default inputs | No errors. On M15/H1 the dashboard shows "Repaint protection: DEGRADED: chart TF > entry TF"; on M1/M5 it shows OK; historical signal bars on M1 and M5 match |
| T10 | Symbol switching | Rotate through all five test symbols on one chart | State machine resets per symbol (no state bleed); no `mintick`/pip assumptions break (XAUUSD and US100 draw sane zone widths) |
| T11 | Timeframe-input validation | Set Entry TF = 15, Conf = 60, HTF = 5 (inverted) | Indicator still runs without lookahead errors; document that (unlike the EA's OnInit) Pine cannot hard-reject it — verify behaviour is merely degraded, not repainting |

## 4. Engine-level behaviour

| # | Test | Steps | Pass criteria |
|---|---|---|---|
| T12 | Duplicate-signal prevention | Let a setup confirm; watch subsequent bars | Exactly one Long/Short alert + one Entry/SL/TP set per setup ID; state goes to COOLDOWN and re-arms only after `CooldownBars` |
| T13 | Setup expiry | In replay, find a sweep that never leads to a shift within `SetupExpiryBars` (36) | `SETUP_EXPIRED` appears as Last reject; state → COOLDOWN; debug label records the transition |
| T14 | POI invalidation | Find a POI where price closes through the distal side + buffer on the POI TF | POI box turns invalidated (gray); any in-flight setup dies with `POI_INVALIDATED` |
| T15 | POI mitigation | Find a POI touched more than `POIMaxMitigations` (2) separate visits | Invalidated as "fully mitigated"; multiple bars resting inside the zone count as ONE visit |
| T16 | Sweep invalidation / reclaim window | Find a breach with no reclaim close within `SweepReclaimBars` (3) | No sweep label; no LIQUIDITY_SWEPT transition. Also verify a same-bar reclaim close **does** confirm |
| T17 | Sweep-extreme violation | After a confirmed sweep, find a close beyond the sweep extreme | Setup dies with `SETUP_EXPIRED: close below/above sweep extreme` |
| T18 | State reset | After any invalidation, count entry-TF bars until IDLE | Exactly `CooldownBars` (6) bars of COOLDOWN, then IDLE |
| T19 | IDM gating | Enable debug; find a shift where the IDM has not been wick-cleared since the sweep | State holds at LTF_STRUCTURE_SHIFT_CONFIRMED with `IDM_NOT_CONFIRMED` until a clear at/after the sweep confirm time |
| T20 | Entry-zone expiry | Market entry method; price never retraces within `min(EntryZoneExpiryBars, MaximumRetestBars)` | `ENTRY_ZONE_NOT_REACHED: entry zone expired`; zone box stops at its expiry time |

## 5. Filters, sessions, alerts, objects

| # | Test | Steps | Pass criteria |
|---|---|---|---|
| T21 | Alert duplication | Create all 9 static alerts + one `alert()` webhook; run a signal in real time | Each event fires once per occurrence; JSON is valid (paste into a JSON validator) and field values match the on-chart label |
| T22 | Missing SMT companion | Enable SMT with an invalid/empty companion; then with Require SMT on | Dashboard shows "no companion set"/"NO DATA"; optional SMT never blocks; required SMT blocks with `SMT_NOT_CONFIRMED` — never a fabricated pass |
| T23 | Weekend / session boundary | Load FX across a weekend gap and BTCUSD (24/7); enable Asia range | No crash on the gap; Asia boxes appear once per day; FX Monday ranges don't mix Friday data (bar-window membership) |
| T24 | Timezone changes | Switch the timezone input UTC → America/New_York → Etc/GMT-2 with the trading window on | Window open/closed flips accordingly on the dashboard; QT quarters shift with the anchor clock; no repaint of past signals (filters only affect new signals) |
| T25 | QT filter | Enable QT, allowed quarters "3", require manipulation | With debug on: entries blocked in Q1/Q2/Q4 (`QT_BLOCKED`), and in Q3 without Q2 manipulation evidence |
| T26 | Trading-window filter | Enable the window, set it to exclude the current time in replay | `SESSION_BLOCKED` at ENTRY_READY; signal fires when the window reopens (if the setup hasn't expired) |
| T27 | Object-limit management | Force heavy drawing (show everything, long history, small `Max historical drawing objects`) | Oldest POI/zone boxes and signal lines are deleted first; chart never errors on object limits |
| T28 | Debug mode | Toggle debug on | Transition labels show old→new state, reason and setup ID; Data Window shows FSM state, bars-in-state, cooldown, biases, POI active, last RR |

## 6. EA comparison protocol (parity audit)

1. Run AlchemistEA in the MT5 Strategy Tester ("Every tick based on real
   ticks") in SIGNAL_ONLY or DRY_RUN on symbol X with `WriteCSVLog=true`.
2. On TradingView, pick the closest-matching ticker, set the timezone input
   to the broker server clock, defaults otherwise, M5 chart, debug on.
3. For each EA CSV decision row, find the same bar time on TradingView and
   compare: state transitions, sweep source/level, shift type, zone kind,
   entry/SL/TP, reject codes.
4. Classify every mismatch against `PARITY_AND_LIMITATIONS.md` (expected
   classes: B1 touch latency, B2 spread/close entry deltas, B14 feed
   differences). Anything outside those classes is a defect — file it.

Acceptance for the suite: T01–T28 pass on all five symbols, and every
comparison mismatch in §6 maps to a documented limitation class.
