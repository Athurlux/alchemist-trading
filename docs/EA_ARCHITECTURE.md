# AlchemistEA — Architecture

```
trading/MQL5/
  Experts/AlchemistEA/AlchemistEA.mq5     entry point: inputs, wiring, event handlers
  Include/Alchemist/
    AlchemistTypes.mqh        enums, structs, rejection codes, price/volume normalisation
    Logger.mqh                levelled logging, dedup (LogOnce), CSV decision log, alerts
    NewBarTracker.mqh         closed-bar detection per (symbol, timeframe)
    MarketDataService.mqh     CopyRates wrapper + cached iATR handles
    SwingDetector.mqh         confirmed pivots (3 instances: H1 / M15 / entry TF)
    StructureEngine.mqh       HH/HL/LH/LL, BOS, CHOCH, bias (2 instances: H1 + entry TF)
    IDMEngine.mqh             inducement / valid-pullback tracking (entry TF)
    POIEngine.mqh             H1 POI construction & lifecycle
    SessionEngine.mqh         strategy clock, Asia range, trading window, day/week anchors
    LiquidityEngine.mqh       liquidity pools + sweep detection
    QuarterlyTheoryEngine.mqh AMDX quarter timing filter (optional)
    SMTEngine.mqh             companion-symbol divergence (optional)
    TrendlineEngine.mqh       Trendline Key third-touch (optional)
    EntryZoneEngine.mqh       EOB / OCL / RBS-SBR entry zones
    SetupStateMachine.mqh     THE Sniper sequence enforcer (16 states) + SL/TP + persistence
    IntradayOpportunityEngine.mqh  V2: RBS/SBR/OCL/EOB/sweep-reversal families (M5/M15/M30)
    SupportResistanceEngine.mqh    V2: deterministic S/R pivot clusters
    QMEngine.mqh              V2: Quasimodo detection [SUPPLEMENTARY V2 RULE]
    QualityScorer.mqh         V2: normalized quality score (disabled modules = N/A)
    SetupRouter.mqh           V2: candidate routing / conflict / supersession
    ArmedSetupManager.mqh     V2: intraday setup lifecycle + touch execution + persistence
    TradeJournal.mqh          V2: trade-intelligence CSV
    RiskManager.mqh           OrderCalcProfit-based sizing, skip-if-min-lot rule
    BrokerValidator.mqh       permissions, spread, stop/freeze levels, volume, margin
    ExecutionEngine.mqh       CTrade wrapper: idempotent, retcode-checked, bounded retry
    PositionManager.mqh       BE, trailing, partials, time/session/structure exits
    AccountProtection.mqh     daily/weekly/DD/consecutive-loss/open-risk gates
    StateStore.mqh            versioned key=value state file
    ChartRenderer.mqh         prefixed, bounded chart objects
    DashboardPanel.mqh        panel rows + control buttons
  Scripts/AlchemistTests/     15 deterministic test scripts (5 v1 + 10 v2)
```

Note: the suggested `AlchemistConfig.mqh` was folded into the input block of the
.mq5 plus per-engine `Configure(...)` calls — one fewer indirection layer, same
validation coverage (all inputs validated in `OnInit`, `INIT_PARAMETERS_INCORRECT`
on invalid combinations).

V2 architecture (intraday engine, router, armed-setup manager, touch entry,
invalidation, persistence) is documented in `V2_INTRADAY_ARCHITECTURE.md`,
`V2_SETUP_FAMILIES.md` and `V2_TOUCH_ENTRY_AND_INVALIDATION.md`. The Sniper
data flow below is unchanged; with `EnableIntradayEngine=false` it is the
whole system.

## Data-flow per event

```
OnTick
 ├─ FSM.OnTick(bid, ask)              (POI-touch only — the single tick-level trigger)
 ├─ equity-stop flatten check
 ├─ new POI-TF bar?    → H1 swings → H1 structure → (event) → POI create/update
 ├─ new conf-TF bar?   → confirmation swings (liquidity pool)
 ├─ new SMT-TF bar?    → SMT update
 ├─ new entry-TF bar?  → session → LTF swings → LTF structure → IDM → QT → TL
 │                       → liquidity sweep scan → FSM.OnEntryBarClosed
 │                       → (signal) → ExecuteSignal: protection → ownership →
 │                          risk sizing → broker validation → ExecutionEngine
 └─ PositionManager.Manage (bar-gated actions inside)

OnTimer (1 s)      panel refresh, periodic state persistence
OnTradeTransaction actual fills/closes → FSM notifications, alerts, persistence
OnChartEvent       panel buttons (own orders/positions only)
OnDeinit           persist, cleanup own objects, release handles
OnTester           overfitting-resistant custom criterion
```

## State machine

IDLE → HTF_BIAS_ESTABLISHED → HTF_POI_IDENTIFIED → WAITING_FOR_POI_TOUCH →
POI_ACTIVE → LIQUIDITY_SWEPT → LTF_STRUCTURE_SHIFT_CONFIRMED → IDM_CONFIRMED →
WAITING_FOR_ENTRY_RETRACE → ENTRY_READY → ORDER_SUBMITTED → POSITION_OPEN →
POSITION_MANAGEMENT → SETUP_COMPLETED → COOLDOWN → IDLE
(any stage may divert to SETUP_INVALIDATED → COOLDOWN)

Guarantees: no stage skipping; each event must confirm at/after its
predecessor's timestamp (stale sweeps/shifts unusable); transitions logged once;
setup ID = direction + symbol prefix + POI source-candle time + sweep time;
submission is idempotent per setup ID (remembered *before* sending).

## Non-repainting rules

- Signals form on closed bars only; every swing/BOS/IDM/sweep records the
  timestamp at which it became knowable, and consumers compare against it.
- Pivots need `SwingRightBars` closed bars to the right; warmup backfills
  pivots with the confirmation time they *would* have had, never earlier.
- The forming candle is only read for bid/ask, POI-touch, spread, protection.
- Trendline anchors are immutable once set.

## Threading/performance

Single-threaded (MQL5). Per tick: O(open positions) + constant-time checks.
All heavy work is new-bar-gated. Rates copies are bounded (≤ lookback), ATR
handles cached, swing storage capped (400/instance), chart objects capped.
