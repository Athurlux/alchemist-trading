//+------------------------------------------------------------------+
//| AlchemistTypes.mqh                                               |
//| Shared enums, structs and helpers for AlchemistEA.               |
//| Strategy source: "Alchemist Concepts in Forex Trading" (PDF).    |
//+------------------------------------------------------------------+
#ifndef ALCHEMIST_TYPES_MQH
#define ALCHEMIST_TYPES_MQH

#define ALCH_EA_NAME    "AlchemistEA"
#define ALCH_EA_VERSION "2.0.0"
#define ALCH_OBJ_PREFIX "ALCH_"
#define ALCH_STATE_SCHEMA_VERSION 2

//--- Operating modes -----------------------------------------------
enum ENUM_OPERATING_MODE
  {
   MODE_AUTOTRADE       = 0, // Autotrade
   MODE_SIGNAL_ONLY     = 1, // Signal only (alerts, no orders)
   MODE_DRY_RUN         = 2, // Dry run (full validation, log request, no send)
   MODE_VISUAL_ANALYSIS = 3  // Visual analysis (draw only, no signals)
  };

//--- Setup state machine -------------------------------------------
enum ENUM_SETUP_STATE
  {
   ST_IDLE = 0,
   ST_HTF_BIAS_ESTABLISHED,
   ST_HTF_POI_IDENTIFIED,
   ST_WAITING_FOR_POI_TOUCH,
   ST_POI_ACTIVE,
   ST_LIQUIDITY_SWEPT,
   ST_LTF_STRUCTURE_SHIFT_CONFIRMED,
   ST_IDM_CONFIRMED,
   ST_WAITING_FOR_ENTRY_RETRACE,
   ST_ENTRY_READY,
   ST_ORDER_SUBMITTED,
   ST_POSITION_OPEN,
   ST_POSITION_MANAGEMENT,
   ST_SETUP_COMPLETED,
   ST_SETUP_INVALIDATED,
   ST_COOLDOWN
  };

//--- Bias ----------------------------------------------------------
enum ENUM_HTF_BIAS
  {
   BIAS_NEUTRAL = 0,
   BIAS_BULLISH,
   BIAS_BEARISH,
   BIAS_TRANSITIONAL
  };

//--- Structure -----------------------------------------------------
enum ENUM_STRUCTURE_BREAK_MODE
  {
   BREAK_CLOSE_ONLY = 0,    // Close beyond level required (default)
   BREAK_WICK_AND_CLOSE     // Wick AND close beyond level required (stricter)
  };

//--- POI -----------------------------------------------------------
enum ENUM_POI_MODE
  {
   POI_LAST_OPPOSING_CANDLE = 0,
   POI_ENGULFING_ORDER_BLOCK,
   POI_OCL,
   POI_RBS_SBR,
   POI_MANUAL_CHART_OBJECT
  };

enum ENUM_POI_ZONE_MODE
  {
   ZONE_FULL_CANDLE = 0,
   ZONE_BODY_ONLY,
   ZONE_OPEN_TO_EXTREME,     // bullish: [low..open], bearish: [open..high]
   ZONE_OPEN_CLOSE_LEVEL,    // OCL band around displacement-candle open
   ZONE_CUSTOM_PERCENTAGE    // proximal X% of the source candle range
  };

//--- Entry zone ----------------------------------------------------
enum ENUM_ENTRY_ZONE_MODE
  {
   EZ_OCL = 0,
   EZ_RBS_SBR,
   EZ_ENGULFING_OB,
   EZ_BEST_CONFLUENCE        // Engulfing OB -> OCL -> RBS/SBR priority
  };

enum ENUM_ENGULFING_MODE
  {
   ENGULF_BODY = 0,
   ENGULF_FULL_RANGE
  };

//--- Entry methods -------------------------------------------------
enum ENUM_ENTRY_METHOD
  {
   ENTRY_MARKET_AFTER_CONFIRMATION = 0,
   ENTRY_LIMIT_AT_ZONE_PROXIMAL,
   ENTRY_LIMIT_AT_ZONE_MIDPOINT,
   ENTRY_LIMIT_AT_ZONE_DISTAL,
   ENTRY_LIMIT_AT_CUSTOM_PERCENTAGE
  };

//--- Stops / targets ----------------------------------------------
enum ENUM_SL_MODE
  {
   SL_BEYOND_SWEEP_EXTREME = 0,
   SL_BEYOND_POI,
   SL_BEYOND_ORDER_BLOCK,
   SL_BEYOND_STRUCTURE_SWING,
   SL_ATR,
   SL_MAX_OF_PROTECTIVE_LEVELS  // widest of sweep-extreme / zone / POI (default)
  };

enum ENUM_TP_MODE
  {
   TP_FIXED_RR = 0,
   TP_EXTERNAL_LIQUIDITY,
   TP_PREVIOUS_HIGH_LOW,
   TP_POI_TO_POI,
   TP_PARTIAL_AND_RUNNER,
   TP_STRUCTURE_TRAIL
  };

//--- Risk ----------------------------------------------------------
enum ENUM_RISK_MODE
  {
   RISK_PERCENT_EQUITY = 0,
   RISK_PERCENT_BALANCE,
   RISK_FIXED_MONEY,
   RISK_FIXED_LOT
  };

//--- Trailing ------------------------------------------------------
enum ENUM_TRAILING_MODE
  {
   TRAIL_NONE = 0,
   TRAIL_ATR,
   TRAIL_STRUCTURE
  };

//--- Sessions / time -----------------------------------------------
enum ENUM_SESSION_CLOCK
  {
   CLOCK_SERVER_TIME = 0,
   CLOCK_UTC,
   CLOCK_CUSTOM_OFFSET,
   CLOCK_NEW_YORK_TIME
  };

//--- Quarterly Theory ---------------------------------------------
enum ENUM_QT_MODE
  {
   QT_DAILY = 0,          // 24h cycle from anchor, 4 x 6h quarters
   QT_SESSION,            // 6h session cycle from anchor, 4 x 90m quarters
   QT_NINETY_MINUTE,      // rolling 90m cycle from anchor, 4 x 22.5m
   QT_CUSTOM_DURATION     // QTCycleDurationMinutes split into 4
  };

//--- SMT -----------------------------------------------------------
enum ENUM_SMT_RELATION
  {
   SMT_POSITIVE = 0,      // correlated (EURUSD/GBPUSD, XAUUSD/XAGUSD)
   SMT_INVERSE            // inversely correlated
  };

//--- IDM detection -------------------------------------------------
enum ENUM_IDM_MODE
  {
   IDM_LAST_MINOR_PULLBACK = 0  // most recent internal pullback pivot (default)
  };

enum ENUM_IDM_BREAK_MODE
  {
   IDM_BREAK_WICK = 0,    // a wick through the IDM level clears it (default)
   IDM_BREAK_CLOSE        // a closed candle beyond the level is required
  };

//--- V2: setup families --------------------------------------------
enum ENUM_SETUP_FAMILY
  {
   SETUP_NONE = 0,
   SETUP_SNIPER,             // the full v1 H1 POI -> sweep -> shift -> IDM sequence
   SETUP_RBS_CONTINUATION,   // broken resistance retested as support (buy)
   SETUP_SBR_CONTINUATION,   // broken support retested as resistance (sell)
   SETUP_OCL_RETEST,         // return to the displacement-candle open level
   SETUP_EOB_REACTION,       // fresh engulfing-order-block retest
   SETUP_SWEEP_REVERSAL,     // liquidity sweep -> reclaim -> reversal shift
   SETUP_SR_SUPPORT,         // deterministic intraday support reaction (buy)
   SETUP_SR_RESISTANCE,      // deterministic intraday resistance reaction (sell)
   SETUP_QM_BUY,             // Quasimodo return (bullish) [SUPPLEMENTARY V2 RULE]
   SETUP_QM_SELL             // Quasimodo return (bearish) [SUPPLEMENTARY V2 RULE]
  };

//--- V2: HTF context classification (context, not a kill switch) ----
enum ENUM_SETUP_CONTEXT
  {
   CONTEXT_HTF_ALIGNED = 0,
   CONTEXT_COUNTERTREND,
   CONTEXT_HTF_NEUTRAL
  };

//--- V2: intraday setup lifecycle -----------------------------------
enum ENUM_INTRADAY_SETUP_STATE
  {
   INTRADAY_NONE = 0,
   INTRADAY_DETECTED,
   INTRADAY_VALIDATED,       // family-mandatory rules passed, not yet armed
   INTRADAY_ARMED,           // entry/SL/TP fixed, touch monitor live
   INTRADAY_ORDER_SUBMITTED, // pending limit resting at broker
   INTRADAY_POSITION_OPEN,
   INTRADAY_COMPLETED,
   INTRADAY_CANCELLED,
   INTRADAY_EXPIRED,
   INTRADAY_SUPERSEDED
  };

//--- V2: touch-entry -------------------------------------------------
enum ENUM_TOUCH_ENTRY_MODE
  {
   TOUCH_PENDING_LIMIT = 0,  // resting Buy/Sell Limit at the armed entry
   TOUCH_MARKET_ON_TICK      // market order on the first tick that touches
  };

enum ENUM_INTRADAY_ENTRY_PLACEMENT
  {
   PLACE_ZONE_PROXIMAL = 0,
   PLACE_ZONE_MIDPOINT,
   PLACE_ZONE_DISTAL,
   PLACE_ZONE_CUSTOM_PERCENT
  };

//--- V2: intraday targets --------------------------------------------
enum ENUM_INTRADAY_TP_MODE
  {
   INTRADAY_TP_FIXED_RR = 0,
   INTRADAY_TP_NEAREST_STRUCTURE,
   INTRADAY_TP_NEAREST_LIQUIDITY,
   INTRADAY_TP_FIXED_POINTS,
   INTRADAY_TP_HYBRID        // structure/liquidity when RR acceptable, else fixed RR
  };

//--- V2: cancellation reasons (a cancellation is not a "bad trade") --
enum ENUM_CANCEL_REASON
  {
   CANCEL_NONE = 0,
   CANCEL_OPPOSITE_STRUCTURE,
   CANCEL_SUPERSEDED,
   CANCEL_TARGET_REACHED_BEFORE_ENTRY,
   CANCEL_INVALIDATION_BREACHED_BEFORE_ENTRY,
   CANCEL_ZONE_EXPIRED,
   CANCEL_ZONE_CONSUMED,
   CANCEL_ENTRY_ALREADY_CONSUMED,
   CANCEL_SESSION,
   CANCEL_PROTECTION_LOCK,
   CANCEL_MANUAL,
   CANCEL_RISK_REJECTED,
   CANCEL_BROKER_REJECTED,
   CANCEL_CONFLICT,
   CANCEL_PENDING_EXPIRED,
   CANCEL_STALE_RESTART
  };

//--- Log levels ----------------------------------------------------
enum ENUM_LOG_LEVEL
  {
   LOG_ERROR = 0,
   LOG_WARNING,
   LOG_INFO,
   LOG_DEBUG,
   LOG_TRACE
  };

//--- Rejection codes ----------------------------------------------
enum ENUM_REJECT_CODE
  {
   REJ_NONE = 0,
   REJ_NO_HTF_BIAS,
   REJ_NO_VALID_POI,
   REJ_POI_EXPIRED,
   REJ_POI_INVALIDATED,
   REJ_NO_LIQUIDITY_SWEEP,
   REJ_NO_STRUCTURE_SHIFT,
   REJ_IDM_NOT_CONFIRMED,
   REJ_ENTRY_ZONE_NOT_REACHED,
   REJ_SESSION_BLOCKED,
   REJ_QT_BLOCKED,
   REJ_SMT_NOT_CONFIRMED,
   REJ_TRENDLINE_NOT_CONFIRMED,
   REJ_SPREAD_TOO_HIGH,
   REJ_STOP_TOO_CLOSE,
   REJ_STOP_TOO_WIDE,
   REJ_RR_TOO_LOW,
   REJ_RISK_TOO_HIGH,
   REJ_VOLUME_BELOW_MINIMUM,
   REJ_MINIMUM_LOT_EXCEEDS_RISK,
   REJ_INSUFFICIENT_MARGIN,
   REJ_DAILY_LIMIT_REACHED,
   REJ_WEEKLY_LIMIT_REACHED,
   REJ_SESSION_TRADE_LIMIT,
   REJ_CONSECUTIVE_LOSS_LIMIT,
   REJ_EQUITY_PROTECTION,
   REJ_OPEN_RISK_LIMIT,
   REJ_DUPLICATE_SETUP,
   REJ_POSITION_ALREADY_EXISTS,
   REJ_MANUAL_POSITION_BLOCK,
   REJ_TRADING_DISABLED,
   REJ_MARKET_CLOSED,
   REJ_MARGIN_CALC_FAILED,
   REJ_BROKER_REJECTED,
   REJ_SETUP_EXPIRED,
   REJ_COOLDOWN,
   //--- V2 additions (appended: persisted integer values stay stable)
   REJ_INTRADAY_SETUP_INVALID,
   REJ_ENTRY_ALREADY_CONSUMED,
   REJ_SETUP_SUPERSEDED,
   REJ_OPPOSITE_STRUCTURE_INVALIDATION,
   REJ_TARGET_REACHED_BEFORE_ENTRY,
   REJ_INVALIDATION_BREACHED_BEFORE_ENTRY,
   REJ_ZONE_CONSUMED,
   REJ_QUALITY_GATE,
   REJ_TOUCH_PRICE_INVALID,
   REJ_CONFLICTING_SETUP,
   REJ_CONTEXT_NOT_ALLOWED
  };

//--- Core strategy structures --------------------------------------
struct SwingPoint
  {
   bool              is_high;
   double            price;
   datetime          time;          // open time of the pivot bar
   datetime          confirm_time;  // when the pivot became known (right bars closed)
   ENUM_TIMEFRAMES   tf;
   bool              internal;      // failed external min-distance filter
   bool              swept;         // wick through, no confirmed close beyond
   datetime          swept_time;
   bool              broken;        // confirmed close beyond
   datetime          broken_time;
  };

struct StructureEvent
  {
   bool              valid;
   bool              bullish;
   bool              is_choch;         // false => BOS
   double            broken_level;
   datetime          break_time;       // open time of the breaking candle
   datetime          confirm_time;     // when the closed candle confirmed it
   double            break_close;
   double            displacement_body;// |close-open| of breaking candle
  };

struct POIZone
  {
   bool              active;
   bool              bullish;          // bullish POI = demand (buy zone)
   double            high;
   double            low;
   datetime          created;
   datetime          src_candle_time;
   datetime          first_touch;
   int               mitigations;
   datetime          expiry;           // 0 = no expiry
   double            invalidation_price;
   bool              touched;
   bool              invalidated;
   string            source;           // "OB", "OCL", "RBS", "SBR", "MANUAL"
  };

struct SweepEvent
  {
   bool              valid;
   bool              bullish;          // bullish = sell-side liquidity taken (buy context)
   double            level;            // the liquidity level that was swept
   double            extreme;          // sweep wick extreme
   datetime          time;             // open time of sweep bar
   datetime          confirm_time;     // when reclaim/close confirmed the sweep
   string            source;           // "SWING", "EQL", "ASIA", "PDH", ...
  };

struct IDMLevel
  {
   bool              valid;
   bool              bullish;          // bullish context: IDM is a pullback low
   double            price;
   datetime          time;
   bool              cleared;
   datetime          clear_time;
   bool              invalidated;
  };

struct EntryZone
  {
   bool              valid;
   double            high;
   double            low;
   datetime          created;
   datetime          expiry;
   string            kind;             // "EOB", "OCL", "RBS", "SBR"
  };

//--- The ONE normalized execution contract. Every setup family ------
//--- (Sniper and all intraday families) produces this struct and ----
//--- feeds the same protected execution path. -----------------------
struct EntrySignal
  {
   bool              ready;
   ENUM_SETUP_FAMILY family;
   ENUM_SETUP_CONTEXT context;
   bool              bullish;
   ENUM_TIMEFRAMES   source_timeframe;   // TF whose structure created the setup
   ENUM_TIMEFRAMES   entry_timeframe;
   double            entry_price;        // 0 for market
   double            sl;
   double            tp;
   double            planned_rr;
   double            zone_high;
   double            zone_low;
   double            sweep_extreme;      // 0 when no sweep involved
   string            zone_type;          // "EOB", "OCL", "RBS", "SBR", "SR", "QM"
   string            setup_id;
   datetime          structure_time;     // generation id: source event confirm time
   ENUM_ENTRY_METHOD method;
   double            quality_percent;
   string            quality_grade;
   bool              htf_aligned;
   bool              liquidity_sweep_present;
   bool              idm_confirmed;
   bool              displacement_confirmed;
   bool              smt_confirmed;
   bool              qt_confirmed;
   datetime          created_time;
   datetime          armed_time;
   datetime          expiry_time;
   double            invalidation_price;
   string            rationale;

   void              Init(void)
     {
      ready = false;
      family = SETUP_NONE;
      context = CONTEXT_HTF_NEUTRAL;
      bullish = true;
      source_timeframe = PERIOD_CURRENT;
      entry_timeframe = PERIOD_CURRENT;
      entry_price = 0; sl = 0; tp = 0; planned_rr = 0;
      zone_high = 0; zone_low = 0; sweep_extreme = 0;
      zone_type = ""; setup_id = "";
      structure_time = 0;
      method = ENTRY_MARKET_AFTER_CONFIRMATION;
      quality_percent = 0; quality_grade = "";
      htf_aligned = false; liquidity_sweep_present = false;
      idm_confirmed = false; displacement_confirmed = false;
      smt_confirmed = false; qt_confirmed = false;
      created_time = 0; armed_time = 0; expiry_time = 0;
      invalidation_price = 0;
      rationale = "";
     }
  };

//--- V2: one live intraday setup candidate / armed setup -------------
struct IntradaySetup
  {
   string            id;                 // deterministic, unique per structure event
   ENUM_SETUP_FAMILY family;
   ENUM_SETUP_CONTEXT context;
   ENUM_INTRADAY_SETUP_STATE state;
   bool              bullish;
   ENUM_TIMEFRAMES   source_tf;
   ENUM_TIMEFRAMES   entry_tf;
   datetime          structure_time;     // source event confirm time = generation id
   double            zone_high;
   double            zone_low;
   string            zone_type;
   double            entry_price;
   double            sl;
   double            tp;
   double            planned_rr;
   double            invalidation_price; // structural pre-entry invalidation level
   double            sweep_extreme;      // sweep-reversal only, else 0
   datetime          created_time;
   datetime          armed_time;
   datetime          expiry_time;
   ENUM_TOUCH_ENTRY_MODE touch_mode;
   ulong             pending_ticket;     // broker pending order (0 = none)
   ulong             position_id;        // after fill
   ENUM_CANCEL_REASON cancel_reason;
   double            quality_percent;
   string            quality_grade;
   bool              sweep_present;
   bool              idm_confirmed;
   bool              displacement_confirmed;
   bool              smt_confirmed;
   bool              qt_confirmed;
   double            risk_money;
   double            volume;
   double            fill_price;         // actual open price after fill
   double            mfe_price;          // max favourable excursion (price dist)
   double            mae_price;          // max adverse excursion (price dist)
   double            result_money;       // realised PnL after close
   string            rationale;

   void              Reset(void)
     {
      id = "";
      family = SETUP_NONE;
      context = CONTEXT_HTF_NEUTRAL;
      state = INTRADAY_NONE;
      bullish = true;
      source_tf = PERIOD_CURRENT;
      entry_tf = PERIOD_CURRENT;
      structure_time = 0;
      zone_high = 0; zone_low = 0; zone_type = "";
      entry_price = 0; sl = 0; tp = 0; planned_rr = 0;
      invalidation_price = 0; sweep_extreme = 0;
      created_time = 0; armed_time = 0; expiry_time = 0;
      touch_mode = TOUCH_PENDING_LIMIT;
      pending_ticket = 0; position_id = 0;
      cancel_reason = CANCEL_NONE;
      quality_percent = 0; quality_grade = "";
      sweep_present = false; idm_confirmed = false;
      displacement_confirmed = false; smt_confirmed = false; qt_confirmed = false;
      risk_money = 0; volume = 0;
      fill_price = 0; mfe_price = 0; mae_price = 0; result_money = 0;
      rationale = "";
     }
  };

//--- Helpers -------------------------------------------------------
string SetupStateToString(const ENUM_SETUP_STATE s)
  {
   switch(s)
     {
      case ST_IDLE:                          return "IDLE";
      case ST_HTF_BIAS_ESTABLISHED:          return "HTF_BIAS_ESTABLISHED";
      case ST_HTF_POI_IDENTIFIED:            return "HTF_POI_IDENTIFIED";
      case ST_WAITING_FOR_POI_TOUCH:         return "WAITING_FOR_POI_TOUCH";
      case ST_POI_ACTIVE:                    return "POI_ACTIVE";
      case ST_LIQUIDITY_SWEPT:               return "LIQUIDITY_SWEPT";
      case ST_LTF_STRUCTURE_SHIFT_CONFIRMED: return "LTF_STRUCTURE_SHIFT_CONFIRMED";
      case ST_IDM_CONFIRMED:                 return "IDM_CONFIRMED";
      case ST_WAITING_FOR_ENTRY_RETRACE:     return "WAITING_FOR_ENTRY_RETRACE";
      case ST_ENTRY_READY:                   return "ENTRY_READY";
      case ST_ORDER_SUBMITTED:               return "ORDER_SUBMITTED";
      case ST_POSITION_OPEN:                 return "POSITION_OPEN";
      case ST_POSITION_MANAGEMENT:           return "POSITION_MANAGEMENT";
      case ST_SETUP_COMPLETED:               return "SETUP_COMPLETED";
      case ST_SETUP_INVALIDATED:             return "SETUP_INVALIDATED";
      case ST_COOLDOWN:                      return "COOLDOWN";
     }
   return "UNKNOWN";
  }

string BiasToString(const ENUM_HTF_BIAS b)
  {
   switch(b)
     {
      case BIAS_BULLISH:      return "BULLISH";
      case BIAS_BEARISH:      return "BEARISH";
      case BIAS_TRANSITIONAL: return "TRANSITIONAL";
      default:                return "NEUTRAL";
     }
  }

string RejectCodeToString(const ENUM_REJECT_CODE c)
  {
   switch(c)
     {
      case REJ_NONE:                     return "NONE";
      case REJ_NO_HTF_BIAS:              return "NO_HTF_BIAS";
      case REJ_NO_VALID_POI:             return "NO_VALID_POI";
      case REJ_POI_EXPIRED:              return "POI_EXPIRED";
      case REJ_POI_INVALIDATED:          return "POI_INVALIDATED";
      case REJ_NO_LIQUIDITY_SWEEP:       return "NO_LIQUIDITY_SWEEP";
      case REJ_NO_STRUCTURE_SHIFT:       return "NO_STRUCTURE_SHIFT";
      case REJ_IDM_NOT_CONFIRMED:        return "IDM_NOT_CONFIRMED";
      case REJ_ENTRY_ZONE_NOT_REACHED:   return "ENTRY_ZONE_NOT_REACHED";
      case REJ_SESSION_BLOCKED:          return "SESSION_BLOCKED";
      case REJ_QT_BLOCKED:               return "QT_BLOCKED";
      case REJ_SMT_NOT_CONFIRMED:        return "SMT_NOT_CONFIRMED";
      case REJ_TRENDLINE_NOT_CONFIRMED:  return "TRENDLINE_NOT_CONFIRMED";
      case REJ_SPREAD_TOO_HIGH:          return "SPREAD_TOO_HIGH";
      case REJ_STOP_TOO_CLOSE:           return "STOP_TOO_CLOSE";
      case REJ_STOP_TOO_WIDE:            return "STOP_TOO_WIDE";
      case REJ_RR_TOO_LOW:               return "RR_TOO_LOW";
      case REJ_RISK_TOO_HIGH:            return "RISK_TOO_HIGH";
      case REJ_VOLUME_BELOW_MINIMUM:     return "VOLUME_BELOW_MINIMUM";
      case REJ_MINIMUM_LOT_EXCEEDS_RISK: return "MINIMUM_LOT_EXCEEDS_RISK";
      case REJ_INSUFFICIENT_MARGIN:      return "INSUFFICIENT_MARGIN";
      case REJ_DAILY_LIMIT_REACHED:      return "DAILY_LIMIT_REACHED";
      case REJ_WEEKLY_LIMIT_REACHED:     return "WEEKLY_LIMIT_REACHED";
      case REJ_SESSION_TRADE_LIMIT:      return "SESSION_TRADE_LIMIT";
      case REJ_CONSECUTIVE_LOSS_LIMIT:   return "CONSECUTIVE_LOSS_LIMIT";
      case REJ_EQUITY_PROTECTION:        return "EQUITY_PROTECTION";
      case REJ_OPEN_RISK_LIMIT:          return "OPEN_RISK_LIMIT";
      case REJ_DUPLICATE_SETUP:          return "DUPLICATE_SETUP";
      case REJ_POSITION_ALREADY_EXISTS:  return "POSITION_ALREADY_EXISTS";
      case REJ_MANUAL_POSITION_BLOCK:    return "MANUAL_POSITION_BLOCK";
      case REJ_TRADING_DISABLED:         return "TRADING_DISABLED";
      case REJ_MARKET_CLOSED:            return "MARKET_CLOSED";
      case REJ_MARGIN_CALC_FAILED:       return "MARGIN_CALC_FAILED";
      case REJ_BROKER_REJECTED:          return "BROKER_REJECTED";
      case REJ_SETUP_EXPIRED:            return "SETUP_EXPIRED";
      case REJ_COOLDOWN:                 return "COOLDOWN";
      case REJ_INTRADAY_SETUP_INVALID:   return "INTRADAY_SETUP_INVALID";
      case REJ_ENTRY_ALREADY_CONSUMED:   return "ENTRY_ALREADY_CONSUMED";
      case REJ_SETUP_SUPERSEDED:         return "SETUP_SUPERSEDED";
      case REJ_OPPOSITE_STRUCTURE_INVALIDATION: return "OPPOSITE_STRUCTURE_INVALIDATION";
      case REJ_TARGET_REACHED_BEFORE_ENTRY:     return "TARGET_REACHED_BEFORE_ENTRY";
      case REJ_INVALIDATION_BREACHED_BEFORE_ENTRY: return "INVALIDATION_BREACHED_BEFORE_ENTRY";
      case REJ_ZONE_CONSUMED:            return "ZONE_CONSUMED";
      case REJ_QUALITY_GATE:             return "QUALITY_GATE";
      case REJ_TOUCH_PRICE_INVALID:      return "TOUCH_PRICE_INVALID";
      case REJ_CONFLICTING_SETUP:        return "CONFLICTING_SETUP";
      case REJ_CONTEXT_NOT_ALLOWED:      return "CONTEXT_NOT_ALLOWED";
     }
   return "UNKNOWN";
  }

//--- V2 helpers -----------------------------------------------------
string SetupFamilyToString(const ENUM_SETUP_FAMILY f)
  {
   switch(f)
     {
      case SETUP_SNIPER:            return "SNIPER";
      case SETUP_RBS_CONTINUATION:  return "RBS";
      case SETUP_SBR_CONTINUATION:  return "SBR";
      case SETUP_OCL_RETEST:        return "OCL";
      case SETUP_EOB_REACTION:      return "EOB";
      case SETUP_SWEEP_REVERSAL:    return "SWEEP_REV";
      case SETUP_SR_SUPPORT:        return "SR_SUP";
      case SETUP_SR_RESISTANCE:     return "SR_RES";
      case SETUP_QM_BUY:            return "QM_BUY";
      case SETUP_QM_SELL:           return "QM_SELL";
      default:                      return "NONE";
     }
  }

string SetupContextToString(const ENUM_SETUP_CONTEXT c)
  {
   switch(c)
     {
      case CONTEXT_HTF_ALIGNED: return "HTF_ALIGNED";
      case CONTEXT_COUNTERTREND:return "COUNTERTREND";
      default:                  return "HTF_NEUTRAL";
     }
  }

string IntradayStateToString(const ENUM_INTRADAY_SETUP_STATE s)
  {
   switch(s)
     {
      case INTRADAY_DETECTED:        return "DETECTED";
      case INTRADAY_VALIDATED:       return "VALIDATED";
      case INTRADAY_ARMED:           return "ARMED";
      case INTRADAY_ORDER_SUBMITTED: return "ORDER_SUBMITTED";
      case INTRADAY_POSITION_OPEN:   return "POSITION_OPEN";
      case INTRADAY_COMPLETED:       return "COMPLETED";
      case INTRADAY_CANCELLED:       return "CANCELLED";
      case INTRADAY_EXPIRED:         return "EXPIRED";
      case INTRADAY_SUPERSEDED:      return "SUPERSEDED";
      default:                       return "NONE";
     }
  }

string CancelReasonToString(const ENUM_CANCEL_REASON r)
  {
   switch(r)
     {
      case CANCEL_OPPOSITE_STRUCTURE:  return "OPPOSITE_STRUCTURE_INVALIDATION";
      case CANCEL_SUPERSEDED:          return "SUPERSEDED_BY_NEW_STRUCTURE";
      case CANCEL_TARGET_REACHED_BEFORE_ENTRY: return "TARGET_REACHED_BEFORE_ENTRY";
      case CANCEL_INVALIDATION_BREACHED_BEFORE_ENTRY: return "INVALIDATION_BREACHED_BEFORE_ENTRY";
      case CANCEL_ZONE_EXPIRED:        return "ZONE_EXPIRED";
      case CANCEL_ZONE_CONSUMED:       return "ZONE_CONSUMED";
      case CANCEL_ENTRY_ALREADY_CONSUMED: return "ENTRY_ALREADY_CONSUMED";
      case CANCEL_SESSION:             return "SESSION_INVALIDATION";
      case CANCEL_PROTECTION_LOCK:     return "ACCOUNT_PROTECTION_LOCK";
      case CANCEL_MANUAL:              return "MANUAL";
      case CANCEL_RISK_REJECTED:       return "RISK_REJECTED";
      case CANCEL_BROKER_REJECTED:     return "BROKER_REJECTED";
      case CANCEL_CONFLICT:            return "CONFLICTING_SETUP";
      case CANCEL_PENDING_EXPIRED:     return "PENDING_EXPIRED";
      case CANCEL_STALE_RESTART:       return "STALE_AFTER_RESTART";
      default:                         return "NONE";
     }
  }

// Compact timeframe tag for setup IDs / logs.
string TimeframeTag(const ENUM_TIMEFRAMES tf)
  {
   switch(tf)
     {
      case PERIOD_M1:  return "M1";
      case PERIOD_M3:  return "M3";
      case PERIOD_M5:  return "M5";
      case PERIOD_M15: return "M15";
      case PERIOD_M30: return "M30";
      case PERIOD_H1:  return "H1";
      case PERIOD_H4:  return "H4";
      case PERIOD_D1:  return "D1";
      default:         return EnumToString(tf);
     }
  }

// Deterministic setup id: family + TF + direction + structure generation.
string BuildIntradaySetupId(const ENUM_SETUP_FAMILY family, const ENUM_TIMEFRAMES source_tf,
                            const bool bullish, const datetime structure_time)
  {
   return StringFormat("%s-%s-%s-%I64d", SetupFamilyToString(family),
                       TimeframeTag(source_tf), bullish ? "B" : "S",
                       (long)structure_time);
  }

// Terminal lifecycle states may never return to ARMED (no resurrection).
bool IntradayStateIsTerminal(const ENUM_INTRADAY_SETUP_STATE s)
  {
   return (s == INTRADAY_COMPLETED || s == INTRADAY_CANCELLED ||
           s == INTRADAY_EXPIRED   || s == INTRADAY_SUPERSEDED);
  }

//--- Price normalisation honouring tick size (not only digits) -----
double AlchNormalizePrice(const string symbol, const double price)
  {
   const double tick = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_SIZE);
   const int    dig  = (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS);
   if(tick <= 0.0)
      return NormalizeDouble(price, dig);
   return NormalizeDouble(MathRound(price / tick) * tick, dig);
  }

//--- Volume normalisation: pure, testable, always rounds DOWN ------
double AlchNormalizeVolumeDownEx(const double vol, const double vmin,
                                 const double vmax, const double step)
  {
   if(vol <= 0.0) return 0.0;
   double st = (step > 0.0 ? step : (vmin > 0.0 ? vmin : 0.01));
   double v  = MathFloor((vol + 1e-12) / st) * st;
   if(vmax > 0.0) v = MathMin(v, vmax);
   if(vmin > 0.0 && v < vmin - 1e-12) return 0.0;
   return NormalizeDouble(v, 8);
  }

double AlchNormalizeVolumeDown(const string symbol, const double vol)
  {
   const double vmin = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MIN);
   const double vmax = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MAX);
   const double step = SymbolInfoDouble(symbol, SYMBOL_VOLUME_STEP);
   return AlchNormalizeVolumeDownEx(vol, vmin, vmax, step);
  }

#endif // ALCHEMIST_TYPES_MQH
