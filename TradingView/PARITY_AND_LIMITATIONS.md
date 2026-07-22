> **PARITY STATUS (v2, 2026-07): OUTDATED.** The MQL5 EA moved to v2
> (intraday setup families, touch execution, setup router). This indicator
> still mirrors the v1 Sniper logic only. The MQL5 EA is the production
> source of truth; TradingView parity will be updated after v2 is validated.

# Alchemist TradingView Indicator — Parity & Limitations

Companion to `AlchemistIndicator.pine` v1.0.0. Source of truth: the MQL5
implementation under `trading/MQL5/` and `trading/docs/` (priority order:
AMBIGUITIES_AND_DECISIONS → STRATEGY_SPECIFICATION → SetupStateMachine.mqh →
engine code → INPUT_REFERENCE/EA defaults).

Every entry states: the MQL5 behaviour, the Pine limitation, the chosen Pine
approximation, and the likely effect on signal parity.

---

## 1. The multi-timeframe confirmation method (read this first)

All non-chart-timeframe data is fetched with the **confirmed-bar pattern**:

```pine
request.security(syminfo.tickerid, tf, [open[1], high[1], low[1], close[1], time[1]],
                 lookahead = barmerge.lookahead_on)
```

`expr[1]` + `lookahead_on` returns the **last closed bar** of `tf` at every
chart bar, with identical values historically and in real time. This is the
canonical non-repainting request: the offset guarantees no forming-bar data
is ever read, and the lookahead flag only "looks ahead" to data that is
already closed, so history can never contain information that was unknowable
in real time. Each fetched bar is appended once (deduplicated by open time)
to a bounded chronological array (`Feed`), and every engine operates on those
arrays exactly like the MQL5 engines operate on `CopyRates` output of closed
bars. `barstate.isconfirmed` is deliberately **not** relied on for MTF data —
it only describes the chart bar, not the requested timeframe.

Consequence: an event on a closed entry-TF bar becomes visible on the **next
chart bar** at the latest (on the same chart bar when chart TF ≥ entry TF).
The EA sees it at the first tick after the bar closes. This is a sub-bar
latency difference only; it cannot change which bar an event belongs to.

## 2. Feature classification

### A. Full parity possible (implemented 1:1 on closed-bar data)

- Swing detection (left ties allowed / right strict, right-bar confirmation
  delay, confirmation timestamps, external ATR/points filter, 400-swing cap).
- Structure engine (reference = most recent unbroken external swing,
  close-only vs wick-and-close breaks, break buffer, displacement body
  ≥ `MinimumDisplacementBodyATR × ATR(14)`, BOS/CHOCH via the
  NEUTRAL/BULLISH/BEARISH/TRANSITIONAL bias machine with direction memory,
  wick-only breach ⇒ swing marked swept, one event slot with consume
  semantics, duplicate-event prevention by bar).
- IDM engine (minor 1/1 pivot, clear-by-wick/close ± buffer, roll-forward,
  clears checked before new pivots, `ConfirmedFor(direction, since-sweep)`).
- POI engine (last opposing candle before the displacement of a confirmed
  HTF event, all 5 zone modes, expiry, visit-counted mitigation, distal
  close-through invalidation ± buffer, creation gated on FSM stage,
  HTF event kept un-consumed until a POI is successfully built).
- Liquidity engine (SWING/EQL/PDH/PDL/PWH/PWL/ASIA_H/ASIA_L pools, minimum
  breach in points/ATR, POI-proximity bound, reclaim-close requirement with
  `SweepReclaimBars` window and deeper-extreme tracking, swept-state
  persistence onto source swings, `NearestTarget` for liquidity TPs).
- Entry zones (EOB with body/full-range engulfment or body-ratio test on the
  LAST opposing candle only, OCL band at the first displacement candle open,
  RBS/SBR at the broken level ± tolerance, BEST_CONFLUENCE priority
  EOB → OCL → RBS/SBR, `min(EntryZoneExpiryBars, MaximumRetestBars)` expiry).
- The 16-state setup FSM with the exact MQL5 state names, stage order,
  timestamp-ordering guards (stale events unusable), sweep-extreme
  violation exit, per-stage timeouts, cooldown, and setup-ID format
  (`B|S` + 3-char symbol prefix + POI source time + sweep time).
- SL/TP price logic (all 6 SL modes incl. `MAX_OF_PROTECTIVE_LEVELS` =
  widest of sweep extreme / zone edge / POI edge − buffer; min/max stop
  bounds in ATR with the same reject-vs-invalidate split; fixed-RR target;
  liquidity-target modes with fixed-RR fallback and `MinimumAcceptedRR`).
- QT engine (identical `QuarterOf` arithmetic, Q1-range tracking, Q2
  manipulation evidence, allowed-quarters CSV, filter-only role).
- Trendline Key (immutable anchors on the two most recent confirmed pivots,
  bars-between bounds, tolerance in points/ATR, optional rejection close,
  break-by-close, third-touch gate since sweep).
- SMT (wing-2 mini pivots strict toward newer bars, time-based pivot
  matching within N bars, positive/inverse relations, per-symbol tick-size
  tolerance, fail-open when optional / fail-closed when required and data
  is missing — never fabricated confirmation).

### B. Approximate parity (documented deltas)

| # | Topic | MQL5 behaviour | Pine approximation | Likely effect on parity |
|---|---|---|---|---|
| B1 | **POI touch** | Tick-level: `OnTick` moves WAITING_FOR_POI_TOUCH → POI_ACTIVE the instant bid/ask enters the zone; a sweep confirming on the touch bar is rejected because its confirm time (bar open) predates the touch tick | Touch detected when a **closed entry-TF bar's range** overlaps the zone; touch time = bar open + 1 s so a same-bar sweep is still rejected (preserves EA ordering) | Touch registers up to one entry bar later; the POI-active timeout starts up to one bar later. Rarely shifts a setup by one bar; never invents one |
| B2 | **Market entry reference** | `SYMBOL_ASK`/`BID` at signal time (spread-aware) | Close of the signal entry-TF bar (indicators have no tape/spread) | Entry/SL/TP differ by spread + intrabar drift of the final bar; RR and stop-bound checks may flip on marginal setups |
| B3 | **Max-entry-distance guard** | Live ask/bid vs zone edge | Entry-TF close vs zone edge | Same magnitude as B2 |
| B4 | **Strategy clock** | SERVER / UTC / UTC+n / New-York-with-DST clocks; server offset auto-derived | One IANA timezone input applied to bar timestamps (TradingView has no broker-server clock) | Session/Asia/QT windows match only when the input matches the broker clock; NY DST is handled by using "America/New_York" |
| B5 | **Asia range construction** | M5 closed bars between start/end on the strategy clock, rebuilt once per strategy day | Accumulated over entry-TF closed bars whose open time falls in the window; completes on the first bar outside it | Identical for the default M5 entry TF when the timezone matches; with M1/M3 entry the range is finer/equal |
| B6 | **"Points"** | `SYMBOL_POINT` per broker symbol | `syminfo.mintick` | Identical on most FX/metals/crypto feeds; differs where a broker's point ≠ TV mintick (e.g. some index CFDs) — retune point-based inputs per symbol |
| B7 | **Price normalisation** | Broker `SYMBOL_TRADE_TICK_SIZE` | `syminfo.mintick` rounding | Sub-tick display differences only |
| B8 | **ATR warmup** | `iATR` Wilder with SMA seed over full broker history | Same formula, but seeded from the first bars the chart's history provides | ATR values converge after ~5× period bars; earliest-history signals can differ |
| B9 | **Warmup depth** | EA scans `SwingLookbackBars` (500) on init, backfilling confirmation times | Feeds build incrementally from the start of the chart's loaded history (bounded 600 bars/feed) | First ~`left+right` bars of history produce no pivots; deep-history coverage depends on the TV plan's bar limit |
| B10 | **Chart TF > entry TF** | n/a (EA always sees every entry-TF bar) | `request.security` to a *lower* TF returns only the last closed bar per chart bar, so intermediate entry bars are skipped | **Degraded mode** — the dashboard flags it. Keep chart TF ≤ entry TF for full fidelity |
| B11 | **IDM pullback-span inputs** | `INPUT_REFERENCE`/spec say `IDMMin/MaxPullbackBars` bound the span, but `IDMEngine::DetectMinorPivots` never applies them — a genuine spec-vs-code conflict | Pine mirrors the **code** (no span filter) so signals match the EA's actual CSV logs; the inputs are therefore not exposed | None vs the real EA; a delta vs the written spec, recorded here per the source-priority rules |
| B12 | **Signal consumption** | Mode-dependent: AUTOTRADE proceeds to orders; SIGNAL_ONLY logs the signal then invalidates the setup into cooldown | Always the SIGNAL_ONLY path: signal → alert/draw → setup consumed → cooldown | Matches SIGNAL_ONLY exactly; vs AUTOTRADE the indicator can re-arm sooner than an EA holding a position |
| B13 | **Sub-bar event latency** | Events actionable at the first tick after the source-TF bar closes | Events actionable at the close of the chart bar that first sees the closed source bar | ≤ 1 chart bar of latency; no bar-assignment differences |
| B14 | **Data feed** | Broker MT5 candles | TradingView feed for the chosen ticker | Different OHLC prints (weekend handling, session templates, DST, feed vendor) can flip marginal pivots/sweeps — the dominant real-world source of divergence; compare on the closest-matching TV symbol |
| B15 | **Alert transport** | Terminal/push/email via `Logger` | `alertcondition()` (9 static) + `alert()` JSON | Content parity for the signal payload; delivery semantics are TradingView's |

### C. Not possible in a TradingView indicator (not faked)

- Broker filling modes, stop/freeze-level validation, spread checks.
- Margin calculations, free-margin/margin-usage caps, `OrderCalcProfit`
  sizing, minimum-lot skip rule — the indicator shows **theoretical prices
  only**; any account figure shown is labelled
  "Educational estimate — not broker-validated position sizing".
- Real order execution, `OnTradeTransaction`, pending-order lifecycle
  (ORDER_SUBMITTED → POSITION_* states are never entered).
- Position management: break-even, trailing, partials, session-end /
  opposite-shift exits, trade-duration limits.
- Account protection: daily/weekly loss limits, equity drawdown stop,
  consecutive-loss lockout, trades-per-day/session caps.
- MT5-identical restart persistence (`StateStore`). Pine `var` state
  rebuilds deterministically from history on every load instead.
- Tick-perfect intrabar behaviour (see B1/B2) and true bid/ask spread.
- `POI_MANUAL_CHART_OBJECT` (user-drawn MT5 rectangles) — no equivalent
  object-reading API in Pine.
- The EA's own CSV decision log; the Data-Window debug plots and debug
  labels are the comparison surface instead.

## 3. Deliberate scope mirrors (not omissions)

- **"TS" filter**: undefined in the source PDF; the EA hard-rejects enabling
  it. The indicator does not expose it at all.
- **Fibo Circle / Fibo Storyline**: analysis-only placeholders in the EA
  (inert). Not implemented.
- **Quasimodo / Classic A/V / CRT**: not separate modules in the EA
  (covered by the sweep + CHOCH sequence); same here.
- **TP modes**: the EA's `TP_POI_TO_POI`, `TP_PARTIAL_AND_RUNNER` and
  `TP_STRUCTURE_TRAIL` all fall through to fixed-RR in its v1 `ComputeSLTP`
  code path (only the two liquidity modes consult `NearestTarget`), so the
  indicator exposes exactly the three effective modes.
- **One setup at a time, one POI at a time** — mirrored.
- **Counter-trend trading** only via `AllowCounterTrendTrading` on a
  TRANSITIONAL bias, trading the CHOCH direction — mirrored.

## 4. Known conflicts resolved by the source-priority rules

| Conflict | Resolution |
|---|---|
| Spec §3 says IDM pullback span is bounded by inputs; `IDMEngine.mqh` ignores those inputs | Followed the code (B11) because Pine↔MQL5 log comparison is the goal; recorded here |
| Spec §12 describes the touch as "tick-level monitoring; the only tick-level trigger" | Pine cannot subscribe to ticks; bar-close approximation (B1) chosen as the most conservative available reading |
| EA `StructureEngine` marks confirm time as the *forming* bar's open (`SERIES_LASTBAR_DATE`) while sweeps/IDM confirm at the *closed* bar's open | Mirrored exactly as coded (structure `confirmT = closed bar time + tfSec`), since the FSM's ordering comparisons depend on it |
