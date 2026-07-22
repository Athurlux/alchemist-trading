# Alchemist TradingView Indicator

Pine Script v6 overlay indicator (`AlchemistIndicator.pine`, v1.0.0) that
reproduces the analytical and signal-generation pipeline of **AlchemistEA**
(`trading/MQL5/`) on TradingView charts.

## What it does

- Runs the exact Alchemist setup sequence on the current chart symbol:
  **HTF bias → HTF POI → POI touch → liquidity sweep → LTF CHOCH/BOS →
  IDM cleared → retrace into the entry zone → optional filters
  (session / Quarterly Theory / SMT / Trendline Key) → confirmed signal.**
- Enforces the same 16-state setup state machine as the EA (no stage
  skipping, stale events never reused, per-stage timeouts, cooldown).
- Draws POIs (fresh/touched/mitigated/invalidated states), liquidity levels,
  sweeps, BOS/CHOCH, IDM, entry zones, Asia range, trendlines, SMT marks,
  and theoretical **Entry / Stop Loss / Take Profit** after each signal.
- Fires TradingView alerts: `Alchemist Long Confirmed`, `Alchemist Short
  Confirmed`, invalidation alerts, sweep/BOS/CHOCH/POI/zone events, plus an
  optional structured **JSON `alert()` payload** for webhooks.
- Uses **closed candles only** on all decision timeframes and the
  confirmed-bar `request.security` pattern — confirmed signals do not
  repaint and never use future data.
- Works on forex, XAUUSD, index CFDs (US100/NAS100/USTEC style tickers) and
  crypto. No hardcoded pip sizes or symbol assumptions (`syminfo.mintick`
  is the point unit).

## What it does NOT do

- It does **not** trade, size positions, or validate anything with a broker
  (no margin, spread, stop-level, filling-mode or account-protection logic).
  The MQL5 EA remains the only execution component.
- A TradingView signal does **not** mean a broker order was (or could have
  been) executed: the EA may still reject the same setup for spread, stop
  bounds re-checked against live prices, risk sizing (minimum lot exceeding
  risk), margin, daily limits, or an existing position.
- Any account figure it shows (optional hypothetical sizing) is an
  *"Educational estimate — not broker-validated position sizing."*
- It is not a multi-symbol scanner: it analyses the chart symbol only. The
  single allowed secondary request is the optional SMT companion symbol,
  which is confirmation data only.

## Add it to TradingView

1. Open tradingview.com → chart → **Pine Editor**.
2. Paste the full contents of `AlchemistIndicator.pine`.
3. **Save** → **Add to chart**. It compiles under Pine v6.

## Recommended chart setup

- Chart timeframe **equal to (or below) the entry timeframe** — M5 by
  default. The dashboard's "Repaint protection" row warns with
  `DEGRADED: chart TF > entry TF` if the chart is too coarse (a security
  call to a lower timeframe only sees the last closed lower-TF bar per
  chart bar, so intermediate entry bars would be skipped).
- Regular candles only (no Heikin-Ashi/Renko — those repaint by design).

## Configure H1 / M15 / M5

Group **2. Timeframes** (EA equivalents in parentheses):

- `HTF bias / POI timeframe` = 60 (`BiasTimeframe`/`POITimeframe`)
- `Confirmation timeframe` = 15 (`ConfirmationTimeframe` — liquidity swings)
- `Entry timeframe` = 5 (`EntryTimeframe`)

All other inputs mirror the EA's input groups and defaults (see
`trading/docs/INPUT_REFERENCE.md`).

## Configure sessions and timezone

Group **7. Sessions**:

- `Strategy timezone` — IANA name; all session/Asia/QT arithmetic uses this
  clock. The EA's default clock is the **broker server**; for log-parity
  set the timezone that matches your broker (e.g. a UTC+2/UTC+3 MT5 server
  is `Etc/GMT-2` / `Etc/GMT-3` — note the inverted sign of `Etc/GMT±`).
  Session boundaries are computed from each bar's timestamp converted to
  this zone, using the EA's window rule: `[start, end)`, midnight-crossing
  supported, start == end means always-in.
- `Trading window` / `Asia session` — TradingView session inputs
  (`HHMM-HHMM`). The Asia high/low only join the liquidity pool when
  `Use Asia range` is on (EA default: off).

## Configure SMT

Group **11. SMT** (EA default: disabled):

- Pick a correlated companion with `SMT companion symbol` (PDF pairs:
  XAUUSD–XAGUSD, EURUSD–GBPUSD, AUDUSD–NZDUSD, …), relation Positive, or
  Inverse for inversely-correlated pairs.
- `Require SMT confirmation` makes it a hard entry filter (fail-closed when
  companion data is missing); otherwise it is display/confirmation only.
  Missing data shows "NO DATA" on the dashboard and never fabricates a pass.

## Create long and short alerts

1. Chart → **Alert** (⏰) → Condition: *Alchemist TradingView Indicator*.
2. Choose **Alchemist Long Confirmed** (and a second alert for
   **Alchemist Short Confirmed**). Set "Once per bar close" semantics are
   built in — events only ever fire on closed bars.
3. Optional events: invalidations, `New Liquidity Sweep`, `New BOS`,
   `New CHOCH`, `POI Activated`, `Entry Zone Activated`.
4. For webhooks/bots, create one alert with condition *Any alert() function
   call*: the indicator sends a JSON payload
   (`system/version/event/setup_id/ticker/…/entry/stop_loss/take_profit/…`)
   once per confirmed signal, deduplicated per setup ID.

## Debug mode

Group **17. Debugging** → `Debug mode`:

- On-chart labels for every state transition (`OLD → NEW`, reason, setup ID).
- Extra dashboard rows (bars-in-state, cooldown, touch/sweep timestamps).
- Data-Window plots: FSM state number, bars in state, cooldown, HTF/LTF
  bias, POI active flag, last signal RR.
- The dashboard's `Last reject` row always shows the EA-style rejection code
  (`NO_HTF_BIAS`, `NO_VALID_POI`, `POI_EXPIRED`, `NO_LIQUIDITY_SWEEP`,
  `NO_STRUCTURE_SHIFT`, `IDM_NOT_CONFIRMED`, `ENTRY_ZONE_NOT_REACHED`,
  `SESSION_BLOCKED`, `QT_BLOCKED`, `SMT_NOT_CONFIRMED`,
  `TRENDLINE_NOT_CONFIRMED`, `STOP_TOO_CLOSE`, `STOP_TOO_WIDE`,
  `RR_TOO_LOW`, `SETUP_EXPIRED`, `POI_INVALIDATED`, …).

## Compare it with AlchemistEA

Run the EA in SIGNAL_ONLY/DRY_RUN with `WriteCSVLog=true`, set this
indicator's timezone to the broker clock, enable debug mode, and match CSV
decision rows to the indicator's transitions bar-by-bar. The full protocol
is in `TRADINGVIEW_TEST_PLAN.md` §6; every legitimate difference class is
catalogued in `PARITY_AND_LIMITATIONS.md` and the per-module mapping in
`MQL5_TO_PINE_PARITY_MATRIX.md`.

## Why TradingView may not match your broker's MT5 candles

TradingView and your broker are different data feeds: different liquidity
providers, session templates, DST handling, weekend trimming, and (for
CFDs/crypto) different instruments entirely. Since every Alchemist rule is
OHLC-driven, a one-tick difference at a swing extreme can flip a pivot,
a sweep, or a displacement test on marginal cases. Expect high agreement,
not identity — and audit disagreements against the limitation classes
(feed differences, tick-level POI touch, spread-less entry references)
before suspecting a logic defect.

## Files

- `AlchemistIndicator.pine` — the indicator (Pine v6).
- `PARITY_AND_LIMITATIONS.md` — every deliberate difference vs MQL5.
- `MQL5_TO_PINE_PARITY_MATRIX.md` — module-by-module mapping.
- `TRADINGVIEW_TEST_PLAN.md` — 28-test verification suite + parity protocol.
