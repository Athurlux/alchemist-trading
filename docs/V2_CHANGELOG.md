# AlchemistEA v2.0.0 — Changelog

EA version `2.00` / `ALCH_EA_VERSION "2.0.0"` / state schema `2` (v1 state
files are detected by schema check and discarded with a log line; risk
settings are never silently altered).

## Created files

| File | Purpose |
|---|---|
| `MQL5/Include/Alchemist/IntradayOpportunityEngine.mqh` | RBS/SBR/OCL/EOB/sweep-reversal detection per TF; context classification; TP computation; candidate assembly |
| `MQL5/Include/Alchemist/SupportResistanceEngine.mqh` | deterministic S/R pivot clustering (per context TF) |
| `MQL5/Include/Alchemist/QMEngine.mqh` | Quasimodo detection ([SUPPLEMENTARY V2 RULE]) |
| `MQL5/Include/Alchemist/QualityScorer.mqh` | normalized quality scoring; disabled modules = N/A |
| `MQL5/Include/Alchemist/ArmedSetupManager.mqh` | intraday setup lifecycle, touch triggers, tick invalidation, pending ownership, persistence, dead-ID list |
| `MQL5/Include/Alchemist/SetupRouter.mqh` | candidate routing: duplicates, confluence, supersession, opposite conflicts, sniper overlap, capacity |
| `MQL5/Include/Alchemist/TradeJournal.mqh` | trade-intelligence CSV (all terminal setups incl. unfilled) |
| `MQL5/Scripts/AlchemistTests/TestIntradayRBSSBR.mq5` | RBS/SBR zones, placement, supersession, IDs |
| `MQL5/Scripts/AlchemistTests/TestIntradayOCL.mq5` | OCL level derivation |
| `MQL5/Scripts/AlchemistTests/TestIntradayEOB.mq5` | engulfing checks + EOB zones |
| `MQL5/Scripts/AlchemistTests/TestSupportResistance.mq5` | S/R clustering |
| `MQL5/Scripts/AlchemistTests/TestQMDetection.mq5` | QM pattern rules |
| `MQL5/Scripts/AlchemistTests/TestSetupQuality.mq5` | N/A normalization, grades, no-gate principle |
| `MQL5/Scripts/AlchemistTests/TestTouchEntry.mq5` | ask/bid touch sides, immediate trigger, no duplicates, consumed-entry rejection |
| `MQL5/Scripts/AlchemistTests/TestSetupInvalidation.mq5` | opposite/supersede/target-before-entry/breach/expiry/no-resurrection |
| `MQL5/Scripts/AlchemistTests/TestSetupRouter.mq5` | routing decision matrix |
| `MQL5/Scripts/AlchemistTests/TestPendingLifecycle.mq5` | pending bookkeeping, fill/removal reconciliation, restart no-duplication |
| `presets/Alchemist_Legacy_Sniper.set` | v1 behaviour (`EnableIntradayEngine=false`) |
| `presets/Alchemist_XAUUSD_Intraday.set` | intraday dry-run preset (5 trades/day cap, not a quota) |
| `presets/Alchemist_XAUUSD_Intraday_SignalOnly.set` | signal-only variant |
| `docs/V2_INTRADAY_ARCHITECTURE.md`, `docs/V2_SETUP_FAMILIES.md`, `docs/V2_TOUCH_ENTRY_AND_INVALIDATION.md`, `docs/V2_CHANGELOG.md` | V2 documentation |

## Modified files

| File | Change |
|---|---|
| `AlchemistTypes.mqh` | version/schema bump; `ENUM_SETUP_FAMILY`, `ENUM_SETUP_CONTEXT`, `ENUM_INTRADAY_SETUP_STATE`, `ENUM_TOUCH_ENTRY_MODE`, `ENUM_INTRADAY_ENTRY_PLACEMENT`, `ENUM_INTRADAY_TP_MODE`, `ENUM_CANCEL_REASON`; 11 new reject codes (appended — persisted values stable); `EntrySignal` expanded into the one normalized contract (with `Init()`); new `IntradaySetup` struct; new to-string/ID/terminal helpers |
| `AlchemistEA.mq5` | v2 header; new includes; ~55 new grouped inputs; V2 input validation; intraday stack wiring; shared `PositionCapacityGate`; intraday pending/market execution paths; ctx-TF new-bar handling; candidate collection/routing/arming per bar; intraday `OnTradeTransaction` reconciliation; V2 dashboard (current blocker vs previous reject, IDM market vs setup gate, best intraday setup); persistence of the setup manager; journal drain; emergency-off cancels intraday pre-entry setups |
| `SetupStateMachine.mqh` | fills the extended `EntrySignal` (family=SNIPER etc.); current-blocker/previous-reject tracking (`CurrentBlocker`, `PreviousReject*`); `CommitmentActive()` for the router. Sequence logic UNCHANGED |
| `RiskManager.mqh` | optional `risk_multiplier` parameter (default 1.0 = v1 behaviour), capped by `MaximumAllowedRiskPercent` |
| `EntryZoneEngine.mqh` | `Engulfs()` made public static (reused by the intraday engine); logic unchanged |
| `PositionManager.mqh` | MFE/MAE tracking per position + closed-excursion ring buffer (analysis only; never alters live trades) |
| `ArmedSetupManager.mqh` (new) / others | see created files |

## New inputs (grouped)

`=== V2 INTRADAY ENGINE ===` EnableIntradayEngine, EnableRBSSetup,
EnableSBRSetup, EnableOCLSetup, EnableEOBSetup, EnableSweepReversalSetup,
EnableSupportResistanceSetup, EnableQMSetup, AllowIntradayCounterTrend,
AllowIntradayWhenHTFNeutral, MaximumArmedIntradaySetups ·
`=== V2 INTRADAY TIMEFRAMES ===` IntradayContextTimeframe1/2 ·
`=== V2 TOUCH ENTRY ===` IntradayTouchMode, IntradayEntryPlacement,
IntradayCustomZonePercent, RequireFreshTouchAfterArming, TouchTolerancePoints,
IntradayMinimumMoveAwayATR ·
`=== V2 SETUP LIFETIME ===` IntradayMaxAgeBarsM5/M15/M30,
CancelOnOppositeStructure, CancelOnNewerStructure,
CancelIfTargetReachedBeforeEntry, CancelIfInvalidationBreachedBeforeEntry ·
`=== V2 INTRADAY ZONES ===` IntradayBreakRetestTolerancePoints,
IntradayOCLBandPoints, SweepReversalMaxBars ·
`=== V2 S/R ===` SRMinimumTouches, SRZoneTolerancePoints, SRZoneToleranceATR,
SRMaximumAgeBars, SRInvalidateOnCloseThrough, SRInvalidationBufferPoints ·
`=== V2 QM ===` QMZoneTolerancePoints, QMZoneToleranceATR, QMMaximumAgeBars,
QMBreakBufferPoints ·
`=== V2 QUALITY ===` UseQualityScoring, UseQualityGate, MinimumQualityPercent ·
`=== V2 TARGETS ===` IntradayTakeProfitMode, IntradayTargetRR,
IntradayMinimumRR, IntradayFixedTargetPoints ·
`=== V2 INTRADAY STOPS ===` IntradayStopBufferPoints, IntradayStopBufferATR ·
`=== V2 RISK ===` SniperRiskMultiplier, AlignedIntradayRiskMultiplier,
CounterTrendRiskMultiplier, NeutralContextRiskMultiplier ·
`=== V2 VISUALS ===` DrawIntradayZones, KeepHistoricalIntradayObjects.

Note: the intraday entry timeframe is `EntryTimeframe` — one entry clock for
the whole EA (documented deviation from the draft input list to avoid
duplicate engine instances and conflicting clocks).

## Behavioural changes

- With `EnableIntradayEngine=false` (default): behaviour is v1 apart from
  (a) the dashboard now separating current blocker / previous reject and IDM
  market state / setup gate, (b) closed-position PnL for protection alerts now
  including swap+commission in the close log line, and (c) the state schema
  bump (one-time fresh start).
- With the engine on: intraday families trade independently of the H1-POI
  sequence, through the same risk/broker/protection gates.

## Explicitly unchanged

Sniper sequence and its timestamp-ordering guarantees; SwingDetector;
StructureEngine; IDMEngine; POIEngine; LiquidityEngine; SessionEngine;
QuarterlyTheoryEngine; SMTEngine; TrendlineEngine; BrokerValidator;
ExecutionEngine (all order sending still goes through it); AccountProtection
(all limits intact); StateStore mechanics; Logger; NewBarTracker;
MarketDataService; the five v1 test scripts; all v1 presets.
