//+------------------------------------------------------------------+
//| AlchemistTypes.mqh                                               |
//| Shared enums, structs and helpers for AlchemistEA.               |
//| Strategy source: "Alchemist Concepts in Forex Trading" (PDF).    |
//+------------------------------------------------------------------+
#ifndef ALCHEMIST_TYPES_MQH
#define ALCHEMIST_TYPES_MQH

#define ALCH_EA_NAME    "AlchemistEA"
#define ALCH_EA_VERSION "1.0.0"
#define ALCH_OBJ_PREFIX "ALCH_"
#define ALCH_STATE_SCHEMA_VERSION 1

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
   REJ_COOLDOWN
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

struct EntrySignal
  {
   bool              ready;
   bool              bullish;
   double            entry_price;      // 0 for market
   double            sl;
   double            tp;
   double            zone_high;
   double            zone_low;
   double            sweep_extreme;
   string            setup_id;
   ENUM_ENTRY_METHOD method;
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
     }
   return "UNKNOWN";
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
