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
//+------------------------------------------------------------------+
#property copyright "Alchemist methodology implementation"
#property version   "1.00"
#property description "SMC/ICT-style EA from the Alchemist PDF: H1 POI, liquidity sweep, LTF shift, IDM, risk-based sizing."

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
   if(BlockWhenManualPositionExists && ForeignPositionExists())
     { g_fsm.NoteReject(REJ_MANUAL_POSITION_BLOCK, "foreign position on symbol"); return; }
   if(IsNettingAccount() && ForeignPositionExists())
     { g_fsm.NoteReject(REJ_MANUAL_POSITION_BLOCK, "netting account: cannot share symbol"); return; }
   const int own_sym = g_positions.OwnPositionCount();
   if(!AllowMultiplePositions && own_sym >= 1)
     { g_fsm.NoteReject(REJ_POSITION_ALREADY_EXISTS, "EA position already open"); return; }
   if(own_sym >= MaximumPositionsPerSymbol)
     { g_fsm.NoteReject(REJ_POSITION_ALREADY_EXISTS, "per-symbol position limit"); return; }
   if(OwnPositionsOverall() >= MaximumPositionsOverall)
     { g_fsm.NoteReject(REJ_POSITION_ALREADY_EXISTS, "overall position limit"); return; }

   //--- risk sizing
   const double entry_ref = (signal.entry_price > 0 ? signal.entry_price
                             : (signal.bullish ? SymbolInfoDouble(_Symbol, SYMBOL_ASK)
                                               : SymbolInfoDouble(_Symbol, SYMBOL_BID)));
   double volume = 0, expected_loss = 0, risk_money = 0;
   code = g_risk.CalculateVolume(signal.bullish, entry_ref, signal.sl,
                                 volume, expected_loss, risk_money);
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

//============================== PERSISTENCE ========================
void PersistState(void)
  {
   g_fsm.SaveTo(g_store);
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
  }

//============================== PANEL ==============================
void RefreshPanel(void)
  {
   if(!ShowPanel) return;
   string rows[];
   ArrayResize(rows, 24);
   int i = 0;
   string mode_names[4];
   mode_names[0] = "AUTOTRADE"; mode_names[1] = "SIGNAL_ONLY";
   mode_names[2] = "DRY_RUN";   mode_names[3] = "VISUAL";
   rows[i++] = StringFormat("%s v%s  [%s]%s", ALCH_EA_NAME, ALCH_EA_VERSION,
                            mode_names[(int)OperatingMode],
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
   IDMLevel idm;
   rows[i++] = (UseIDMConfirmation && g_idm.Get(g_fsm.IsBullish(), idm))
               ? StringFormat("IDM: %.5f %s", idm.price, idm.cleared ? "CLEARED" : "pending")
               : "IDM: " + (UseIDMConfirmation ? "-" : "disabled");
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
   rows[i++] = "Last reject: " + RejectCodeToString(g_fsm.LastReject()) +
               (g_fsm.LastRejectDetail() != "" ? " - " + g_fsm.LastRejectDetail() : "");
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
   g_render.Configure(_Symbol, DrawPOI || DrawStructure || DrawLiquidity || DrawEntrySLTP,
                      MaximumHistoricalObjects, KeepHistoricalObjects);
   g_panel.Configure(ShowPanel);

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
   PersistState();
   g_render.ClearAllOwn(KeepHistoricalObjects);
   g_md.Shutdown();
   g_log.Shutdown();
  }

void OnTick(void)
  {
   const double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   const double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   if(bid <= 0 || ask <= 0) return;

   //--- tick-level: POI touch monitoring only
   g_fsm.OnTick(bid, ask);

   //--- equity stop flatten (urgent)
   if(g_protection.ShouldFlatten())
      g_exec.CloseAllOwn();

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
         g_fsm.NotifyPositionOpened(pos_id);
         g_log.Alert_("OPEN|" + (string)pos_id,
                      StringFormat("Position opened #%I64u vol=%.2f @%.5f", pos_id,
                                   HistoryDealGetDouble(trans.deal, DEAL_VOLUME),
                                   HistoryDealGetDouble(trans.deal, DEAL_PRICE)));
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
            const double pnl = HistoryDealGetDouble(trans.deal, DEAL_PROFIT);
            g_fsm.NotifyPositionClosed();
            g_log.Alert_("CLOSE|" + (string)pos_id,
                         StringFormat("Position closed #%I64u pnl=%.2f", pos_id, pnl));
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
