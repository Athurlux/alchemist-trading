//+------------------------------------------------------------------+
//|                                                  AlchemistEA.mq5 |
//|  Systematic implementation of "Alchemist Concepts in Forex       |
//|  Trading" (While Srp / White SNT).                               |
//|                                                                  |
//|  Sequence enforced (buy; sell inverse):                          |
//|   H1 bias -> H1 POI -> POI touch -> liquidity sweep ->           |
//|   LTF CHOCH/BOS -> IDM -> retrace to entry zone -> filters ->    |
//|   risk-sized order.                                              |
//|                                                                  |
//|  No martingale, no grid, no averaging down. Trades are skipped   |
//|  when the broker minimum lot would exceed the configured risk.   |
//|                                                                  |
//|  V2 adds an independent INTRADAY OPPORTUNITY ENGINE (RBS / SBR / |
//|  OCL / EOB / sweep-reversal / S/R / QM families on M5-M15-M30)   |
//|  with touch-based execution, structural invalidation, setup      |
//|  routing and trade-intelligence logging. The v1 Sniper sequence  |
//|  above is preserved unchanged and remains available standalone   |
//|  (EnableIntradayEngine=false = legacy behaviour).                |
//+------------------------------------------------------------------+
#property copyright "Alchemist methodology implementation"
#property version   "2.00"
#property description "Alchemist EA v2: Sniper sequence + intraday setup families (RBS/SBR/OCL/EOB/sweep-reversal/SR/QM), touch execution, risk-based sizing."

#include <Alchemist/AlchemistTypes.mqh>
#include <Alchemist/Logger.mqh>
#include <Alchemist/NewBarTracker.mqh>
#include <Alchemist/MarketDataService.mqh>
#include <Alchemist/SwingDetector.mqh>
#include <Alchemist/StructureEngine.mqh>
#include <Alchemist/IDMEngine.mqh>
#include <Alchemist/POIEngine.mqh>
#include <Alchemist/SessionEngine.mqh>
#include <Alchemist/LiquidityEngine.mqh>
#include <Alchemist/QuarterlyTheoryEngine.mqh>
#include <Alchemist/SMTEngine.mqh>
#include <Alchemist/TrendlineEngine.mqh>
#include <Alchemist/EntryZoneEngine.mqh>
#include <Alchemist/SetupStateMachine.mqh>
#include <Alchemist/RiskManager.mqh>
#include <Alchemist/BrokerValidator.mqh>
#include <Alchemist/ExecutionEngine.mqh>
#include <Alchemist/PositionManager.mqh>
#include <Alchemist/AccountProtection.mqh>
#include <Alchemist/StateStore.mqh>
#include <Alchemist/ChartRenderer.mqh>
#include <Alchemist/DashboardPanel.mqh>
#include <Alchemist/QualityScorer.mqh>
#include <Alchemist/SupportResistanceEngine.mqh>
#include <Alchemist/QMEngine.mqh>
#include <Alchemist/IntradayOpportunityEngine.mqh>
#include <Alchemist/ArmedSetupManager.mqh>
#include <Alchemist/SetupRouter.mqh>
#include <Alchemist/TradeJournal.mqh>

//============================== INPUTS =============================
input group "=== GENERAL ==="
input ENUM_OPERATING_MODE OperatingMode        = MODE_DRY_RUN;    // Operating mode
input long              MagicNumber            = 26071901;        // Magic number
input ENUM_LOG_LEVEL    LogLevel               = LOG_INFO;        // Log level
input bool              WriteCSVLog            = true;            // Write CSV decision log
input bool              WriteStateTransitionLog= true;            // Log state transitions
input bool              WriteRejectedSetupLog  = true;            // Log rejected setups
input long              MaximumLogFileSize     = 5242880;         // Max log file size (bytes)

input group "=== TIMEFRAMES ==="
input ENUM_TIMEFRAMES   BiasTimeframe          = PERIOD_H1;       // HTF bias timeframe
input ENUM_TIMEFRAMES   POITimeframe           = PERIOD_H1;       // POI timeframe
input ENUM_TIMEFRAMES   ConfirmationTimeframe  = PERIOD_M15;      // Confirmation TF (liquidity swings)
input ENUM_TIMEFRAMES   EntryTimeframe         = PERIOD_M5;       // Entry timeframe
input bool              AllowM1Entry           = false;           // Allow M1 entry TF
input bool              AllowM3Entry           = true;            // Allow M3 entry TF
input bool              AllowM5Entry           = true;            // Allow M5 entry TF

input group "=== HIGHER-TIMEFRAME BIAS ==="
input bool              AllowCounterTrendTrading = false;         // Allow counter-trend (transitional bias)

input group "=== SWINGS ==="
input int               SwingLeftBars          = 3;               // Pivot left bars
input int               SwingRightBars         = 3;               // Pivot right bars (confirmation)
input double            MinimumSwingDistancePoints = 0;           // External swing min distance (points)
input double            MinimumSwingDistanceATR    = 0.5;         // External swing min distance (ATR mult)
input int               SwingLookbackBars      = 500;             // Swing scan lookback

input group "=== MARKET STRUCTURE ==="
input ENUM_STRUCTURE_BREAK_MODE StructureBreakMode = BREAK_CLOSE_ONLY; // Break confirmation mode
input double            StructureBreakBufferPoints = 0;           // Break buffer (points)
input double            StructureBreakBufferATR    = 0.05;        // Break buffer (ATR mult)
input bool              RequireDisplacementForBOS  = true;        // Require displacement body
input double            MinimumDisplacementBodyATR = 0.5;         // Min displacement body (ATR mult)

input group "=== POI ==="
input ENUM_POI_MODE     POIMode                = POI_LAST_OPPOSING_CANDLE; // POI construction mode
input ENUM_POI_ZONE_MODE POIZoneMode           = ZONE_BODY_ONLY;  // POI zone construction
input double            POICustomZonePercent   = 50.0;            // Custom-percentage zone size
input int               POIMaxAgeBars          = 72;              // POI expiry (POI-TF bars, 0=none)
input int               POIMaxMitigations      = 2;               // Max touches before stale
input bool              RequireFreshPOI        = true;            // Reject over-mitigated POI
input bool              InvalidatePOIOnCloseThrough = true;       // Close through distal side kills POI
input double            POIInvalidationBuffer  = 20;              // Invalidation buffer (points)
input double            OCLBandPoints          = 30;              // OCL band half-width (points)

input group "=== LIQUIDITY ==="
input bool              LiquidityUseSwings     = true;            // Swing highs/lows as liquidity
input bool              LiquidityUseEqualLevels= true;            // Equal highs/lows
input bool              LiquidityUseDailyLevels= true;            // Previous day high/low
input bool              LiquidityUseWeeklyLevels = false;         // Previous week high/low
input double            LiquiditySweepMinimumPoints = 5;          // Min breach beyond level (points)
input double            LiquiditySweepMinimumATR    = 0.0;        // Min breach (ATR mult)
input double            LiquiditySweepMaximumDistanceFromPOI = 500; // Max level distance from POI (points, 0=off)
input bool              SweepReclaimRequired   = true;            // Close back beyond level required
input int               SweepReclaimBars       = 3;               // Bars allowed for reclaim
input double            EqualLevelTolerancePoints = 20;           // Equal-level tolerance (points)
input int               LiquidityLookbackBars  = 300;             // Liquidity lookback

input group "=== IDM ==="
input bool              UseIDMConfirmation     = true;            // Require IDM/valid pullback
input int               IDMMinimumPullbackBars = 1;               // Min pullback span (bars)
input int               IDMMaximumPullbackBars = 50;              // Max pullback span (bars)
input ENUM_IDM_BREAK_MODE IDMBreakMode         = IDM_BREAK_WICK;  // How IDM is cleared
input double            IDMBufferPoints        = 0;               // IDM clear buffer (points)

input group "=== ENTRY ZONES ==="
input ENUM_ENTRY_ZONE_MODE EntryZoneMode       = EZ_BEST_CONFLUENCE; // Entry zone selection
input bool              UseOCL                 = true;            // OCL zones
input bool              UseRBS                 = true;            // RBS retest zones
input bool              UseSBR                 = true;            // SBR retest zones
input bool              UseEngulfingOrderBlock = true;            // Engulfing OB zones
input ENUM_ENGULFING_MODE EngulfingMode        = ENGULF_BODY;     // Engulfment definition
input double            MinimumEngulfingBodyRatio = 1.0;          // Shift body / opposing body
input double            BreakRetestTolerancePoints = 20;          // RBS/SBR retest tolerance (points)
input int               MaximumRetestBars      = 30;              // Max bars to wait for retest
input int               EntryZoneExpiryBars    = 30;              // Entry zone lifetime (entry-TF bars)

input group "=== ENTRY ==="
input ENUM_ENTRY_METHOD EntryMethod            = ENTRY_MARKET_AFTER_CONFIRMATION; // Entry method
input double            EntryZonePercentage    = 50.0;            // Custom limit placement (% into zone)
input int               PendingOrderExpiryBars = 24;              // Pending expiry (entry-TF bars)
input bool              CancelPendingOnPOIInvalidation = true;    // Cancel pending if POI dies
input double            MaximumEntryDistancePoints = 300;         // Max price distance from zone (points, 0=off)
input int               POIActiveTimeoutBars   = 48;              // Bars allowed after POI touch
input int               SetupExpiryBars        = 36;              // Bars allowed from sweep to entry
input int               CooldownBars           = 6;               // Cooldown after setup ends

input group "=== STOP LOSS ==="
input ENUM_SL_MODE      StopLossMode           = SL_MAX_OF_PROTECTIVE_LEVELS; // Stop mode
input double            StopBufferPoints       = 10;              // Stop buffer (points)
input double            StopBufferATR          = 0.1;             // Stop buffer (ATR mult)
input double            SLATRMultiplier        = 1.5;             // SL distance for SL_ATR mode
input double            MinimumStopATR         = 0.3;             // Reject stops narrower (ATR mult)
input double            MaximumStopATR         = 5.0;             // Reject stops wider (ATR mult)
input bool              RejectIfStopTooNarrow  = true;
input bool              RejectIfStopTooWide    = true;

input group "=== TAKE PROFIT ==="
input ENUM_TP_MODE      TakeProfitMode         = TP_FIXED_RR;     // Target mode
input double            TargetRiskReward       = 2.0;             // Target RR
input double            MinimumAcceptedRR      = 1.5;             // Reject trades below this RR
input bool              PartialTakeProfitEnabled = false;         // Partial close
input double            PartialTakeProfitRR    = 1.0;             // Partial close trigger RR
input double            PartialClosePercent    = 50.0;            // Partial close %

input group "=== RISK ==="
input ENUM_RISK_MODE    RiskMode               = RISK_PERCENT_EQUITY; // Risk mode
input double            RiskPercent            = 0.50;            // Risk per trade (%)
input double            FixedRiskMoney         = 1.0;             // Fixed risk (account ccy)
input double            FixedLot               = 0.01;            // Fixed lot (RISK_FIXED_LOT)
input double            MaximumAllowedRiskPercent = 1.0;          // Absolute risk ceiling (%)
input double            EstimatedCommissionPerLotRoundTurn = 0.0; // Commission estimate/lot
input double            MaximumRiskOvershootPercent = 5.0;        // Allowed overshoot after rounding (%)
input bool              SkipIfMinimumLotExceedsRisk = true;       // NEVER force min lot beyond risk

input group "=== BROKER EXECUTION ==="
input double            MaximumSpreadPoints    = 0;               // Max spread (points, 0=off)
input double            MaximumSpreadAsFractionOfStop = 0.25;     // Max spread / stop distance
input int               MaximumSlippagePoints  = 20;              // Deviation (points)
input double            MinimumFreeMarginAfterTradePercent = 50;  // Free margin floor (% equity)
input double            MaximumMarginUsagePercent = 50;           // Margin usage cap (% equity)
input bool              RejectOnMarginCalculationFailure = true;
input int               MaxOrderRetries        = 3;               // Retries on transient errors
input int               OrderRetryDelayMs      = 500;             // Retry delay (ms)

input group "=== POSITIONS ==="
input bool              AllowMultiplePositions = false;           // Multiple EA positions on symbol
input int               MaximumPositionsPerSymbol = 1;
input int               MaximumPositionsOverall   = 1;
input bool              BlockWhenManualPositionExists = true;     // Block when foreign position on symbol

input group "=== TRADE MANAGEMENT ==="
input bool              UseBreakEven           = true;
input double            BreakEvenTriggerRR     = 1.0;             // Move to BE at this RR
input double            BreakEvenLockRR        = 0.1;             // Lock this many R at BE
input ENUM_TRAILING_MODE TrailingMode          = TRAIL_NONE;      // Trailing stop mode
input double            TrailingStartRR        = 1.5;
input double            TrailingATRMultiplier  = 2.0;
input bool              TrailOnlyAfterClosedBar= true;
input int               MaximumTradeDurationBars = 0;             // 0 = unlimited
input bool              CloseAtSessionEnd      = false;
input bool              CloseOnOppositeStructureShift = true;

input group "=== ACCOUNT PROTECTION ==="
input int               MaximumTradesPerDay    = 2;
input int               MaximumTradesPerSession= 1;
input int               MaximumConsecutiveLosses = 3;
input int               CooldownBarsAfterLoss  = 0;
input int               CooldownMinutesAfterLoss = 30;
input double            DailyLossLimitPercent  = 2.0;
input double            DailyLossLimitMoney    = 0.0;             // 0 = off
input double            WeeklyLossLimitPercent = 4.0;
input double            MaximumEquityDrawdownPercent = 10.0;
input double            MaximumOpenRiskPercent = 1.0;
input double            StopAfterDailyProfitPercent = 0.0;        // 0 = off
input bool              CloseEAPositionsAtEquityStop = false;
input bool              DisableNewTradesAtEquityStop = true;

input group "=== SESSIONS / TIME ==="
input ENUM_SESSION_CLOCK SessionClockMode      = CLOCK_SERVER_TIME; // Strategy clock
input int               CustomUTCOffsetHours   = 0;               // For CLOCK_CUSTOM_OFFSET
input bool              UseUSDSTAdjustment     = true;            // US DST for NEW_YORK clock
input int               BrokerTimeOffsetOverride = 0;             // Server-vs-UTC override (h, 0=auto)
input bool              UseTradingWindow       = false;           // Restrict entry hours
input int               TradingWindowStartHour = 7;
input int               TradingWindowStartMinute = 0;
input int               TradingWindowEndHour   = 20;
input int               TradingWindowEndMinute = 0;

input group "=== ASIA RANGE (optional) ==="
input bool              UseAsiaRange           = false;           // Asia H/L as liquidity
input int               AsiaStartHour          = 0;
input int               AsiaStartMinute        = 0;
input int               AsiaEndHour            = 6;
input int               AsiaEndMinute          = 0;

input group "=== QUARTERLY THEORY (optional) ==="
input bool              UseQuarterlyTheory     = false;
input ENUM_QT_MODE      QTMode                 = QT_SESSION;      // Cycle mode
input int               QTAnchorHour           = 0;               // Cycle anchor (strategy clock)
input int               QTAnchorMinute         = 0;
input int               QTCycleDurationMinutes = 360;             // For QT_CUSTOM_DURATION
input string            AllowedEntryQuarters   = "3";             // e.g. "3" or "3,4" (empty = all)
input bool              RequireManipulationBeforeDistribution = true;

input group "=== SMT (optional) ==="
input bool              UseSMT                 = false;
input bool              RequireSMTConfirmation = false;           // Block entry without SMT
input string            SMTCompanionSymbol     = "";              // e.g. XAGUSD for XAUUSD
input string            CompanionSymbolSuffix  = "";              // broker suffix, e.g. ".m"
input ENUM_SMT_RELATION SMTRelationship        = SMT_POSITIVE;
input ENUM_TIMEFRAMES   SMTTimeframe           = PERIOD_M15;
input int               SMTLookbackBars        = 120;
input int               SMTMaximumTimeDifferenceBars = 3;
input double            SMTSwingTolerancePoints = 0;

input group "=== TRENDLINE KEY (optional) ==="
input bool              UseTrendlineKey        = false;
input double            TrendlineTouchTolerancePoints = 30;
input double            TrendlineTouchToleranceATR = 0.2;
input int               MinimumBarsBetweenTouches = 5;
input int               MaximumBarsBetweenTouches = 200;
input bool              RequireRejectionAtThirdTouch = true;
input bool              AllowBrokenTrendline   = false;

input group "=== EXPERIMENTAL (disabled: undefined in PDF) ==="
input bool              UseTSFilter            = false;           // "TS": UNDEFINED in PDF - keep false
input bool              UseFiboCircle          = false;           // Analysis-only in v1
input bool              UseFiboStoryline       = false;           // Analysis-only in v1

input group "=== VISUALS ==="
input bool              DrawPOI                = true;
input bool              DrawStructure          = true;
input bool              DrawLiquidity          = true;
input bool              DrawEntrySLTP          = true;
input bool              ShowPanel              = true;
input bool              KeepHistoricalObjects  = false;
input int               MaximumHistoricalObjects = 200;

input group "=== ALERTS ==="
input bool              AlertsTerminal         = true;
input bool              AlertsPush             = false;
input bool              AlertsEmail            = false;

input group "=== V2 INTRADAY ENGINE ==="
input bool              EnableIntradayEngine   = false;           // Master switch (false = legacy v1 Sniper only)
input bool              EnableRBSSetup         = true;            // RBS continuation family
input bool              EnableSBRSetup         = true;            // SBR continuation family
input bool              EnableOCLSetup         = true;            // OCL retest family
input bool              EnableEOBSetup         = true;            // Engulfing-OB reaction family
input bool              EnableSweepReversalSetup = true;          // Sweep-reversal family
input bool              EnableSupportResistanceSetup = true;      // Deterministic S/R family
input bool              EnableQMSetup          = false;           // Quasimodo family (supplementary rule)
input bool              AllowIntradayCounterTrend = true;         // Countertrend intraday setups allowed
input bool              AllowIntradayWhenHTFNeutral = true;       // Neutral-HTF intraday setups allowed
input int               MaximumArmedIntradaySetups = 3;           // Concurrent armed/pending setups cap

input group "=== V2 INTRADAY TIMEFRAMES ==="
// Intraday entry TF = EntryTimeframe (one entry clock for the whole EA).
input ENUM_TIMEFRAMES   IntradayContextTimeframe1 = PERIOD_M15;   // Context/structure TF 1
input ENUM_TIMEFRAMES   IntradayContextTimeframe2 = PERIOD_M30;   // Context/structure TF 2

input group "=== V2 TOUCH ENTRY ==="
input ENUM_TOUCH_ENTRY_MODE IntradayTouchMode  = TOUCH_PENDING_LIMIT; // Touch execution mode
input ENUM_INTRADAY_ENTRY_PLACEMENT IntradayEntryPlacement = PLACE_ZONE_MIDPOINT; // Entry placement in zone
input double            IntradayCustomZonePercent = 50.0;         // For PLACE_ZONE_CUSTOM_PERCENT
input bool              RequireFreshTouchAfterArming = true;      // Consumed entries are rejected
input double            TouchTolerancePoints   = 0;               // Market-on-tick touch tolerance
input double            IntradayMinimumMoveAwayATR = 0.25;        // Min price distance from entry at creation

input group "=== V2 SETUP LIFETIME ==="
input int               IntradayMaxAgeBarsM5   = 36;              // Age limit, M5-sourced setups (bars)
input int               IntradayMaxAgeBarsM15  = 24;              // Age limit, M15-sourced setups
input int               IntradayMaxAgeBarsM30  = 16;              // Age limit, M30-sourced setups
input bool              CancelOnOppositeStructure = true;         // Opposite CHOCH/BOS cancels setup
input bool              CancelOnNewerStructure = true;            // Newer same-TF break supersedes setup
input bool              CancelIfTargetReachedBeforeEntry = true;  // Move happened without us: cancel
input bool              CancelIfInvalidationBreachedBeforeEntry = true; // SL level hit pre-entry: cancel

input group "=== V2 INTRADAY ZONES ==="
input double            IntradayBreakRetestTolerancePoints = 20;  // RBS/SBR zone half-width (points)
input double            IntradayOCLBandPoints  = 30;              // Intraday OCL band half-width
input int               SweepReversalMaxBars   = 20;              // Sweep -> reversal shift window (bars)

input group "=== V2 S/R ==="
input int               SRMinimumTouches       = 2;               // Pivots required per S/R cluster
input double            SRZoneTolerancePoints  = 50;              // Cluster tolerance (points)
input double            SRZoneToleranceATR     = 0.3;             // Cluster tolerance (ATR mult)
input int               SRMaximumAgeBars       = 200;             // Newest pivot age limit (bars)
input bool              SRInvalidateOnCloseThrough = true;        // Close through zone kills it
input double            SRInvalidationBufferPoints = 10;          // Close-through buffer

input group "=== V2 QM (supplementary deterministic rule) ==="
input double            QMZoneTolerancePoints  = 30;              // Shoulder-return zone half-width
input double            QMZoneToleranceATR     = 0.2;             // Shoulder zone (ATR mult)
input int               QMMaximumAgeBars       = 120;             // Shoulder age limit (bars)
input double            QMBreakBufferPoints    = 0;               // Neckline break buffer

input group "=== V2 QUALITY ==="
input bool              UseQualityScoring      = true;            // Compute normalized quality score
input bool              UseQualityGate         = false;           // OFF by default: collect data first
input double            MinimumQualityPercent  = 60.0;            // Gate threshold when enabled

input group "=== V2 TARGETS ==="
input ENUM_INTRADAY_TP_MODE IntradayTakeProfitMode = INTRADAY_TP_HYBRID; // Intraday TP mode
input double            IntradayTargetRR       = 1.5;             // Fixed-RR target / hybrid fallback
input double            IntradayMinimumRR      = 1.0;             // Reject setups below this RR
input double            IntradayFixedTargetPoints = 300;          // For INTRADAY_TP_FIXED_POINTS

input group "=== V2 INTRADAY STOPS ==="
input double            IntradayStopBufferPoints = 10;            // SL buffer beyond zone/extreme (points)
input double            IntradayStopBufferATR  = 0.1;             // SL buffer (ATR mult)

input group "=== V2 RISK MULTIPLIERS (transparent, ceiling still applies) ==="
input double            SniperRiskMultiplier   = 1.0;             // Sniper family risk scale
input double            AlignedIntradayRiskMultiplier = 1.0;      // HTF-aligned intraday scale
input double            CounterTrendRiskMultiplier = 0.5;         // Countertrend intraday scale
input double            NeutralContextRiskMultiplier = 0.75;      // Neutral-HTF intraday scale

input group "=== V2 VISUALS ==="
input bool              DrawIntradayZones      = true;            // Draw armed intraday zones
input bool              KeepHistoricalIntradayObjects = false;    // Keep dead intraday zones on chart

input group "=== TESTING ==="
input int               ATRPeriod              = 14;              // ATR period (all modules)
input int               StatePersistSeconds    = 30;              // State save interval

//============================== GLOBALS ============================
CLogger                g_log;
CNewBarTracker         g_bars;
CMarketDataService     g_md;
CSwingDetector         g_htf_swings;
CSwingDetector         g_conf_swings;
CSwingDetector         g_ltf_swings;
CStructureEngine       g_htf_structure;
CStructureEngine       g_ltf_structure;
CIDMEngine             g_idm;
CPOIEngine             g_poi;
CSessionEngine         g_session;
CLiquidityEngine       g_liquidity;
CQuarterlyTheoryEngine g_qt;
CSMTEngine             g_smt;
CTrendlineEngine       g_trendline;
CEntryZoneEngine       g_entry_zone;
CSetupStateMachine     g_fsm;
CRiskManager           g_risk;
CBrokerValidator       g_validator;
CExecutionEngine       g_exec;
CPositionManager       g_positions;
CAccountProtection     g_protection;
CStateStore            g_store;
CChartRenderer         g_render;
CDashboardPanel        g_panel;

//--- V2: intraday engine stack -------------------------------------
CSwingDetector         g_ctx1_swings;      // IntradayContextTimeframe1 (M15)
CSwingDetector         g_ctx2_swings;      // IntradayContextTimeframe2 (M30)
CStructureEngine       g_ctx1_structure;
CStructureEngine       g_ctx2_structure;
CSupportResistanceEngine g_sr_ctx1;
CSupportResistanceEngine g_sr_ctx2;
CQMEngine              g_qm_entry;
CQMEngine              g_qm_ctx1;
CQMEngine              g_qm_ctx2;
CIntradayOpportunityEngine g_intraday;
CArmedSetupManager     g_setups;
CSetupRouter           g_router;
CTradeJournal          g_journal;
datetime               g_mgr_last_event[3]; // per-slot event guard (entry/ctx1/ctx2)

bool     g_autotrade_enabled = true;   // runtime toggle (panel button)
bool     g_emergency_off     = false;
datetime g_last_persist      = 0;
string   g_last_exec_result  = "-";
double   g_est_next_lot      = 0.0;

//============================== HELPERS ============================
bool ValidateInputs(string &err)
  {
   if(RiskPercent <= 0 && RiskMode != RISK_FIXED_LOT && RiskMode != RISK_FIXED_MONEY)
     { err = "RiskPercent must be positive"; return false; }
   if(MaximumAllowedRiskPercent < RiskPercent && RiskMode == RISK_PERCENT_EQUITY)
     { err = "MaximumAllowedRiskPercent below RiskPercent"; return false; }
   if(TargetRiskReward <= 0)
     { err = "TargetRiskReward must be positive"; return false; }
   if(MinimumAcceptedRR <= 0)
     { err = "MinimumAcceptedRR must be positive"; return false; }
   if(PartialClosePercent < 0 || PartialClosePercent > 100)
     { err = "PartialClosePercent must be 0..100"; return false; }
   if(SwingLeftBars < 1 || SwingRightBars < 1)
     { err = "Swing confirmation bars must be >= 1"; return false; }
   if(PeriodSeconds(EntryTimeframe) > PeriodSeconds(POITimeframe))
     { err = "EntryTimeframe must be <= POITimeframe"; return false; }
   if(PeriodSeconds(ConfirmationTimeframe) > PeriodSeconds(BiasTimeframe))
     { err = "ConfirmationTimeframe must be <= BiasTimeframe"; return false; }
   if(EntryTimeframe == PERIOD_M1 && !AllowM1Entry)
     { err = "M1 entry not allowed (AllowM1Entry=false)"; return false; }
   if(EntryTimeframe == PERIOD_M3 && !AllowM3Entry)
     { err = "M3 entry not allowed (AllowM3Entry=false)"; return false; }
   if(EntryTimeframe == PERIOD_M5 && !AllowM5Entry)
     { err = "M5 entry not allowed (AllowM5Entry=false)"; return false; }
   if(EntryTimeframe != PERIOD_M1 && EntryTimeframe != PERIOD_M3 && EntryTimeframe != PERIOD_M5)
     { err = "EntryTimeframe must be M1, M3 or M5"; return false; }
   if(UseSMT && RequireSMTConfirmation && StringLen(SMTCompanionSymbol) == 0)
     { err = "SMT mandatory but no companion symbol set"; return false; }
   if(UseTradingWindow &&
      TradingWindowStartHour == TradingWindowEndHour &&
      TradingWindowStartMinute == TradingWindowEndMinute)
     { err = "Trading window start equals end (use UseTradingWindow=false for 24h)"; return false; }
   if(UseTSFilter)
     { err = "UseTSFilter must remain false: 'TS' is undefined in the PDF"; return false; }
   //--- V2 intraday validation
   if(EnableIntradayEngine)
     {
      if(PeriodSeconds(IntradayContextTimeframe1) <= PeriodSeconds(EntryTimeframe))
        { err = "IntradayContextTimeframe1 must be above EntryTimeframe"; return false; }
      if(PeriodSeconds(IntradayContextTimeframe2) <= PeriodSeconds(IntradayContextTimeframe1))
        { err = "IntradayContextTimeframe2 must be above IntradayContextTimeframe1"; return false; }
      if(MaximumArmedIntradaySetups < 1)
        { err = "MaximumArmedIntradaySetups must be >= 1"; return false; }
      if(IntradayMinimumRR <= 0 || IntradayTargetRR <= 0)
        { err = "Intraday RR settings must be positive"; return false; }
      if(SRMinimumTouches < 2)
        { err = "SRMinimumTouches must be >= 2"; return false; }
     }
   if(SniperRiskMultiplier <= 0 || SniperRiskMultiplier > 2.0 ||
      AlignedIntradayRiskMultiplier <= 0 || AlignedIntradayRiskMultiplier > 2.0 ||
      CounterTrendRiskMultiplier <= 0 || CounterTrendRiskMultiplier > 2.0 ||
      NeutralContextRiskMultiplier <= 0 || NeutralContextRiskMultiplier > 2.0)
     { err = "Risk multipliers must be in (0..2]; the absolute risk ceiling still applies"; return false; }
   return true;
  }

bool IsNettingAccount(void)
  {
   const ENUM_ACCOUNT_MARGIN_MODE mm =
      (ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE);
   return (mm != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING);
  }

// Foreign (manual or other-EA) position on this symbol?
bool ForeignPositionExists(void)
  {
   for(int i = PositionsTotal() - 1; i >= 0; --i)
     {
      const ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != MagicNumber) return true;
     }
   return false;
  }

int OwnPositionsOverall(void)
  {
   int count = 0;
   for(int i = PositionsTotal() - 1; i >= 0; --i)
     {
      const ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetInteger(POSITION_MAGIC) == MagicNumber) ++count;
     }
   return count;
  }

//============================== EXECUTION ==========================
// Shared position-capacity / ownership gate (Sniper + intraday).
ENUM_REJECT_CODE PositionCapacityGate(string &detail)
  {
   detail = "";
   if(BlockWhenManualPositionExists && ForeignPositionExists())
     { detail = "foreign position on symbol"; return REJ_MANUAL_POSITION_BLOCK; }
   if(IsNettingAccount() && ForeignPositionExists())
     { detail = "netting account: cannot share symbol"; return REJ_MANUAL_POSITION_BLOCK; }
   const int own_sym = g_positions.OwnPositionCount();
   if(!AllowMultiplePositions && own_sym >= 1)
     { detail = "EA position already open"; return REJ_POSITION_ALREADY_EXISTS; }
   if(own_sym >= MaximumPositionsPerSymbol)
     { detail = "per-symbol position limit"; return REJ_POSITION_ALREADY_EXISTS; }
   if(OwnPositionsOverall() >= MaximumPositionsOverall)
     { detail = "overall position limit"; return REJ_POSITION_ALREADY_EXISTS; }
   return REJ_NONE;
  }

// V2: family/context risk multiplier (transparent; ceiling in RiskManager).
double IntradayRiskMultiplier(const ENUM_SETUP_CONTEXT ctx)
  {
   switch(ctx)
     {
      case CONTEXT_HTF_ALIGNED:  return AlignedIntradayRiskMultiplier;
      case CONTEXT_COUNTERTREND: return CounterTrendRiskMultiplier;
      default:                   return NeutralContextRiskMultiplier;
     }
  }

void ExecuteSignal(EntrySignal &signal)
  {
   if(OperatingMode == MODE_VISUAL_ANALYSIS) return;
   if(g_emergency_off)
     { g_fsm.NoteReject(REJ_TRADING_DISABLED, "emergency off"); return; }

   const string dir = signal.bullish ? "BUY" : "SELL";
   g_log.Alert_("SETUP|" + signal.setup_id,
                StringFormat("Setup ready: %s %s sl=%.5f tp=%.5f", dir, _Symbol,
                             signal.sl, signal.tp));

   if(OperatingMode == MODE_SIGNAL_ONLY)
     {
      g_log.Decision(signal.setup_id, SetupStateToString(g_fsm.State()), dir,
                     signal.entry_price, signal.sl, signal.tp, 0, 0, 0,
                     g_validator.SpreadPoints(), "SIGNAL_ONLY", REJ_NONE, "");
      g_fsm.Invalidate(REJ_NONE, "signal-only mode: setup consumed");
      return;
     }
   if(!g_autotrade_enabled)
     { g_fsm.NoteReject(REJ_TRADING_DISABLED, "autotrade toggled off"); return; }

   //--- account protection
   string detail = "";
   ENUM_REJECT_CODE code = g_protection.CanOpenNewTrade(detail);
   if(code != REJ_NONE)
     {
      g_fsm.NoteReject(code, detail);
      g_log.Decision(signal.setup_id, "ENTRY_READY", dir, signal.entry_price,
                     signal.sl, signal.tp, 0, 0, 0, g_validator.SpreadPoints(),
                     "REJECTED", code, detail);
      return;
     }

   //--- position limits / ownership
   code = PositionCapacityGate(detail);
   if(code != REJ_NONE)
     { g_fsm.NoteReject(code, detail); return; }

   //--- risk sizing
   const double entry_ref = (signal.entry_price > 0 ? signal.entry_price
                             : (signal.bullish ? SymbolInfoDouble(_Symbol, SYMBOL_ASK)
                                               : SymbolInfoDouble(_Symbol, SYMBOL_BID)));
   double volume = 0, expected_loss = 0, risk_money = 0;
   code = g_risk.CalculateVolume(signal.bullish, entry_ref, signal.sl,
                                 volume, expected_loss, risk_money,
                                 SniperRiskMultiplier);
   if(code != REJ_NONE)
     {
      g_fsm.NoteReject(code, StringFormat("risk=%.2f loss=%.2f vol=%.2f",
                       risk_money, expected_loss, volume));
      g_log.Decision(signal.setup_id, "ENTRY_READY", dir, entry_ref, signal.sl,
                     signal.tp, risk_money, volume, expected_loss,
                     g_validator.SpreadPoints(), "REJECTED", code, "sizing");
      // sizing failures are structural for this setup - end it
      if(code == REJ_MINIMUM_LOT_EXCEEDS_RISK || code == REJ_RISK_TOO_HIGH)
         g_fsm.Invalidate(code, "risk sizing rejected");
      return;
     }
   g_est_next_lot = volume;

   //--- broker validation
   code = g_validator.Validate(signal.bullish, signal.entry_price, signal.sl,
                               signal.tp, volume, detail);
   if(code != REJ_NONE)
     {
      g_fsm.NoteReject(code, detail);
      g_log.Decision(signal.setup_id, "ENTRY_READY", dir, entry_ref, signal.sl,
                     signal.tp, risk_money, volume, expected_loss,
                     g_validator.SpreadPoints(), "REJECTED", code, detail);
      return; // transient (spread etc.) - FSM stays in ENTRY_READY until expiry
     }

   //--- submit
   ExecutionResult res;
   bool ok = false;
   if(signal.method == ENTRY_MARKET_AFTER_CONFIRMATION)
      ok = g_exec.MarketOrder(signal.bullish, volume, signal.sl, signal.tp,
                              signal.setup_id, res);
   else
     {
      const datetime expiry = TimeCurrent()
         + (datetime)(PendingOrderExpiryBars * PeriodSeconds(EntryTimeframe));
      ok = g_exec.LimitOrder(signal.bullish, volume, signal.entry_price,
                             signal.sl, signal.tp, expiry, signal.setup_id, res);
     }
   g_last_exec_result = StringFormat("%s rc=%u %s", ok ? "OK" : "FAIL",
                                     res.retcode, res.broker_comment);
   g_log.Decision(signal.setup_id, "ORDER", dir, entry_ref, signal.sl, signal.tp,
                  risk_money, volume, expected_loss, g_validator.SpreadPoints(),
                  ok ? "SUBMITTED" : "BROKER_REJECTED",
                  ok ? REJ_NONE : REJ_BROKER_REJECTED, g_last_exec_result);
   if(ok)
     {
      g_fsm.NotifyOrderSubmitted(res.order_ticket);
      if(OperatingMode == MODE_DRY_RUN)
        {
         // dry run: no real order will ever fill - complete the cycle
         g_fsm.NotifyPositionClosed();
        }
      if(DrawEntrySLTP && OperatingMode != MODE_DRY_RUN)
        {
         const datetime now = TimeCurrent();
         g_render.DrawLevel("ENTRY", now, entry_ref, now + PeriodSeconds(EntryTimeframe) * 20, clrDodgerBlue, STYLE_SOLID);
         g_render.DrawLevel("SL", now, signal.sl, now + PeriodSeconds(EntryTimeframe) * 20, clrOrangeRed, STYLE_DASH);
         g_render.DrawLevel("TP", now, signal.tp, now + PeriodSeconds(EntryTimeframe) * 20, clrSeaGreen, STYLE_DASH);
        }
     }
   else
      g_fsm.Invalidate(REJ_BROKER_REJECTED, g_last_exec_result);
  }

//====================== V2: INTRADAY EXECUTION =====================
string IntradayZoneObjectName(const IntradaySetup &s)
  {
   return g_render.Name("IZ_" + SetupFamilyToString(s.family) +
                        (s.bullish ? "_B" : "_S"), s.structure_time);
  }

void DrawIntradayZone(const IntradaySetup &s)
  {
   if(!DrawIntradayZones) return;
   g_render.DrawZone("IZ_" + SetupFamilyToString(s.family) + (s.bullish ? "_B" : "_S"),
                     s.structure_time, s.zone_high,
                     TimeCurrent() + PeriodSeconds(s.source_tf) * 20,
                     s.zone_low, s.bullish ? clrDarkSlateGray : clrIndigo);
  }

void RemoveIntradayZone(const IntradaySetup &s)
  {
   if(KeepHistoricalIntradayObjects) return;
   ObjectDelete(0, IntradayZoneObjectName(s));
  }

// Route freshly detected candidates through the SetupRouter.
void ProcessIntradayCandidates(IntradaySetup &cands[])
  {
   const int n = ArraySize(cands);
   if(n == 0) return;
   //--- sniper conflict context
   EntryZone sniper_zone;
   const bool sniper_active = g_fsm.CommitmentActive() && g_fsm.GetZone(sniper_zone);
   for(int i = 0; i < n; ++i)
     {
      //--- optional quality gate (off by default: data collection first)
      if(UseQualityGate && UseQualityScoring &&
         cands[i].quality_percent < MinimumQualityPercent)
        {
         g_log.Rejection(cands[i].id, REJ_QUALITY_GATE,
                         StringFormat("quality %.0f%% < %.0f%%",
                                      cands[i].quality_percent, MinimumQualityPercent));
         continue;
        }
      g_router.Route(cands[i], sniper_active,
                     sniper_active ? g_fsm.IsBullish() : true,
                     sniper_active ? sniper_zone.high : 0.0,
                     sniper_active ? sniper_zone.low : 0.0);
     }
  }

// Place the resting limit order for an ARMED pending-limit setup.
// Transient broker conditions leave the setup ARMED for a later retry;
// structural failures cancel it.
void PlaceIntradayPending(const int idx)
  {
   IntradaySetup s;
   if(!g_setups.Get(idx, s)) return;
   if(s.state != INTRADAY_ARMED || s.touch_mode != TOUCH_PENDING_LIMIT) return;
   if(s.pending_ticket != 0) return;

   //--- broker distance: a limit order must rest beyond the stops level
   const double pt = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   const double stops = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * pt;
   const double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   const double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   if(s.bullish  && (ask - s.entry_price) < stops) return;  // too close: retry later
   if(!s.bullish && (s.entry_price - bid) < stops) return;

   double volume = 0, expected_loss = 0, risk_money = 0;
   ENUM_REJECT_CODE code = g_risk.CalculateVolume(s.bullish, s.entry_price, s.sl,
                                                  volume, expected_loss, risk_money,
                                                  IntradayRiskMultiplier(s.context));
   if(code != REJ_NONE)
     {
      g_log.Decision(s.id, "INTRADAY_ARMED", s.bullish ? "BUY" : "SELL", s.entry_price,
                     s.sl, s.tp, risk_money, volume, expected_loss,
                     g_validator.SpreadPoints(), "REJECTED", code, "intraday sizing");
      g_setups.MarkExecutionFailed(idx, CANCEL_RISK_REJECTED);
      return;
     }
   g_est_next_lot = volume;

   string detail = "";
   code = g_validator.Validate(s.bullish, s.entry_price, s.sl, s.tp, volume, detail);
   if(code != REJ_NONE)
     {
      g_log.Decision(s.id, "INTRADAY_ARMED", s.bullish ? "BUY" : "SELL", s.entry_price,
                     s.sl, s.tp, risk_money, volume, expected_loss,
                     g_validator.SpreadPoints(), "REJECTED", code, detail);
      // spread/market conditions are transient - keep the setup armed
      if(code != REJ_SPREAD_TOO_HIGH && code != REJ_MARKET_CLOSED)
         g_setups.MarkExecutionFailed(idx, CANCEL_BROKER_REJECTED);
      return;
     }

   ExecutionResult res;
   const bool ok = g_exec.LimitOrder(s.bullish, volume, s.entry_price, s.sl, s.tp,
                                     s.expiry_time, s.id, res);
   g_last_exec_result = StringFormat("%s rc=%u %s", ok ? "OK" : "FAIL",
                                     res.retcode, res.broker_comment);
   g_log.Decision(s.id, "INTRADAY_PENDING", s.bullish ? "BUY" : "SELL", s.entry_price,
                  s.sl, s.tp, risk_money, volume, expected_loss,
                  g_validator.SpreadPoints(),
                  ok ? "SUBMITTED" : "BROKER_REJECTED",
                  ok ? REJ_NONE : REJ_BROKER_REJECTED, g_last_exec_result);
   if(!ok)
     {
      g_setups.MarkExecutionFailed(idx, CANCEL_BROKER_REJECTED);
      return;
     }
   if(OperatingMode == MODE_DRY_RUN)
     {
      g_setups.MarkOrderSubmitted(idx, 0, volume, risk_money);
      g_setups.CompleteDryRun(idx);
      return;
     }
   g_setups.MarkOrderSubmitted(idx, res.order_ticket, volume, risk_money);
   DrawIntradayZone(s);
  }

// Execute an ARMED market-on-tick setup whose entry was touched THIS tick.
// No candle-close wait: touch means execute.
void ExecuteIntradayMarket(const string id)
  {
   const int idx = g_setups.IndexOfId(id);
   if(idx < 0) return;
   IntradaySetup s;
   if(!g_setups.Get(idx, s)) return;
   if(s.state != INTRADAY_ARMED) return;
   if(OperatingMode == MODE_VISUAL_ANALYSIS) return;
   if(g_emergency_off)
     { g_setups.Cancel(idx, CANCEL_PROTECTION_LOCK); return; }
   if(!g_autotrade_enabled && OperatingMode == MODE_AUTOTRADE)
      return;   // toggled off: stay armed, do not execute

   g_log.Alert_("ISETUP|" + s.id,
                StringFormat("Intraday touch: %s %s %s entry=%.5f sl=%.5f tp=%.5f q=%.0f%%",
                             s.bullish ? "BUY" : "SELL", SetupFamilyToString(s.family),
                             _Symbol, s.entry_price, s.sl, s.tp, s.quality_percent));
   if(OperatingMode == MODE_SIGNAL_ONLY)
     {
      g_log.Decision(s.id, "INTRADAY_TOUCH", s.bullish ? "BUY" : "SELL", s.entry_price,
                     s.sl, s.tp, 0, 0, 0, g_validator.SpreadPoints(),
                     "SIGNAL_ONLY", REJ_NONE, SetupFamilyToString(s.family));
      g_setups.CompleteDryRun(idx);
      return;
     }

   //--- account protection + capacity (same gates as the Sniper path)
   string detail = "";
   ENUM_REJECT_CODE code = g_protection.CanOpenNewTrade(detail);
   if(code != REJ_NONE)
     { g_log.Rejection(s.id, code, detail); g_setups.Cancel(idx, CANCEL_PROTECTION_LOCK); return; }
   code = PositionCapacityGate(detail);
   if(code != REJ_NONE)
     { g_log.Rejection(s.id, code, detail); return; }   // may free up: stay armed

   const double entry_ref = s.bullish ? SymbolInfoDouble(_Symbol, SYMBOL_ASK)
                                      : SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double volume = 0, expected_loss = 0, risk_money = 0;
   code = g_risk.CalculateVolume(s.bullish, entry_ref, s.sl, volume, expected_loss,
                                 risk_money, IntradayRiskMultiplier(s.context));
   if(code != REJ_NONE)
     {
      g_log.Decision(s.id, "INTRADAY_TOUCH", s.bullish ? "BUY" : "SELL", entry_ref,
                     s.sl, s.tp, risk_money, volume, expected_loss,
                     g_validator.SpreadPoints(), "REJECTED", code, "intraday sizing");
      g_setups.MarkExecutionFailed(idx, CANCEL_RISK_REJECTED);
      return;
     }
   g_est_next_lot = volume;
   code = g_validator.Validate(s.bullish, 0.0, s.sl, s.tp, volume, detail);
   if(code != REJ_NONE)
     {
      g_log.Rejection(s.id, code, detail);
      if(code != REJ_SPREAD_TOO_HIGH && code != REJ_MARKET_CLOSED)
         g_setups.MarkExecutionFailed(idx, CANCEL_BROKER_REJECTED);
      return;   // transient: the next touching tick retries
     }

   ExecutionResult res;
   const bool ok = g_exec.MarketOrder(s.bullish, volume, s.sl, s.tp, s.id, res);
   g_last_exec_result = StringFormat("%s rc=%u %s", ok ? "OK" : "FAIL",
                                     res.retcode, res.broker_comment);
   g_log.Decision(s.id, "INTRADAY_MARKET", s.bullish ? "BUY" : "SELL", entry_ref,
                  s.sl, s.tp, risk_money, volume, expected_loss,
                  g_validator.SpreadPoints(),
                  ok ? "SUBMITTED" : "BROKER_REJECTED",
                  ok ? REJ_NONE : REJ_BROKER_REJECTED, g_last_exec_result);
   if(!ok)
     {
      g_setups.MarkExecutionFailed(idx, CANCEL_BROKER_REJECTED);
      return;
     }
   if(OperatingMode == MODE_DRY_RUN)
     {
      g_setups.CompleteDryRun(idx);
      return;
     }
   g_setups.MarkMarketFilled(idx, res.order_ticket, volume, risk_money,
                             res.executed_price > 0 ? res.executed_price : entry_ref);
   DrawIntradayZone(s);
  }

// Arm VALIDATED candidates and (re)place pendings, respecting the gates.
// Called once per closed entry-TF bar.
void TryArmIntradaySetups(void)
  {
   if(!g_intraday.Enabled()) return;
   if(g_emergency_off || (!g_autotrade_enabled && OperatingMode == MODE_AUTOTRADE)) return;
   if(!g_session.TradingWindowOpen()) return;
   const double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   const double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   string detail = "";
   for(int i = g_setups.Count() - 1; i >= 0; --i)
     {
      IntradaySetup s;
      if(!g_setups.Get(i, s)) continue;
      if(s.state == INTRADAY_VALIDATED)
        {
         //--- committing gates checked BEFORE arming so a blocked setup
         //    simply waits (it is re-evaluated next bar until expiry)
         if(g_protection.CanOpenNewTrade(detail) != REJ_NONE) continue;
         if(PositionCapacityGate(detail) != REJ_NONE) continue;
         if(!g_setups.Arm(i, bid, ask)) continue;
         if(!g_setups.Get(i, s)) continue;   // refresh state after arming
        }
      if(s.state == INTRADAY_ARMED && s.touch_mode == TOUCH_PENDING_LIMIT &&
         s.pending_ticket == 0 && OperatingMode != MODE_SIGNAL_ONLY &&
         OperatingMode != MODE_VISUAL_ANALYSIS)
         PlaceIntradayPending(i);
     }
  }

// Drain terminal setups into the trade-intelligence journal.
void DrainIntradayJournal(void)
  {
   IntradaySetup done;
   while(g_setups.DrainTerminal(done))
     {
      RemoveIntradayZone(done);
      g_journal.LogSetup(_Symbol, done);
     }
  }

//============================== PERSISTENCE ========================
void PersistState(void)
  {
   g_fsm.SaveTo(g_store);
   g_setups.SaveTo(g_store);
   double day_eq, week_eq, peak;
   datetime day_a, week_a;
   g_protection.SaveTo(day_eq, week_eq, peak, day_a, week_a);
   g_store.SetD("prot_day_eq", day_eq);
   g_store.SetD("prot_week_eq", week_eq);
   g_store.SetD("prot_peak", peak);
   g_store.SetT("prot_day_anchor", day_a);
   g_store.SetT("prot_week_anchor", week_a);
   g_store.SetI("autotrade", g_autotrade_enabled ? 1 : 0);
   g_store.Save();
   g_last_persist = TimeCurrent();
  }

void RestoreState(void)
  {
   if(!g_store.Load()) return;
   g_protection.RestoreFrom(g_store.GetD("prot_day_eq"), g_store.GetD("prot_week_eq"),
                            g_store.GetD("prot_peak"), g_store.GetT("prot_day_anchor"),
                            g_store.GetT("prot_week_anchor"));
   g_autotrade_enabled = (g_store.GetI("autotrade", 1) == 1);
   g_fsm.RestoreFrom(g_store, GetPointer(g_poi));
   if(EnableIntradayEngine)
      g_setups.RestoreFrom(g_store);   // reconciles pendings; never duplicates
  }

//============================== PANEL ==============================
void RefreshPanel(void)
  {
   if(!ShowPanel) return;
   string rows[];
   ArrayResize(rows, 40);
   int i = 0;
   string mode_names[4];
   mode_names[0] = "AUTOTRADE"; mode_names[1] = "SIGNAL_ONLY";
   mode_names[2] = "DRY_RUN";   mode_names[3] = "VISUAL";
   rows[i++] = StringFormat("%s v%s  [%s]%s%s", ALCH_EA_NAME, ALCH_EA_VERSION,
                            mode_names[(int)OperatingMode],
                            g_intraday.Enabled() ? " +INTRADAY" : " SNIPER-ONLY",
                            g_emergency_off ? "  ** EMERGENCY OFF **" : "");
   rows[i++] = StringFormat("Symbol: %s  Magic: %I64d  Account: %s", _Symbol, MagicNumber,
                            IsNettingAccount() ? "NETTING" : "HEDGING");
   rows[i++] = StringFormat("Autotrade: %s | Terminal: %s", g_autotrade_enabled ? "ON" : "OFF",
                            TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) ? "allowed" : "BLOCKED");
   rows[i++] = StringFormat("Balance: %.2f  Equity: %.2f  FreeMargin: %.2f",
                            AccountInfoDouble(ACCOUNT_BALANCE), AccountInfoDouble(ACCOUNT_EQUITY),
                            AccountInfoDouble(ACCOUNT_MARGIN_FREE));
   rows[i++] = StringFormat("Spread: %.1f pts  Risk: %.2f%%  Est lot: %.2f",
                            g_validator.SpreadPoints(), RiskPercent, g_est_next_lot);
   rows[i++] = StringFormat("Time srv: %s | strat(%s): %s",
                            TimeToString(TimeCurrent(), TIME_MINUTES),
                            g_session.ClockModeName(),
                            TimeToString(g_session.StrategyNow(), TIME_MINUTES));
   rows[i++] = "HTF bias: " + BiasToString(g_htf_structure.Bias());
   POIZone poi;
   rows[i++] = (g_poi.Get(poi) && poi.active)
               ? StringFormat("POI(%s): %s [%.5f..%.5f] hits=%d", poi.source,
                              poi.bullish ? "BUY" : "SELL", poi.low, poi.high, poi.mitigations)
               : "POI: none";
   rows[i++] = "State: " + SetupStateToString(g_fsm.State()) +
               (g_fsm.SetupId() != "" ? " (" + g_fsm.SetupId() + ")" : "");
   SweepEvent sweep;
   rows[i++] = g_fsm.GetSweep(sweep)
               ? StringFormat("Sweep: %s @%.5f ext %.5f", sweep.source, sweep.level, sweep.extreme)
               : "Sweep: -";
   StructureEvent shift;
   rows[i++] = g_fsm.GetShift(shift)
               ? StringFormat("Shift: %s %s @%.5f", shift.bullish ? "bull" : "bear",
                              shift.is_choch ? "CHOCH" : "BOS", shift.broken_level)
               : "Shift: -";
   //--- V2: IDM market condition vs the ACTIVE setup's IDM gate. An old
   //    cleared IDM never masquerades as the current setup's confirmation.
   IDMLevel idm;
   rows[i++] = (UseIDMConfirmation && g_idm.Get(g_fsm.IsBullish(), idm))
               ? StringFormat("IDM market: %.5f %s", idm.price, idm.cleared ? "CLEARED" : "pending")
               : "IDM market: " + (UseIDMConfirmation ? "-" : "disabled");
   string idm_gate;
   if(!UseIDMConfirmation)
      idm_gate = "disabled";
   else if(g_fsm.State() < ST_LTF_STRUCTURE_SHIFT_CONFIRMED)
      idm_gate = "NOT YET APPLICABLE";
   else if(g_fsm.State() == ST_LTF_STRUCTURE_SHIFT_CONFIRMED)
     {
      SweepEvent gate_sweep;
      idm_gate = (g_fsm.GetSweep(gate_sweep) &&
                  g_idm.ConfirmedFor(g_fsm.IsBullish(), gate_sweep.confirm_time))
                 ? "PASSED" : "waiting";
     }
   else
      idm_gate = "PASSED";
   rows[i++] = "IDM setup gate: " + idm_gate;
   EntryZone zone;
   rows[i++] = g_fsm.GetZone(zone)
               ? StringFormat("Zone %s: [%.5f..%.5f]", zone.kind, zone.low, zone.high)
               : "Zone: -";
   rows[i++] = StringFormat("Session: %s%s", g_session.TradingWindowOpen() ? "open" : "closed",
                            g_session.AsiaEnabled()
                            ? (g_session.AsiaRangeComplete()
                               ? StringFormat(" | Asia %.5f/%.5f", g_session.AsiaLow(), g_session.AsiaHigh())
                               : " | Asia forming")
                            : "");
   rows[i++] = g_qt.Enabled()
               ? StringFormat("QT: Q%d%s", g_qt.CurrentQuarter(),
                              g_qt.ManipulationSeen() ? " (manip seen)" : "")
               : "QT: disabled";
   rows[i++] = g_smt.Enabled()
               ? ("SMT vs " + g_smt.Companion() + (g_smt.CompanionOK() ? "" : " (NO DATA)"))
               : "SMT: disabled";
   rows[i++] = StringFormat("Trades today: %d  DayPnL: %.2f  WeekPnL: %.2f",
                            g_protection.TradesToday(), g_protection.DailyPnL(),
                            g_protection.WeeklyPnL());
   rows[i++] = "Protection: " + (g_protection.LockReason() == "" ? "ok" : g_protection.LockReason());

   //--- V2: current blocker vs previous (historical) reject
   ENUM_REJECT_CODE blocker_code;
   string blocker_detail;
   rows[i++] = "Current blocker: " +
               (g_fsm.CurrentBlocker(blocker_code, blocker_detail)
                ? RejectCodeToString(blocker_code) +
                  (blocker_detail != "" ? " - " + blocker_detail : "")
                : "-");
   if(g_fsm.PreviousReject() != REJ_NONE)
      rows[i++] = StringFormat("Previous reject: %s (%d min ago)",
                               RejectCodeToString(g_fsm.PreviousReject()),
                               (int)((TimeCurrent() - g_fsm.PreviousRejectTime()) / 60));
   else
      rows[i++] = "Previous reject: -";

   //--- V2: intraday engine status
   if(g_intraday.Enabled())
     {
      rows[i++] = StringFormat("Ctx %s: %s | %s: %s",
                               TimeframeTag(IntradayContextTimeframe1),
                               BiasToString(g_ctx1_structure.Bias()),
                               TimeframeTag(IntradayContextTimeframe2),
                               BiasToString(g_ctx2_structure.Bias()));
      rows[i++] = StringFormat("Intraday: %d live, %d armed/pending (max %d)",
                               g_setups.Count(), g_setups.ArmedOrPendingCount(),
                               MaximumArmedIntradaySetups);
      IntradaySetup best;
      if(g_setups.Best(best))
        {
         rows[i++] = StringFormat("Best: %s %s %s %s q=%.0f%%(%s) [%s]",
                                  SetupFamilyToString(best.family),
                                  best.bullish ? "BUY" : "SELL",
                                  TimeframeTag(best.source_tf),
                                  SetupContextToString(best.context),
                                  best.quality_percent, best.quality_grade,
                                  IntradayStateToString(best.state));
         rows[i++] = StringFormat("  zone %s [%.5f..%.5f]  entry=%.5f",
                                  best.zone_type, best.zone_low, best.zone_high,
                                  best.entry_price);
         rows[i++] = StringFormat("  sl=%.5f tp=%.5f RR=%.2f  pending:%s",
                                  best.sl, best.tp, best.planned_rr,
                                  best.pending_ticket > 0
                                  ? "#" + (string)best.pending_ticket : "none");
         const long age_min = (long)(TimeCurrent() - best.created_time) / 60;
         const long ttl_min = best.expiry_time > 0
                              ? (long)(best.expiry_time - TimeCurrent()) / 60 : 0;
         rows[i++] = StringFormat("  age %d min / expires in %d min | cancel if: opp.structure/newer/%.5f/%.5f",
                                  (int)age_min, (int)ttl_min, best.tp, best.invalidation_price);
        }
      else
         rows[i++] = "Best: -";
     }
   rows[i++] = "Last exec: " + g_last_exec_result;
   ArrayResize(rows, i);
   g_panel.Render(rows);
  }

//============================== EVENTS =============================
int OnInit(void)
  {
   string err = "";
   if(!ValidateInputs(err))
     {
      Print("[" + string(ALCH_EA_NAME) + "] INVALID INPUTS: " + err);
      return INIT_PARAMETERS_INCORRECT;
     }

   g_log.Init(_Symbol, MagicNumber, LogLevel, WriteCSVLog, WriteStateTransitionLog,
              WriteRejectedSetupLog, MaximumLogFileSize,
              AlertsTerminal, AlertsPush, AlertsEmail);
   g_md.Init(GetPointer(g_log));

   //--- warm up history
   for(int a = 0; a < 3; ++a)
     {
      if(g_md.HasHistory(_Symbol, BiasTimeframe, SwingLookbackBars / 2) &&
         g_md.HasHistory(_Symbol, EntryTimeframe, 100)) break;
      Sleep(200);
     }

   //--- engines
   g_htf_swings.Configure(_Symbol, POITimeframe, SwingLeftBars, SwingRightBars,
                          MinimumSwingDistancePoints, MinimumSwingDistanceATR,
                          ATRPeriod, SwingLookbackBars, GetPointer(g_md), GetPointer(g_log));
   g_conf_swings.Configure(_Symbol, ConfirmationTimeframe, SwingLeftBars, SwingRightBars,
                           MinimumSwingDistancePoints, MinimumSwingDistanceATR,
                           ATRPeriod, SwingLookbackBars, GetPointer(g_md), GetPointer(g_log));
   g_ltf_swings.Configure(_Symbol, EntryTimeframe, SwingLeftBars, SwingRightBars,
                          0, 0, ATRPeriod, SwingLookbackBars, GetPointer(g_md), GetPointer(g_log));
   g_htf_structure.Configure(_Symbol, POITimeframe, GetPointer(g_htf_swings), GetPointer(g_md),
                             GetPointer(g_log), StructureBreakMode, StructureBreakBufferPoints,
                             StructureBreakBufferATR, ATRPeriod,
                             RequireDisplacementForBOS, MinimumDisplacementBodyATR);
   g_ltf_structure.Configure(_Symbol, EntryTimeframe, GetPointer(g_ltf_swings), GetPointer(g_md),
                             GetPointer(g_log), StructureBreakMode, StructureBreakBufferPoints,
                             StructureBreakBufferATR, ATRPeriod,
                             RequireDisplacementForBOS, MinimumDisplacementBodyATR);
   g_idm.Configure(_Symbol, EntryTimeframe, GetPointer(g_md), GetPointer(g_log),
                   UseIDMConfirmation, IDMMinimumPullbackBars, IDMMaximumPullbackBars,
                   IDMBreakMode, IDMBufferPoints);
   g_poi.Configure(_Symbol, POITimeframe, GetPointer(g_md), GetPointer(g_log),
                   POIMode, POIZoneMode, POICustomZonePercent, POIMaxAgeBars,
                   POIMaxMitigations, InvalidatePOIOnCloseThrough, POIInvalidationBuffer,
                   RequireFreshPOI, OCLBandPoints);
   g_session.Configure(_Symbol, GetPointer(g_log), SessionClockMode, CustomUTCOffsetHours,
                       UseUSDSTAdjustment, BrokerTimeOffsetOverride,
                       UseAsiaRange, AsiaStartHour, AsiaStartMinute, AsiaEndHour, AsiaEndMinute,
                       UseTradingWindow, TradingWindowStartHour, TradingWindowStartMinute,
                       TradingWindowEndHour, TradingWindowEndMinute);
   g_liquidity.Configure(_Symbol, EntryTimeframe, GetPointer(g_md), GetPointer(g_log),
                         GetPointer(g_conf_swings), GetPointer(g_session),
                         LiquidityUseSwings, LiquidityUseEqualLevels,
                         LiquidityUseDailyLevels, LiquidityUseWeeklyLevels, UseAsiaRange,
                         LiquiditySweepMinimumPoints, LiquiditySweepMinimumATR, ATRPeriod,
                         LiquiditySweepMaximumDistanceFromPOI, SweepReclaimRequired,
                         SweepReclaimBars, EqualLevelTolerancePoints, LiquidityLookbackBars);
   g_qt.Configure(_Symbol, GetPointer(g_session), GetPointer(g_md), GetPointer(g_log),
                  UseQuarterlyTheory, QTMode, QTAnchorHour, QTAnchorMinute,
                  QTCycleDurationMinutes, AllowedEntryQuarters,
                  RequireManipulationBeforeDistribution);
   const string companion = (StringLen(SMTCompanionSymbol) > 0
                             ? SMTCompanionSymbol + CompanionSymbolSuffix : "");
   g_smt.Configure(_Symbol, companion, GetPointer(g_md), GetPointer(g_log),
                   UseSMT, RequireSMTConfirmation, SMTRelationship, SMTTimeframe,
                   SMTLookbackBars, SMTMaximumTimeDifferenceBars, SMTSwingTolerancePoints, 2);
   g_trendline.Configure(_Symbol, EntryTimeframe, GetPointer(g_md), GetPointer(g_ltf_swings),
                         GetPointer(g_log), UseTrendlineKey, TrendlineTouchTolerancePoints,
                         TrendlineTouchToleranceATR, ATRPeriod, MinimumBarsBetweenTouches,
                         MaximumBarsBetweenTouches, RequireRejectionAtThirdTouch,
                         AllowBrokenTrendline);
   g_entry_zone.Configure(_Symbol, EntryTimeframe, GetPointer(g_md), GetPointer(g_log),
                          EntryZoneMode, UseOCL, (UseRBS || UseSBR), UseEngulfingOrderBlock,
                          EngulfingMode, MinimumEngulfingBodyRatio, OCLBandPoints,
                          BreakRetestTolerancePoints, MaximumRetestBars, EntryZoneExpiryBars);
   g_fsm.Wire(_Symbol, EntryTimeframe, GetPointer(g_log), GetPointer(g_md),
              GetPointer(g_htf_structure), GetPointer(g_poi), GetPointer(g_liquidity),
              GetPointer(g_ltf_structure), GetPointer(g_idm), GetPointer(g_entry_zone),
              GetPointer(g_session), GetPointer(g_qt), GetPointer(g_smt),
              GetPointer(g_trendline));
   g_fsm.Configure(AllowCounterTrendTrading, POIActiveTimeoutBars, SetupExpiryBars,
                   CooldownBars, EntryMethod, EntryZonePercentage, PendingOrderExpiryBars,
                   CancelPendingOnPOIInvalidation, MaximumEntryDistancePoints,
                   StopLossMode, StopBufferPoints, StopBufferATR, SLATRMultiplier,
                   MinimumStopATR, MaximumStopATR, ATRPeriod,
                   RejectIfStopTooWide, RejectIfStopTooNarrow,
                   TakeProfitMode, TargetRiskReward, MinimumAcceptedRR,
                   UseIDMConfirmation, RequireSMTConfirmation, UseTSFilter);
   g_risk.Configure(_Symbol, GetPointer(g_log), RiskMode, RiskPercent, FixedRiskMoney,
                    FixedLot, MaximumAllowedRiskPercent, EstimatedCommissionPerLotRoundTurn,
                    MaximumRiskOvershootPercent, SkipIfMinimumLotExceedsRisk);
   g_validator.Configure(_Symbol, GetPointer(g_log), MaximumSpreadPoints,
                         MaximumSpreadAsFractionOfStop, MinimumFreeMarginAfterTradePercent,
                         MaximumMarginUsagePercent, RejectOnMarginCalculationFailure);
   g_exec.Configure(_Symbol, MagicNumber, GetPointer(g_log), GetPointer(g_validator),
                    MaxOrderRetries, OrderRetryDelayMs, MaximumSlippagePoints,
                    OperatingMode == MODE_DRY_RUN);
   g_positions.Configure(_Symbol, MagicNumber, GetPointer(g_log), GetPointer(g_exec),
                         GetPointer(g_md), GetPointer(g_ltf_swings), EntryTimeframe,
                         UseBreakEven, BreakEvenTriggerRR, BreakEvenLockRR,
                         TrailingMode, TrailingStartRR, TrailingATRMultiplier, ATRPeriod,
                         TrailOnlyAfterClosedBar, PartialTakeProfitEnabled,
                         PartialTakeProfitRR, PartialClosePercent, MaximumTradeDurationBars,
                         CloseAtSessionEnd, CloseOnOppositeStructureShift);
   g_protection.Configure(_Symbol, MagicNumber, GetPointer(g_log), GetPointer(g_session),
                          GetPointer(g_risk), MaximumTradesPerDay, MaximumTradesPerSession,
                          MaximumConsecutiveLosses, CooldownBarsAfterLoss,
                          CooldownMinutesAfterLoss, DailyLossLimitPercent, DailyLossLimitMoney,
                          WeeklyLossLimitPercent, MaximumEquityDrawdownPercent,
                          MaximumOpenRiskPercent, StopAfterDailyProfitPercent,
                          CloseEAPositionsAtEquityStop, DisableNewTradesAtEquityStop, true,
                          PeriodSeconds(EntryTimeframe));
   g_store.Init(_Symbol, MagicNumber, GetPointer(g_log));
   g_render.Configure(_Symbol, DrawPOI || DrawStructure || DrawLiquidity || DrawEntrySLTP ||
                      (EnableIntradayEngine && DrawIntradayZones),
                      MaximumHistoricalObjects, KeepHistoricalObjects);
   g_panel.Configure(ShowPanel);

   //--- V2: intraday stack --------------------------------------------
   IntradayEngineConfig icfg;
   icfg.enable_rbs       = EnableRBSSetup;
   icfg.enable_sbr       = EnableSBRSetup;
   icfg.enable_ocl       = EnableOCLSetup;
   icfg.enable_eob       = EnableEOBSetup;
   icfg.enable_sweep_rev = EnableSweepReversalSetup;
   icfg.enable_sr        = EnableSupportResistanceSetup;
   icfg.enable_qm        = EnableQMSetup;
   icfg.allow_countertrend = AllowIntradayCounterTrend;
   icfg.allow_neutral      = AllowIntradayWhenHTFNeutral;
   icfg.break_retest_tol_points = IntradayBreakRetestTolerancePoints;
   icfg.ocl_band_points  = IntradayOCLBandPoints;
   icfg.engulf_mode      = EngulfingMode;
   icfg.min_engulf_body_ratio = MinimumEngulfingBodyRatio;
   icfg.placement        = IntradayEntryPlacement;
   icfg.custom_zone_percent = IntradayCustomZonePercent;
   icfg.touch_mode       = IntradayTouchMode;
   icfg.tp_mode          = IntradayTakeProfitMode;
   icfg.target_rr        = IntradayTargetRR;
   icfg.min_rr           = IntradayMinimumRR;
   icfg.fixed_target_points = IntradayFixedTargetPoints;
   icfg.sl_buffer_points = IntradayStopBufferPoints;
   icfg.sl_buffer_atr    = IntradayStopBufferATR;
   icfg.atr_period       = ATRPeriod;
   icfg.max_age_bars_m5  = IntradayMaxAgeBarsM5;
   icfg.max_age_bars_m15 = IntradayMaxAgeBarsM15;
   icfg.max_age_bars_m30 = IntradayMaxAgeBarsM30;
   icfg.sweep_rev_max_bars = SweepReversalMaxBars;
   icfg.min_move_away_atr  = IntradayMinimumMoveAwayATR;
   icfg.min_disp_body_atr  = MinimumDisplacementBodyATR;
   icfg.use_idm          = UseIDMConfirmation;
   icfg.use_smt          = UseSMT;
   icfg.use_qt           = UseQuarterlyTheory;
   icfg.use_quality_scoring = UseQualityScoring;

   if(EnableIntradayEngine)
     {
      g_ctx1_swings.Configure(_Symbol, IntradayContextTimeframe1, SwingLeftBars, SwingRightBars,
                              MinimumSwingDistancePoints, MinimumSwingDistanceATR,
                              ATRPeriod, SwingLookbackBars, GetPointer(g_md), GetPointer(g_log));
      g_ctx2_swings.Configure(_Symbol, IntradayContextTimeframe2, SwingLeftBars, SwingRightBars,
                              MinimumSwingDistancePoints, MinimumSwingDistanceATR,
                              ATRPeriod, SwingLookbackBars, GetPointer(g_md), GetPointer(g_log));
      g_ctx1_structure.Configure(_Symbol, IntradayContextTimeframe1, GetPointer(g_ctx1_swings),
                                 GetPointer(g_md), GetPointer(g_log), StructureBreakMode,
                                 StructureBreakBufferPoints, StructureBreakBufferATR, ATRPeriod,
                                 RequireDisplacementForBOS, MinimumDisplacementBodyATR);
      g_ctx2_structure.Configure(_Symbol, IntradayContextTimeframe2, GetPointer(g_ctx2_swings),
                                 GetPointer(g_md), GetPointer(g_log), StructureBreakMode,
                                 StructureBreakBufferPoints, StructureBreakBufferATR, ATRPeriod,
                                 RequireDisplacementForBOS, MinimumDisplacementBodyATR);
      g_sr_ctx1.Configure(_Symbol, IntradayContextTimeframe1, GetPointer(g_ctx1_swings),
                          GetPointer(g_md), GetPointer(g_log), EnableSupportResistanceSetup,
                          SRMinimumTouches, SRZoneTolerancePoints, SRZoneToleranceATR,
                          ATRPeriod, SRMaximumAgeBars, SRInvalidateOnCloseThrough,
                          SRInvalidationBufferPoints);
      g_sr_ctx2.Configure(_Symbol, IntradayContextTimeframe2, GetPointer(g_ctx2_swings),
                          GetPointer(g_md), GetPointer(g_log), EnableSupportResistanceSetup,
                          SRMinimumTouches, SRZoneTolerancePoints, SRZoneToleranceATR,
                          ATRPeriod, SRMaximumAgeBars, SRInvalidateOnCloseThrough,
                          SRInvalidationBufferPoints);
      g_qm_entry.Configure(_Symbol, EntryTimeframe, GetPointer(g_ltf_swings), GetPointer(g_md),
                           GetPointer(g_log), EnableQMSetup, QMZoneTolerancePoints,
                           QMZoneToleranceATR, ATRPeriod, QMMaximumAgeBars, QMBreakBufferPoints);
      g_qm_ctx1.Configure(_Symbol, IntradayContextTimeframe1, GetPointer(g_ctx1_swings),
                          GetPointer(g_md), GetPointer(g_log), EnableQMSetup,
                          QMZoneTolerancePoints, QMZoneToleranceATR, ATRPeriod,
                          QMMaximumAgeBars, QMBreakBufferPoints);
      g_qm_ctx2.Configure(_Symbol, IntradayContextTimeframe2, GetPointer(g_ctx2_swings),
                          GetPointer(g_md), GetPointer(g_log), EnableQMSetup,
                          QMZoneTolerancePoints, QMZoneToleranceATR, ATRPeriod,
                          QMMaximumAgeBars, QMBreakBufferPoints);
     }
   g_intraday.Configure(_Symbol, EntryTimeframe, GetPointer(g_md), GetPointer(g_log),
                        GetPointer(g_htf_structure), GetPointer(g_liquidity),
                        GetPointer(g_idm), GetPointer(g_smt), GetPointer(g_qt),
                        EnableIntradayEngine, icfg);
   if(EnableIntradayEngine)
     {
      g_intraday.AttachTimeframe(EntryTimeframe, GetPointer(g_ltf_swings), GetPointer(g_ltf_structure));
      g_intraday.AttachTimeframe(IntradayContextTimeframe1, GetPointer(g_ctx1_swings), GetPointer(g_ctx1_structure));
      g_intraday.AttachTimeframe(IntradayContextTimeframe2, GetPointer(g_ctx2_swings), GetPointer(g_ctx2_structure));
      g_intraday.AttachSR(GetPointer(g_sr_ctx1));
      g_intraday.AttachSR(GetPointer(g_sr_ctx2));
      g_intraday.AttachQM(GetPointer(g_qm_entry));
      g_intraday.AttachQM(GetPointer(g_qm_ctx1));
      g_intraday.AttachQM(GetPointer(g_qm_ctx2));
     }
   g_setups.Configure(_Symbol, GetPointer(g_log), GetPointer(g_exec),
                      RequireFreshTouchAfterArming, TouchTolerancePoints,
                      CancelOnOppositeStructure, CancelOnNewerStructure,
                      CancelIfTargetReachedBeforeEntry,
                      CancelIfInvalidationBreachedBeforeEntry,
                      MaximumArmedIntradaySetups);
   g_router.Configure(GetPointer(g_log), GetPointer(g_setups));
   g_journal.Init(_Symbol, MagicNumber, GetPointer(g_log), MaximumLogFileSize * 2);
   for(int m = 0; m < 3; ++m) g_mgr_last_event[m] = 0;

   RestoreState();
   g_panel.CreateButtons(g_autotrade_enabled);
   EventSetTimer(1);

   g_log.Info(StringFormat("%s v%s initialised. Mode=%d, entry TF=%s, bias TF=%s",
              ALCH_EA_NAME, ALCH_EA_VERSION, (int)OperatingMode,
              EnumToString(EntryTimeframe), EnumToString(BiasTimeframe)));
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();
   DrainIntradayJournal();
   PersistState();
   g_render.ClearAllOwn(KeepHistoricalObjects);
   g_journal.Shutdown();
   g_md.Shutdown();
   g_log.Shutdown();
  }

void OnTick(void)
  {
   const double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   const double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   if(bid <= 0 || ask <= 0) return;

   //--- tick-level: POI touch monitoring (Sniper) + intraday touch/invalidations
   g_fsm.OnTick(bid, ask);
   if(g_intraday.Enabled())
     {
      string touched[];
      if(g_setups.OnTick(bid, ask, touched) > 0)
         for(int t = 0; t < ArraySize(touched); ++t)
            ExecuteIntradayMarket(touched[t]);
     }

   //--- equity stop flatten (urgent)
   if(g_protection.ShouldFlatten())
     {
      g_exec.CloseAllOwn();
      if(g_intraday.Enabled())
         g_setups.CancelAllPreEntry(CANCEL_PROTECTION_LOCK);
     }

   //--- new-bar flags resolved ONCE per distinct timeframe (IsNewBar
   //    consumes the event per key, so equal TFs must share one flag)
   const bool nb_poi   = g_bars.IsNewBar(_Symbol, POITimeframe);
   const bool nb_conf  = (ConfirmationTimeframe == POITimeframe)
                         ? nb_poi : g_bars.IsNewBar(_Symbol, ConfirmationTimeframe);
   bool nb_smt = false;
   if(g_smt.Enabled())
     {
      if(SMTTimeframe == POITimeframe)               nb_smt = nb_poi;
      else if(SMTTimeframe == ConfirmationTimeframe) nb_smt = nb_conf;
      else                                           nb_smt = g_bars.IsNewBar(_Symbol, SMTTimeframe);
     }
   const bool new_entry_bar = (EntryTimeframe == POITimeframe) ? nb_poi
                              : (EntryTimeframe == ConfirmationTimeframe) ? nb_conf
                              : g_bars.IsNewBar(_Symbol, EntryTimeframe);
   //--- V2 context-TF flags (shared with already-resolved TFs: IsNewBar
   //    consumes the event per key, so equal TFs must reuse one flag)
   bool nb_ctx1 = false, nb_ctx2 = false;
   if(g_intraday.Enabled())
     {
      nb_ctx1 = (IntradayContextTimeframe1 == POITimeframe) ? nb_poi
                : (IntradayContextTimeframe1 == ConfirmationTimeframe) ? nb_conf
                : (g_smt.Enabled() && IntradayContextTimeframe1 == SMTTimeframe) ? nb_smt
                : (IntradayContextTimeframe1 == EntryTimeframe) ? new_entry_bar
                : g_bars.IsNewBar(_Symbol, IntradayContextTimeframe1);
      nb_ctx2 = (IntradayContextTimeframe2 == POITimeframe) ? nb_poi
                : (IntradayContextTimeframe2 == ConfirmationTimeframe) ? nb_conf
                : (g_smt.Enabled() && IntradayContextTimeframe2 == SMTTimeframe) ? nb_smt
                : (IntradayContextTimeframe2 == EntryTimeframe) ? new_entry_bar
                : g_bars.IsNewBar(_Symbol, IntradayContextTimeframe2);
     }

   //--- POI-timeframe bar close: HTF structure + POI creation
   if(nb_poi)
     {
      g_htf_swings.Update();
      g_htf_structure.Update();
      StructureEvent ev;
      if(g_htf_structure.LastEvent(ev))
        {
         // only rebuild the POI when no setup is beyond the POI stage
         const ENUM_SETUP_STATE st = g_fsm.State();
         if(st <= ST_WAITING_FOR_POI_TOUCH || st == ST_COOLDOWN)
           {
            if(g_poi.CreateFromStructureEvent(ev))
              {
               g_htf_structure.ConsumeEvent();
               POIZone poi;
               if(DrawPOI && g_poi.Get(poi))
                  g_render.DrawZone("POI", poi.src_candle_time, poi.high,
                                    TimeCurrent() + PeriodSeconds(POITimeframe) * 20,
                                    poi.low, poi.bullish ? clrDarkGreen : clrMaroon);
               g_log.Alert_("POI|" + (string)(long)poi.src_candle_time,
                            "New H1 POI (" + (poi.bullish ? "buy" : "sell") + ")");
              }
           }
        }
      g_poi.Update();
     }

   //--- confirmation-TF bar close: liquidity swing set
   if(nb_conf)
      g_conf_swings.Update();

   //--- SMT timeframe
   if(nb_smt)
      g_smt.Update();

   //--- V2 context timeframes: structure, S/R, QM, candidate generation
   if(g_intraday.Enabled() && (nb_ctx1 || nb_ctx2))
     {
      IntradaySetup ctx_cands[];
      if(nb_ctx1)
        {
         g_ctx1_swings.Update();
         g_ctx1_structure.Update();
         StructureEvent ev1;
         if(g_ctx1_structure.LastEvent(ev1) && ev1.confirm_time > g_mgr_last_event[1])
           {
            g_setups.OnStructureEvent(IntradayContextTimeframe1, ev1);
            g_mgr_last_event[1] = ev1.confirm_time;
           }
         g_sr_ctx1.Update();
         g_qm_ctx1.Update();
         g_intraday.CollectFromStructure(IntradayContextTimeframe1, ctx_cands);
        }
      if(nb_ctx2)
        {
         g_ctx2_swings.Update();
         g_ctx2_structure.Update();
         StructureEvent ev2;
         if(g_ctx2_structure.LastEvent(ev2) && ev2.confirm_time > g_mgr_last_event[2])
           {
            g_setups.OnStructureEvent(IntradayContextTimeframe2, ev2);
            g_mgr_last_event[2] = ev2.confirm_time;
           }
         g_sr_ctx2.Update();
         g_qm_ctx2.Update();
         g_intraday.CollectFromStructure(IntradayContextTimeframe2, ctx_cands);
        }
      g_intraday.CollectFromSR(ctx_cands);
      g_intraday.CollectFromQM(ctx_cands);
      ProcessIntradayCandidates(ctx_cands);
     }

   //--- entry-timeframe bar close: the main strategy step
   if(new_entry_bar)
     {
      g_session.Update();
      g_ltf_swings.Update();
      g_ltf_structure.Update();
      g_idm.Update();
      g_qt.Update(EntryTimeframe);
      g_trendline.Update();
      POIZone poi;
      const bool has_poi = g_poi.Get(poi) && poi.active;
      g_liquidity.Update(has_poi, has_poi ? poi.bullish : true,
                         has_poi ? poi.low : 0, has_poi ? poi.high : 0);

      //--- V2 intraday first: it only READS the entry-TF structure event;
      //    the Sniper FSM may consume it afterwards
      if(g_intraday.Enabled())
        {
         StructureEvent ltf_ev;
         if(g_ltf_structure.LastEvent(ltf_ev) && ltf_ev.confirm_time > g_mgr_last_event[0])
           {
            g_setups.OnStructureEvent(EntryTimeframe, ltf_ev);
            g_mgr_last_event[0] = ltf_ev.confirm_time;
           }
         g_qm_entry.Update();
         IntradaySetup entry_cands[];
         g_intraday.CollectFromStructure(EntryTimeframe, entry_cands);
         g_intraday.CollectFromQM(entry_cands);
         ProcessIntradayCandidates(entry_cands);
         g_setups.OnEntryBar();          // aging / expiry
         TryArmIntradaySetups();         // gates -> arm -> place pendings
         DrainIntradayJournal();
        }

      EntrySignal signal;
      if(g_fsm.OnEntryBarClosed(signal) && signal.ready)
         ExecuteSignal(signal);
     }

   //--- manage open positions (every tick; bar-gated actions inside)
   StructureEvent opp;
   const bool opp_valid = g_ltf_structure.LastEvent(opp);
   g_positions.Manage(new_entry_bar, g_session.TradingWindowOpen(),
                      opp_valid, opp_valid ? opp.bullish : false);
  }

void OnTimer(void)
  {
   RefreshPanel();
   DrainIntradayJournal();
   if(TimeCurrent() - g_last_persist >= StatePersistSeconds)
      PersistState();
  }

void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
  {
   //--- deal added: entries and exits of our positions
   if(trans.type == TRADE_TRANSACTION_DEAL_ADD)
     {
      if(!HistoryDealSelect(trans.deal)) return;
      if(HistoryDealGetInteger(trans.deal, DEAL_MAGIC) != MagicNumber) return;
      if(HistoryDealGetString(trans.deal, DEAL_SYMBOL) != _Symbol) return;
      const ENUM_DEAL_ENTRY entry = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(trans.deal, DEAL_ENTRY);
      const ulong pos_id = (ulong)HistoryDealGetInteger(trans.deal, DEAL_POSITION_ID);
      if(entry == DEAL_ENTRY_IN)
        {
         //--- V2: an intraday pending fill claims the deal by order ticket;
         //    market-on-tick fills were claimed at submission (OwnsPosition)
         const ulong deal_order = (ulong)HistoryDealGetInteger(trans.deal, DEAL_ORDER);
         const double deal_px   = HistoryDealGetDouble(trans.deal, DEAL_PRICE);
         bool intraday_claimed = false;
         if(g_intraday.Enabled())
            intraday_claimed = g_setups.NotifyOrderFilled(deal_order, pos_id, deal_px) ||
                               g_setups.OwnsPosition(pos_id);
         if(!intraday_claimed)
            g_fsm.NotifyPositionOpened(pos_id);
         g_log.Alert_("OPEN|" + (string)pos_id,
                      StringFormat("Position opened #%I64u vol=%.2f @%.5f", pos_id,
                                   HistoryDealGetDouble(trans.deal, DEAL_VOLUME), deal_px));
        }
      else if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_OUT_BY)
        {
         // fully closed? (no remaining position with this id)
         bool still_open = false;
         for(int i = PositionsTotal() - 1; i >= 0; --i)
           {
            const ulong ticket = PositionGetTicket(i);
            if(ticket == 0) continue;
            if((ulong)PositionGetInteger(POSITION_IDENTIFIER) == pos_id) { still_open = true; break; }
           }
         if(!still_open)
           {
            const double pnl = HistoryDealGetDouble(trans.deal, DEAL_PROFIT)
                             + HistoryDealGetDouble(trans.deal, DEAL_SWAP)
                             + HistoryDealGetDouble(trans.deal, DEAL_COMMISSION);
            bool intraday_closed = false;
            if(g_intraday.Enabled())
               intraday_closed = g_setups.NotifyPositionClosed(pos_id, pnl);
            if(!intraday_closed)
               g_fsm.NotifyPositionClosed();
            g_log.Alert_("CLOSE|" + (string)pos_id,
                         StringFormat("Position closed #%I64u pnl=%.2f", pos_id, pnl));
            DrainIntradayJournal();
            PersistState();
           }
        }
     }
   //--- pending order removed without fill (cancelled/expired)
   if(trans.type == TRADE_TRANSACTION_ORDER_DELETE)
     {
      if(trans.order == g_fsm.OrderTicket() && g_fsm.State() == ST_ORDER_SUBMITTED)
        {
         // if it filled, a DEAL_ADD arrives too; check order state from history
         if(HistoryOrderSelect(trans.order))
           {
            const ENUM_ORDER_STATE st = (ENUM_ORDER_STATE)HistoryOrderGetInteger(trans.order, ORDER_STATE);
            if(st == ORDER_STATE_CANCELED || st == ORDER_STATE_EXPIRED || st == ORDER_STATE_REJECTED)
               g_fsm.NotifyPendingCancelled();
           }
        }
      else if(g_intraday.Enabled())
        {
         if(HistoryOrderSelect(trans.order))
           {
            const ENUM_ORDER_STATE st = (ENUM_ORDER_STATE)HistoryOrderGetInteger(trans.order, ORDER_STATE);
            if(st == ORDER_STATE_CANCELED || st == ORDER_STATE_EXPIRED || st == ORDER_STATE_REJECTED)
               g_setups.NotifyOrderRemoved(trans.order);
           }
        }
     }
  }

void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
  {
   if(id != CHARTEVENT_OBJECT_CLICK) return;
   if(sparam == ALCH_BTN_AUTOTRADE)
     {
      g_autotrade_enabled = !g_autotrade_enabled;
      g_panel.SetAutotradeButton(g_autotrade_enabled);
      g_log.Info(g_autotrade_enabled ? "Autotrade enabled" : "Autotrade disabled");
     }
   else if(sparam == ALCH_BTN_CLOSEALL)
     {
      g_exec.CloseAllOwn();
      g_panel.ResetButtonState(sparam);
      g_log.Info("Manual: close all EA positions");
     }
   else if(sparam == ALCH_BTN_CANCELPEND)
     {
      g_exec.CancelAllOwn();
      g_panel.ResetButtonState(sparam);
      g_log.Info("Manual: cancel EA pending orders");
     }
   else if(sparam == ALCH_BTN_RESETSETUP)
     {
      g_fsm.ResetSetup("manual reset");
      g_panel.ResetButtonState(sparam);
     }
   else if(sparam == ALCH_BTN_CLEARDRAW)
     {
      g_render.ClearDrawings();
      g_panel.ResetButtonState(sparam);
     }
   else if(sparam == ALCH_BTN_EMERGENCY)
     {
      g_emergency_off = true;
      g_autotrade_enabled = false;
      g_setups.CancelAllPreEntry(CANCEL_PROTECTION_LOCK);
      g_exec.CancelAllOwn();
      g_panel.SetAutotradeButton(false);
      g_panel.ResetButtonState(sparam);
      g_log.Warn("EMERGENCY OFF: new trades disabled, pendings cancelled");
     }
  }

//============================== TESTER =============================
// Custom optimisation criterion discouraging overfitting: rewards
// expectancy-weighted profit with drawdown, trade-count, stability and
// single-trade-dominance penalties.
double OnTester(void)
  {
   const double profit   = TesterStatistics(STAT_PROFIT);
   const double pf       = TesterStatistics(STAT_PROFIT_FACTOR);
   const double dd_pct   = TesterStatistics(STAT_EQUITY_DDREL_PERCENT);
   const double trades   = TesterStatistics(STAT_TRADES);
   const double recovery = TesterStatistics(STAT_RECOVERY_FACTOR);
   const double max_win  = TesterStatistics(STAT_MAX_PROFITTRADE);
   const double consec_l = TesterStatistics(STAT_MAX_CONLOSSES);

   if(trades < 20) return 0.0;                       // too few trades: unusable
   if(dd_pct >= 30.0) return 0.0;                    // unacceptable drawdown
   if(profit <= 0.0) return 0.0;

   double score = profit * MathMin(pf, 3.0) * MathMin(recovery, 5.0);
   score *= (1.0 - dd_pct / 40.0);                   // drawdown penalty
   if(max_win > profit * 0.5) score *= 0.3;          // one trade dominates
   if(consec_l > 6) score *= 0.5;                    // fragile streaks
   score *= MathMin(1.0, trades / 100.0 + 0.5);      // reward sample size
   return score;
  }
