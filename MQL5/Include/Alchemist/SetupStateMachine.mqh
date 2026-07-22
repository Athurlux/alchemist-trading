//+------------------------------------------------------------------+
//| SetupStateMachine.mqh - the Alchemist setup sequence enforcer    |
//|                                                                  |
//| Enforced order (PDF final setups, buy shown; sell is inverse):   |
//|  H1 bias -> H1 POI -> POI touch -> liquidity sweep ->            |
//|  LTF structure shift (CHOCH/BOS) -> IDM confirmed ->             |
//|  retrace into entry zone -> filters -> order.                    |
//| A setup can never skip a stage; stale events are never reused.   |
//+------------------------------------------------------------------+
#ifndef ALCHEMIST_FSM_MQH
#define ALCHEMIST_FSM_MQH

#include <Alchemist/StructureEngine.mqh>
#include <Alchemist/StateStore.mqh>
#include <Alchemist/POIEngine.mqh>
#include <Alchemist/LiquidityEngine.mqh>
#include <Alchemist/IDMEngine.mqh>
#include <Alchemist/EntryZoneEngine.mqh>
#include <Alchemist/SessionEngine.mqh>
#include <Alchemist/QuarterlyTheoryEngine.mqh>
#include <Alchemist/SMTEngine.mqh>
#include <Alchemist/TrendlineEngine.mqh>

class CSetupStateMachine
  {
private:
   string            m_symbol;
   ENUM_TIMEFRAMES   m_entry_tf;
   CLogger          *m_log;
   CMarketDataService *m_md;
   CStructureEngine *m_htf_structure;
   CPOIEngine       *m_poi_engine;
   CLiquidityEngine *m_liquidity;
   CStructureEngine *m_ltf_structure;
   CIDMEngine       *m_idm;
   CEntryZoneEngine *m_entry_zone;
   CSessionEngine   *m_session;
   CQuarterlyTheoryEngine *m_qt;
   CSMTEngine       *m_smt;
   CTrendlineEngine *m_trendline;

   //--- config
   bool              m_allow_counter_trend;
   int               m_poi_touch_timeout_bars;   // bars allowed in POI_ACTIVE
   int               m_setup_expiry_bars;        // bars from sweep to entry
   int               m_cooldown_bars;
   ENUM_ENTRY_METHOD m_entry_method;
   double            m_entry_zone_pct;           // custom-percentage limit placement
   int               m_pending_expiry_bars;
   bool              m_cancel_pending_on_poi_invalid;
   double            m_max_entry_distance_points;
   ENUM_SL_MODE      m_sl_mode;
   double            m_sl_buffer_points;
   double            m_sl_buffer_atr;
   double            m_sl_atr_mult;     // SL distance for SL_ATR mode
   double            m_min_stop_atr;
   double            m_max_stop_atr;
   int               m_atr_period;
   bool              m_reject_stop_too_wide;
   bool              m_reject_stop_too_narrow;
   ENUM_TP_MODE      m_tp_mode;
   double            m_target_rr;
   double            m_min_rr;
   bool              m_require_idm;
   bool              m_require_smt;
   bool              m_use_ts_filter;            // "TS" is UNDEFINED in the PDF:
                                                 // placeholder only, must stay false (see docs)

   //--- live state
   ENUM_SETUP_STATE  m_state;
   bool              m_bullish;
   string            m_setup_id;
   POIZone           m_setup_poi;
   SweepEvent        m_setup_sweep;
   StructureEvent    m_setup_shift;
   EntryZone         m_setup_zone;
   datetime          m_poi_touch_time;
   datetime          m_state_entered;
   int               m_bars_in_state;
   int               m_cooldown_left;
   ulong             m_order_ticket;
   ulong             m_position_ticket;
   ENUM_REJECT_CODE  m_last_reject;
   string            m_last_reject_detail;
   datetime          m_last_reject_time;       // V2: dashboard blocker tracking
   ENUM_SETUP_STATE  m_last_reject_state;
   ENUM_REJECT_CODE  m_prev_reject;            // V2: reject before the current one
   string            m_prev_reject_detail;
   datetime          m_prev_reject_time;

   void              Go(const ENUM_SETUP_STATE next, const string reason)
     {
      if(m_log != NULL)
         m_log.Transition(m_setup_id == "" ? "-" : m_setup_id, m_state, next, reason);
      m_state         = next;
      m_state_entered = TimeCurrent();
      m_bars_in_state = 0;
     }

   void              BuildSetupId(void)
     {
      m_setup_id = StringFormat("%s%s-%I64d-%I64d",
                     m_bullish ? "B" : "S",
                     StringSubstr(m_symbol, 0, 3),
                     (long)m_setup_poi.src_candle_time,
                     (long)m_setup_sweep.time);
     }

   double            StopBuffer(void)
     {
      double atr = 0.0;
      if(m_sl_buffer_atr > 0.0)
         atr = m_md.GetATR(m_symbol, m_entry_tf, m_atr_period, 1);
      const double pt = SymbolInfoDouble(m_symbol, SYMBOL_POINT);
      return MathMax(m_sl_buffer_points * pt, m_sl_buffer_atr * atr);
     }

public:
                     CSetupStateMachine(void) : m_log(NULL), m_md(NULL),
                                                m_htf_structure(NULL), m_poi_engine(NULL),
                                                m_liquidity(NULL), m_ltf_structure(NULL),
                                                m_idm(NULL), m_entry_zone(NULL),
                                                m_session(NULL), m_qt(NULL), m_smt(NULL),
                                                m_trendline(NULL),
                                                m_allow_counter_trend(false),
                                                m_poi_touch_timeout_bars(48),
                                                m_setup_expiry_bars(36),
                                                m_cooldown_bars(6),
                                                m_entry_method(ENTRY_MARKET_AFTER_CONFIRMATION),
                                                m_entry_zone_pct(50.0),
                                                m_pending_expiry_bars(24),
                                                m_cancel_pending_on_poi_invalid(true),
                                                m_max_entry_distance_points(0),
                                                m_sl_mode(SL_MAX_OF_PROTECTIVE_LEVELS),
                                                m_sl_buffer_points(10), m_sl_buffer_atr(0.1),
                                                m_sl_atr_mult(1.5),
                                                m_min_stop_atr(0.3), m_max_stop_atr(5.0),
                                                m_atr_period(14),
                                                m_reject_stop_too_wide(true),
                                                m_reject_stop_too_narrow(true),
                                                m_tp_mode(TP_FIXED_RR),
                                                m_target_rr(2.0), m_min_rr(1.5),
                                                m_require_idm(true), m_require_smt(false),
                                                m_use_ts_filter(false),
                                                m_state(ST_IDLE), m_bullish(true),
                                                m_setup_id(""), m_poi_touch_time(0),
                                                m_state_entered(0), m_bars_in_state(0),
                                                m_cooldown_left(0),
                                                m_order_ticket(0), m_position_ticket(0),
                                                m_last_reject(REJ_NONE), m_last_reject_detail(""),
                                                m_last_reject_time(0), m_last_reject_state(ST_IDLE),
                                                m_prev_reject(REJ_NONE), m_prev_reject_detail(""),
                                                m_prev_reject_time(0)
     {
      m_setup_poi.active = false;
      m_setup_sweep.valid = false;
      m_setup_shift.valid = false;
      m_setup_zone.valid = false;
     }

   void              Wire(const string symbol, const ENUM_TIMEFRAMES entry_tf,
                          CLogger *log, CMarketDataService *md,
                          CStructureEngine *htf_structure, CPOIEngine *poi_engine,
                          CLiquidityEngine *liquidity, CStructureEngine *ltf_structure,
                          CIDMEngine *idm, CEntryZoneEngine *entry_zone,
                          CSessionEngine *session, CQuarterlyTheoryEngine *qt,
                          CSMTEngine *smt, CTrendlineEngine *trendline)
     {
      m_symbol        = symbol;
      m_entry_tf      = entry_tf;
      m_log           = log;
      m_md            = md;
      m_htf_structure = htf_structure;
      m_poi_engine    = poi_engine;
      m_liquidity     = liquidity;
      m_ltf_structure = ltf_structure;
      m_idm           = idm;
      m_entry_zone    = entry_zone;
      m_session       = session;
      m_qt            = qt;
      m_smt           = smt;
      m_trendline     = trendline;
     }

   void              Configure(const bool allow_counter_trend,
                               const int poi_touch_timeout_bars, const int setup_expiry_bars,
                               const int cooldown_bars,
                               const ENUM_ENTRY_METHOD entry_method, const double entry_zone_pct,
                               const int pending_expiry_bars, const bool cancel_pending_on_poi_invalid,
                               const double max_entry_distance_points,
                               const ENUM_SL_MODE sl_mode, const double sl_buffer_points,
                               const double sl_buffer_atr, const double sl_atr_mult,
                               const double min_stop_atr,
                               const double max_stop_atr, const int atr_period,
                               const bool reject_stop_too_wide, const bool reject_stop_too_narrow,
                               const ENUM_TP_MODE tp_mode, const double target_rr, const double min_rr,
                               const bool require_idm, const bool require_smt,
                               const bool use_ts_filter)
     {
      m_allow_counter_trend    = allow_counter_trend;
      m_poi_touch_timeout_bars = poi_touch_timeout_bars;
      m_setup_expiry_bars      = setup_expiry_bars;
      m_cooldown_bars          = cooldown_bars;
      m_entry_method           = entry_method;
      m_entry_zone_pct         = entry_zone_pct;
      m_pending_expiry_bars    = pending_expiry_bars;
      m_cancel_pending_on_poi_invalid = cancel_pending_on_poi_invalid;
      m_max_entry_distance_points = max_entry_distance_points;
      m_sl_mode         = sl_mode;
      m_sl_buffer_points= sl_buffer_points;
      m_sl_buffer_atr   = sl_buffer_atr;
      m_sl_atr_mult     = sl_atr_mult;
      m_min_stop_atr    = min_stop_atr;
      m_max_stop_atr    = max_stop_atr;
      m_atr_period      = atr_period;
      m_reject_stop_too_wide   = reject_stop_too_wide;
      m_reject_stop_too_narrow = reject_stop_too_narrow;
      m_tp_mode   = tp_mode;
      m_target_rr = target_rr;
      m_min_rr    = min_rr;
      m_require_idm = require_idm;
      m_require_smt = require_smt;
      m_use_ts_filter = use_ts_filter; // intentionally unused in v1 (undefined in PDF)
     }

   //--- accessors for panel/persistence
   ENUM_SETUP_STATE  State(void) const        { return m_state; }
   string            SetupId(void) const      { return m_setup_id; }
   bool              IsBullish(void) const    { return m_bullish; }
   ENUM_REJECT_CODE  LastReject(void) const   { return m_last_reject; }
   string            LastRejectDetail(void) const { return m_last_reject_detail; }
   bool              GetSweep(SweepEvent &out) const { out = m_setup_sweep; return m_setup_sweep.valid; }
   bool              GetShift(StructureEvent &out) const { out = m_setup_shift; return m_setup_shift.valid; }
   bool              GetZone(EntryZone &out) const { out = m_setup_zone; return m_setup_zone.valid; }
   ulong             PositionTicket(void) const { return m_position_ticket; }
   ulong             OrderTicket(void) const    { return m_order_ticket; }

   void              NoteReject(const ENUM_REJECT_CODE code, const string detail)
     {
      // roll the previous reject only when the blocker actually changed,
      // so the dashboard can show "current blocker" vs "previous reject"
      if(m_last_reject != REJ_NONE &&
         (m_last_reject != code || m_last_reject_state != m_state))
        {
         m_prev_reject        = m_last_reject;
         m_prev_reject_detail = m_last_reject_detail;
         m_prev_reject_time   = m_last_reject_time;
        }
      m_last_reject        = code;
      m_last_reject_detail = detail;
      m_last_reject_time   = TimeCurrent();
      m_last_reject_state  = m_state;
      if(m_log != NULL) m_log.Rejection(m_setup_id == "" ? "-" : m_setup_id, code, detail);
     }

   // V2 dashboard: the last reject counts as the CURRENT blocker only when
   // it was raised in the current state after entering it. Older rejects
   // are history, not the reason nothing is happening now.
   bool              CurrentBlocker(ENUM_REJECT_CODE &code, string &detail) const
     {
      if(m_last_reject == REJ_NONE) return false;
      if(m_last_reject_state != m_state) return false;
      if(m_last_reject_time < m_state_entered) return false;
      code   = m_last_reject;
      detail = m_last_reject_detail;
      return true;
     }
   ENUM_REJECT_CODE  PreviousReject(void) const       { return m_prev_reject; }
   string            PreviousRejectDetail(void) const { return m_prev_reject_detail; }
   datetime          PreviousRejectTime(void) const   { return m_prev_reject_time; }
   datetime          LastRejectTime(void) const       { return m_last_reject_time; }

   // V2 router support: is a Sniper setup far enough along that an
   // overlapping same-direction intraday candidate would duplicate it?
   bool              CommitmentActive(void) const
     {
      return (m_state == ST_ENTRY_READY || m_state == ST_ORDER_SUBMITTED ||
              m_state == ST_POSITION_OPEN || m_state == ST_POSITION_MANAGEMENT ||
              m_state == ST_WAITING_FOR_ENTRY_RETRACE);
     }

   void              Invalidate(const ENUM_REJECT_CODE code, const string reason)
     {
      NoteReject(code, reason);
      m_cooldown_left = m_cooldown_bars;
      Go(ST_SETUP_INVALIDATED, reason);
      Go(ST_COOLDOWN, "post-invalidation cooldown");
     }

   void              ResetSetup(const string reason)
     {
      m_setup_poi.active  = false;
      m_setup_sweep.valid = false;
      m_setup_shift.valid = false;
      m_setup_zone.valid  = false;
      m_setup_id          = "";
      m_poi_touch_time    = 0;
      m_order_ticket      = 0;
      m_position_ticket   = 0;
      if(m_entry_zone != NULL) m_entry_zone.Reset();
      Go(ST_IDLE, reason);
     }

   //--- execution callbacks (from main EA / OnTradeTransaction) ------
   void              NotifyOrderSubmitted(const ulong order_ticket)
     {
      m_order_ticket = order_ticket;
      Go(ST_ORDER_SUBMITTED, "order sent");
     }
   void              NotifyPositionOpened(const ulong position_ticket)
     {
      m_position_ticket = position_ticket;
      if(m_state == ST_ORDER_SUBMITTED || m_state == ST_ENTRY_READY)
         Go(ST_POSITION_OPEN, "fill confirmed");
     }
   void              NotifyPositionClosed(void)
     {
      if(m_state == ST_POSITION_OPEN || m_state == ST_POSITION_MANAGEMENT ||
         m_state == ST_ORDER_SUBMITTED)
        {
         m_cooldown_left = m_cooldown_bars;
         Go(ST_SETUP_COMPLETED, "position closed");
         Go(ST_COOLDOWN, "post-trade cooldown");
        }
     }
   void              NotifyPendingCancelled(void)
     {
      if(m_state == ST_ORDER_SUBMITTED)
         Invalidate(REJ_SETUP_EXPIRED, "pending order cancelled/expired");
     }

   //--- SL/TP computation -------------------------------------------
   // entry_ref: intended entry price. Returns REJ_NONE or a rejection.
   ENUM_REJECT_CODE  ComputeSLTP(const double entry_ref, double &sl, double &tp, string &detail)
     {
      detail = "";
      const double buffer = StopBuffer();
      const double atr = m_md.GetATR(m_symbol, m_entry_tf, m_atr_period, 1);
      double protective = 0.0;

      if(m_bullish)
        {
         switch(m_sl_mode)
           {
            case SL_BEYOND_SWEEP_EXTREME:   protective = m_setup_sweep.extreme; break;
            case SL_BEYOND_POI:             protective = m_setup_poi.low; break;
            case SL_BEYOND_ORDER_BLOCK:     protective = m_setup_zone.low; break;
            case SL_BEYOND_STRUCTURE_SWING: protective = m_setup_shift.broken_level; break;
            case SL_ATR:                    protective = entry_ref - m_sl_atr_mult * atr + buffer; break;
            case SL_MAX_OF_PROTECTIVE_LEVELS:
               protective = MathMin(m_setup_sweep.extreme,
                            MathMin(m_setup_zone.valid ? m_setup_zone.low : m_setup_sweep.extreme,
                                    m_setup_poi.active ? m_setup_poi.low : m_setup_sweep.extreme));
               break;
           }
         sl = protective - buffer;
        }
      else
        {
         switch(m_sl_mode)
           {
            case SL_BEYOND_SWEEP_EXTREME:   protective = m_setup_sweep.extreme; break;
            case SL_BEYOND_POI:             protective = m_setup_poi.high; break;
            case SL_BEYOND_ORDER_BLOCK:     protective = m_setup_zone.high; break;
            case SL_BEYOND_STRUCTURE_SWING: protective = m_setup_shift.broken_level; break;
            case SL_ATR:                    protective = entry_ref + m_sl_atr_mult * atr - buffer; break;
            case SL_MAX_OF_PROTECTIVE_LEVELS:
               protective = MathMax(m_setup_sweep.extreme,
                            MathMax(m_setup_zone.valid ? m_setup_zone.high : m_setup_sweep.extreme,
                                    m_setup_poi.active ? m_setup_poi.high : m_setup_sweep.extreme));
               break;
           }
         sl = protective + buffer;
        }
      sl = AlchNormalizePrice(m_symbol, sl);

      const double stop_dist = MathAbs(entry_ref - sl);
      if(atr > 0)
        {
         if(m_reject_stop_too_narrow && m_min_stop_atr > 0 && stop_dist < m_min_stop_atr * atr)
           {
            detail = StringFormat("stop %.5f < %.2f ATR", stop_dist, m_min_stop_atr);
            return REJ_STOP_TOO_CLOSE;
           }
         if(m_reject_stop_too_wide && m_max_stop_atr > 0 && stop_dist > m_max_stop_atr * atr)
           {
            detail = StringFormat("stop %.5f > %.2f ATR", stop_dist, m_max_stop_atr);
            return REJ_STOP_TOO_WIDE;
           }
        }

      //--- take profit
      double rr_target = m_target_rr;
      tp = 0.0;
      if(m_tp_mode == TP_EXTERNAL_LIQUIDITY || m_tp_mode == TP_PREVIOUS_HIGH_LOW)
        {
         double target = 0.0;
         if(m_liquidity.NearestTarget(m_bullish, entry_ref, target))
           {
            const double rr = MathAbs(target - entry_ref) / stop_dist;
            if(rr >= m_min_rr) { tp = target; }
           }
        }
      if(tp == 0.0) // fixed RR (also the fallback for liquidity modes)
         tp = m_bullish ? entry_ref + rr_target * stop_dist
                        : entry_ref - rr_target * stop_dist;
      tp = AlchNormalizePrice(m_symbol, tp);

      const double final_rr = MathAbs(tp - entry_ref) / stop_dist;
      if(final_rr < m_min_rr)
        {
         detail = StringFormat("RR %.2f < minimum %.2f", final_rr, m_min_rr);
         return REJ_RR_TOO_LOW;
        }
      return REJ_NONE;
     }

   //--- filter gate at ENTRY_READY ----------------------------------
   ENUM_REJECT_CODE  FiltersPass(string &detail)
     {
      detail = "";
      if(!m_session.TradingWindowOpen())
        { detail = "outside trading window"; return REJ_SESSION_BLOCKED; }
      string qt_why = "";
      if(m_qt != NULL && !m_qt.EntryAllowed(qt_why))
        { detail = qt_why; return REJ_QT_BLOCKED; }
      if(m_smt != NULL && m_require_smt &&
         !m_smt.Pass(m_bullish, m_setup_sweep.confirm_time))
        { detail = "SMT divergence required but absent"; return REJ_SMT_NOT_CONFIRMED; }
      if(m_trendline != NULL && m_trendline.Enabled() &&
         !m_trendline.Pass(m_bullish, m_setup_sweep.confirm_time))
        { detail = "no confirmed third trendline touch"; return REJ_TRENDLINE_NOT_CONFIRMED; }
      return REJ_NONE;
     }

   //--- limit entry price from zone ---------------------------------
   double            LimitPriceFromZone(void) const
     {
      const double hi = m_setup_zone.high, lo = m_setup_zone.low;
      switch(m_entry_method)
        {
         case ENTRY_LIMIT_AT_ZONE_PROXIMAL:  return m_bullish ? hi : lo;
         case ENTRY_LIMIT_AT_ZONE_MIDPOINT:  return (hi + lo) / 2.0;
         case ENTRY_LIMIT_AT_ZONE_DISTAL:    return m_bullish ? lo : hi;
         case ENTRY_LIMIT_AT_CUSTOM_PERCENTAGE:
            return m_bullish ? hi - (hi - lo) * m_entry_zone_pct / 100.0
                             : lo + (hi - lo) * m_entry_zone_pct / 100.0;
         default: return 0.0;
        }
     }

   //--- tick-level processing (POI touch monitoring only) -----------
   void              OnTick(const double bid, const double ask)
     {
      if(m_state == ST_WAITING_FOR_POI_TOUCH && m_setup_poi.active)
        {
         const double px = m_bullish ? bid : ask;
         if(px <= m_setup_poi.high && px >= m_setup_poi.low)
           {
            m_poi_touch_time = TimeCurrent();
            Go(ST_POI_ACTIVE, "price touched POI");
           }
        }
     }

   // The main advance, called once per new CLOSED entry-TF bar, after all
   // engines were updated. Returns true when an EntrySignal is ready.
   bool              OnEntryBarClosed(EntrySignal &signal)
     {
      signal.Init();
      m_bars_in_state++;

      //--- global maintenance ---------------------------------------
      // POI invalidation cancels most in-flight states
      if(m_state >= ST_HTF_POI_IDENTIFIED && m_state <= ST_WAITING_FOR_ENTRY_RETRACE)
        {
         POIZone poi;
         if(!m_poi_engine.Get(poi) || !poi.active || poi.bullish != m_bullish)
           {
            Invalidate(REJ_POI_INVALIDATED, "active POI lost/invalidated");
            return false;
           }
         m_setup_poi = poi;
        }
      // sweep-extreme violation after the sweep = failed setup
      if(m_state >= ST_LIQUIDITY_SWEPT && m_state <= ST_ENTRY_READY && m_setup_sweep.valid)
        {
         MqlRates r[];
         if(m_md.GetClosedRates(m_symbol, m_entry_tf, 1, r) == 1)
           {
            if(m_bullish && r[0].close < m_setup_sweep.extreme)
              { Invalidate(REJ_SETUP_EXPIRED, "close below sweep extreme"); return false; }
            if(!m_bullish && r[0].close > m_setup_sweep.extreme)
              { Invalidate(REJ_SETUP_EXPIRED, "close above sweep extreme"); return false; }
           }
        }
      // stage expiry from sweep onwards
      if(m_state >= ST_LIQUIDITY_SWEPT && m_state <= ST_ENTRY_READY &&
         m_setup_expiry_bars > 0 && m_setup_sweep.valid)
        {
         const long age = (long)(TimeCurrent() - m_setup_sweep.confirm_time)
                          / PeriodSeconds(m_entry_tf);
         if(age > m_setup_expiry_bars)
           { Invalidate(REJ_SETUP_EXPIRED, "setup expired after sweep"); return false; }
        }

      switch(m_state)
        {
         case ST_COOLDOWN:
           {
            if(--m_cooldown_left <= 0) ResetSetup("cooldown finished");
            return false;
           }

         case ST_IDLE:
           {
            const ENUM_HTF_BIAS bias = m_htf_structure.Bias();
            if(bias == BIAS_BULLISH)      { m_bullish = true;  Go(ST_HTF_BIAS_ESTABLISHED, "H1 bias bullish"); }
            else if(bias == BIAS_BEARISH) { m_bullish = false; Go(ST_HTF_BIAS_ESTABLISHED, "H1 bias bearish"); }
            else if(m_allow_counter_trend && bias == BIAS_TRANSITIONAL)
              {
               // counter-trend: trade the direction of the transition
               StructureEvent ev;
               if(m_htf_structure.LastEvent(ev))
                 { m_bullish = ev.bullish; Go(ST_HTF_BIAS_ESTABLISHED, "transitional bias (counter-trend allowed)"); }
              }
            else
               NoteReject(REJ_NO_HTF_BIAS, "bias " + BiasToString(bias));
            return false;
           }

         case ST_HTF_BIAS_ESTABLISHED:
           {
            // bias may flip while waiting
            const ENUM_HTF_BIAS bias = m_htf_structure.Bias();
            if((m_bullish && bias == BIAS_BEARISH) || (!m_bullish && bias == BIAS_BULLISH))
              { ResetSetup("bias flipped"); return false; }
            POIZone poi;
            if(m_poi_engine.Get(poi) && poi.active && poi.bullish == m_bullish)
              {
               m_setup_poi = poi;
               Go(ST_HTF_POI_IDENTIFIED, "fresh POI available");
               Go(ST_WAITING_FOR_POI_TOUCH, "arming touch monitor");
              }
            else
               NoteReject(REJ_NO_VALID_POI, "no active POI for direction");
            return false;
           }

         case ST_WAITING_FOR_POI_TOUCH:
            return false; // advanced by OnTick()

         case ST_POI_ACTIVE:
           {
            if(m_poi_touch_timeout_bars > 0 && m_bars_in_state > m_poi_touch_timeout_bars)
              { Invalidate(REJ_SETUP_EXPIRED, "POI active timeout"); return false; }
            SweepEvent sweep;
            if(m_liquidity.LastSweep(sweep) && sweep.bullish == m_bullish &&
               sweep.confirm_time >= m_poi_touch_time)
              {
               m_setup_sweep = sweep;
               m_liquidity.ConsumeSweep();
               BuildSetupId();
               Go(ST_LIQUIDITY_SWEPT, "liquidity sweep " + sweep.source);
              }
            else
               NoteReject(REJ_NO_LIQUIDITY_SWEEP, "waiting for sweep");
            return false;
           }

         case ST_LIQUIDITY_SWEPT:
           {
            StructureEvent ev;
            if(m_ltf_structure.LastEvent(ev) && ev.bullish == m_bullish &&
               ev.confirm_time >= m_setup_sweep.confirm_time)
              {
               m_setup_shift = ev;
               m_ltf_structure.ConsumeEvent();
               Go(ST_LTF_STRUCTURE_SHIFT_CONFIRMED,
                  ev.is_choch ? "LTF CHOCH confirmed" : "LTF BOS confirmed");
              }
            else
               NoteReject(REJ_NO_STRUCTURE_SHIFT, "waiting for LTF shift");
            return false;
           }

         case ST_LTF_STRUCTURE_SHIFT_CONFIRMED:
           {
            if(!m_require_idm || !m_idm.Enabled() ||
               m_idm.ConfirmedFor(m_bullish, m_setup_sweep.confirm_time))
               Go(ST_IDM_CONFIRMED, m_require_idm ? "IDM cleared" : "IDM check disabled");
            else
               NoteReject(REJ_IDM_NOT_CONFIRMED, "IDM not yet cleared");
            return false;
           }

         case ST_IDM_CONFIRMED:
           {
            if(!m_entry_zone.BuildFromShift(m_setup_shift))
              { Invalidate(REJ_ENTRY_ZONE_NOT_REACHED, "no entry zone derivable"); return false; }
            m_entry_zone.Get(m_setup_zone);
            if(m_entry_method == ENTRY_MARKET_AFTER_CONFIRMATION)
               Go(ST_WAITING_FOR_ENTRY_RETRACE, "waiting for retrace into zone");
            else
              {
               // limit methods go straight to ENTRY_READY with a zone price
               Go(ST_ENTRY_READY, "limit order at zone");
              }
            return (m_state == ST_ENTRY_READY ? EmitSignal(signal) : false);
           }

         case ST_WAITING_FOR_ENTRY_RETRACE:
           {
            if(m_entry_zone.Expired(TimeCurrent()))
              { Invalidate(REJ_ENTRY_ZONE_NOT_REACHED, "entry zone expired"); return false; }
            MqlRates r[];
            if(m_md.GetClosedRates(m_symbol, m_entry_tf, 1, r) != 1) return false;
            const bool touched = (r[0].low <= m_setup_zone.high && r[0].high >= m_setup_zone.low);
            if(!touched) { NoteReject(REJ_ENTRY_ZONE_NOT_REACHED, "no retrace yet"); return false; }
            // distance guard: current price must still be near the zone
            const double px = m_bullish ? SymbolInfoDouble(m_symbol, SYMBOL_ASK)
                                        : SymbolInfoDouble(m_symbol, SYMBOL_BID);
            const double pt = SymbolInfoDouble(m_symbol, SYMBOL_POINT);
            if(m_max_entry_distance_points > 0)
              {
               const double edge = m_bullish ? m_setup_zone.high : m_setup_zone.low;
               if(MathAbs(px - edge) > m_max_entry_distance_points * pt)
                 { NoteReject(REJ_ENTRY_ZONE_NOT_REACHED, "price ran too far from zone"); return false; }
              }
            Go(ST_ENTRY_READY, "retrace into zone confirmed");
            return EmitSignal(signal);
           }

         case ST_ENTRY_READY:
            // still ready (e.g. earlier attempt hit a transient filter):
            return EmitSignal(signal);

         case ST_ORDER_SUBMITTED:
           {
            // pending order expiry safety (server-side expiry is also set)
            if(m_entry_method != ENTRY_MARKET_AFTER_CONFIRMATION &&
               m_pending_expiry_bars > 0 && m_bars_in_state > m_pending_expiry_bars)
               NotifyPendingCancelled();
            return false;
           }

         case ST_POSITION_OPEN:
            Go(ST_POSITION_MANAGEMENT, "management active");
            return false;

         case ST_POSITION_MANAGEMENT:
         case ST_SETUP_COMPLETED:
         case ST_SETUP_INVALIDATED:
         case ST_HTF_POI_IDENTIFIED:
            return false;
        }
      return false;
     }

   bool              EmitSignal(EntrySignal &signal)
     {
      string detail = "";
      const ENUM_REJECT_CODE f = FiltersPass(detail);
      if(f != REJ_NONE) { NoteReject(f, detail); return false; }

      double entry_ref;
      if(m_entry_method == ENTRY_MARKET_AFTER_CONFIRMATION)
         entry_ref = m_bullish ? SymbolInfoDouble(m_symbol, SYMBOL_ASK)
                               : SymbolInfoDouble(m_symbol, SYMBOL_BID);
      else
         entry_ref = LimitPriceFromZone();
      if(entry_ref <= 0) return false;

      double sl = 0, tp = 0;
      const ENUM_REJECT_CODE s = ComputeSLTP(entry_ref, sl, tp, detail);
      if(s != REJ_NONE)
        {
         NoteReject(s, detail);
         // structural rejections end the setup; RR may improve on later bars
         if(s == REJ_STOP_TOO_WIDE || s == REJ_STOP_TOO_CLOSE)
            Invalidate(s, detail);
         return false;
        }

      signal.Init();
      signal.ready         = true;
      signal.family        = SETUP_SNIPER;
      signal.context       = CONTEXT_HTF_ALIGNED;  // Sniper requires HTF alignment
      signal.bullish       = m_bullish;
      signal.source_timeframe = m_entry_tf;
      signal.entry_timeframe  = m_entry_tf;
      signal.entry_price   = (m_entry_method == ENTRY_MARKET_AFTER_CONFIRMATION ? 0.0
                              : AlchNormalizePrice(m_symbol, entry_ref));
      signal.sl            = sl;
      signal.tp            = tp;
      const double stop_d  = MathAbs(entry_ref - sl);
      signal.planned_rr    = (stop_d > 0 ? MathAbs(tp - entry_ref) / stop_d : 0.0);
      signal.zone_high     = m_setup_zone.high;
      signal.zone_low      = m_setup_zone.low;
      signal.sweep_extreme = m_setup_sweep.extreme;
      signal.zone_type     = m_setup_zone.kind;
      signal.setup_id      = m_setup_id;
      signal.structure_time= m_setup_shift.confirm_time;
      signal.method        = m_entry_method;
      signal.quality_percent = 100.0;              // Sniper: all mandatory stages passed
      signal.quality_grade   = "A+";
      signal.htf_aligned     = true;
      signal.liquidity_sweep_present = m_setup_sweep.valid;
      signal.idm_confirmed   = (m_require_idm && m_idm != NULL && m_idm.Enabled());
      signal.displacement_confirmed = (m_setup_shift.displacement_body > 0);
      signal.smt_confirmed   = (m_smt != NULL && m_smt.Enabled() &&
                                m_smt.HasDivergence(m_bullish, m_setup_sweep.confirm_time));
      signal.qt_confirmed    = (m_qt != NULL && m_qt.Enabled());
      signal.created_time    = m_setup_sweep.confirm_time;
      signal.armed_time      = TimeCurrent();
      signal.expiry_time     = m_setup_zone.expiry;
      signal.invalidation_price = sl;
      signal.rationale       = "sniper sequence complete";
      return true;
     }

   int               PendingExpiryBars(void) const { return m_pending_expiry_bars; }
   bool              CancelPendingOnPOIInvalid(void) const { return m_cancel_pending_on_poi_invalid; }

   //--- persistence -------------------------------------------------
   void              SaveTo(CStateStore &store) const
     {
      store.SetI("fsm_state", (long)m_state);
      store.SetI("fsm_bullish", m_bullish ? 1 : 0);
      store.Set("fsm_setup_id", m_setup_id);
      store.SetT("fsm_poi_touch", m_poi_touch_time);
      store.SetI("fsm_order_ticket", (long)m_order_ticket);
      store.SetI("fsm_position_ticket", (long)m_position_ticket);
      store.SetI("fsm_cooldown_left", m_cooldown_left);
      store.SetI("poi_active", m_setup_poi.active ? 1 : 0);
      store.SetI("poi_bullish", m_setup_poi.bullish ? 1 : 0);
      store.SetD("poi_high", m_setup_poi.high);
      store.SetD("poi_low", m_setup_poi.low);
      store.SetT("poi_src", m_setup_poi.src_candle_time);
      store.SetT("poi_expiry", m_setup_poi.expiry);
      store.SetD("poi_invalidation", m_setup_poi.invalidation_price);
      store.SetI("sweep_valid", m_setup_sweep.valid ? 1 : 0);
      store.SetD("sweep_level", m_setup_sweep.level);
      store.SetD("sweep_extreme", m_setup_sweep.extreme);
      store.SetT("sweep_time", m_setup_sweep.time);
      store.SetT("sweep_confirm", m_setup_sweep.confirm_time);
      store.Set("sweep_source", m_setup_sweep.source);
      store.SetI("zone_valid", m_setup_zone.valid ? 1 : 0);
      store.SetD("zone_high", m_setup_zone.high);
      store.SetD("zone_low", m_setup_zone.low);
      store.SetT("zone_expiry", m_setup_zone.expiry);
      store.Set("zone_kind", m_setup_zone.kind);
     }

   void              RestoreFrom(CStateStore &store, CPOIEngine *poi_engine)
     {
      const ENUM_SETUP_STATE saved = (ENUM_SETUP_STATE)store.GetI("fsm_state", (long)ST_IDLE);
      m_bullish        = (store.GetI("fsm_bullish", 1) == 1);
      m_setup_id       = store.Get("fsm_setup_id", "");
      m_poi_touch_time = store.GetT("fsm_poi_touch", 0);
      m_order_ticket   = (ulong)store.GetI("fsm_order_ticket", 0);
      m_position_ticket= (ulong)store.GetI("fsm_position_ticket", 0);
      m_cooldown_left  = (int)store.GetI("fsm_cooldown_left", 0);

      m_setup_poi.active   = (store.GetI("poi_active", 0) == 1);
      m_setup_poi.bullish  = (store.GetI("poi_bullish", 1) == 1);
      m_setup_poi.high     = store.GetD("poi_high");
      m_setup_poi.low      = store.GetD("poi_low");
      m_setup_poi.src_candle_time = store.GetT("poi_src");
      m_setup_poi.expiry   = store.GetT("poi_expiry");
      m_setup_poi.invalidation_price = store.GetD("poi_invalidation");
      m_setup_sweep.valid  = (store.GetI("sweep_valid", 0) == 1);
      m_setup_sweep.bullish= m_bullish;
      m_setup_sweep.level  = store.GetD("sweep_level");
      m_setup_sweep.extreme= store.GetD("sweep_extreme");
      m_setup_sweep.time   = store.GetT("sweep_time");
      m_setup_sweep.confirm_time = store.GetT("sweep_confirm");
      m_setup_sweep.source = store.Get("sweep_source");
      m_setup_zone.valid   = (store.GetI("zone_valid", 0) == 1);
      m_setup_zone.high    = store.GetD("zone_high");
      m_setup_zone.low     = store.GetD("zone_low");
      m_setup_zone.expiry  = store.GetT("zone_expiry");
      m_setup_zone.kind    = store.Get("zone_kind");

      //--- validate restored state before adopting it
      bool valid = true;
      if(m_setup_poi.active && m_setup_poi.expiry > 0 && TimeCurrent() >= m_setup_poi.expiry)
         valid = false;
      if(saved >= ST_LIQUIDITY_SWEPT && saved <= ST_ENTRY_READY && !m_setup_sweep.valid)
         valid = false;
      if(saved >= ST_WAITING_FOR_ENTRY_RETRACE && saved <= ST_ENTRY_READY &&
         m_setup_zone.valid && m_setup_zone.expiry > 0 && TimeCurrent() >= m_setup_zone.expiry)
         valid = false;
      //--- positions/orders: verify tickets still exist
      if(saved == ST_ORDER_SUBMITTED && m_order_ticket > 0 && !OrderSelect(m_order_ticket))
        {
         // order may have filled meanwhile -> check position below
         if(m_position_ticket == 0 || !PositionSelectByTicket(m_position_ticket))
            valid = false;
        }
      if((saved == ST_POSITION_OPEN || saved == ST_POSITION_MANAGEMENT))
        {
         if(m_position_ticket == 0 || !PositionSelectByTicket(m_position_ticket))
           {
            // position closed while we were offline: complete the setup
            m_cooldown_left = m_cooldown_bars;
            if(m_setup_poi.active && poi_engine != NULL) poi_engine.RestoreState(m_setup_poi);
            Go(ST_COOLDOWN, "restored: position already closed");
            return;
           }
        }
      if(!valid)
        {
         if(m_log != NULL) m_log.Info("Restored setup no longer valid - starting fresh");
         ResetSetup("stale persisted state");
         return;
        }
      if(m_setup_poi.active && poi_engine != NULL)
         poi_engine.RestoreState(m_setup_poi);
      m_state = saved;
      if(m_log != NULL)
         m_log.Info("Setup state restored: " + SetupStateToString(m_state) +
                    (m_setup_id != "" ? " (" + m_setup_id + ")" : ""));
     }
  };

#endif // ALCHEMIST_FSM_MQH
