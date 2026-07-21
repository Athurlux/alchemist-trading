//+------------------------------------------------------------------+
//| StructureEngine.mqh - HH/HL/LH/LL, BOS, CHOCH, bias              |
//|                                                                  |
//| Definitions (docs/STRATEGY_SPECIFICATION.md §Market Structure):  |
//|  - Bullish BOS: a CLOSED candle closes above the most recent     |
//|    unbroken confirmed external swing high by >= break buffer,    |
//|    while structure is already bullish.                           |
//|  - Bullish CHOCH: same close condition against the PROTECTED     |
//|    swing high while structure is bearish. Protected swing =      |
//|    most recent confirmed external swing high that formed before  |
//|    the current extreme low of the bearish leg.                   |
//|  - Wick-only breaks never create BOS/CHOCH (they mark "swept").  |
//+------------------------------------------------------------------+
#ifndef ALCHEMIST_STRUCTURE_MQH
#define ALCHEMIST_STRUCTURE_MQH

#include <Alchemist/SwingDetector.mqh>

class CStructureEngine
  {
private:
   string            m_symbol;
   ENUM_TIMEFRAMES   m_tf;
   CSwingDetector   *m_swings;
   CMarketDataService *m_md;
   CLogger          *m_log;

   ENUM_STRUCTURE_BREAK_MODE m_break_mode;
   double            m_buffer_points;
   double            m_buffer_atr;
   int               m_atr_period;
   bool              m_require_displacement;
   double            m_min_disp_body_atr;

   ENUM_HTF_BIAS     m_bias;
   bool              m_transition_bullish; // direction of the CHOCH that made bias TRANSITIONAL
   StructureEvent    m_last_event;
   datetime          m_last_bar_processed;

   //--- current leg extremes (confirmed swings)
   SwingPoint        m_ref_high;    // level a bullish break must exceed
   SwingPoint        m_ref_low;     // level a bearish break must exceed
   bool              m_has_ref_high;
   bool              m_has_ref_low;

   double            BreakBuffer(void)
     {
      double atr = 0.0;
      if(m_buffer_atr > 0.0 && m_md != NULL)
         atr = m_md.GetATR(m_symbol, m_tf, m_atr_period, 1);
      const double pt = SymbolInfoDouble(m_symbol, SYMBOL_POINT);
      return MathMax(m_buffer_points * pt, m_buffer_atr * atr);
     }

   void              RefreshReferences(void)
     {
      SwingPoint sp;
      // reference high = most recent confirmed, unbroken, external swing high
      m_has_ref_high = false;
      for(int n = 0; n < m_swings.Count(); ++n)
        {
         if(!m_swings.GetByType(true, n, sp)) break;
         if(sp.broken || sp.internal) continue;
         m_ref_high = sp; m_has_ref_high = true; break;
        }
      m_has_ref_low = false;
      for(int n = 0; n < m_swings.Count(); ++n)
        {
         if(!m_swings.GetByType(false, n, sp)) break;
         if(sp.broken || sp.internal) continue;
         m_ref_low = sp; m_has_ref_low = true; break;
        }
     }

public:
                     CStructureEngine(void) : m_swings(NULL), m_md(NULL), m_log(NULL),
                                              m_break_mode(BREAK_CLOSE_ONLY),
                                              m_buffer_points(0), m_buffer_atr(0),
                                              m_atr_period(14),
                                              m_require_displacement(false),
                                              m_min_disp_body_atr(0),
                                              m_bias(BIAS_NEUTRAL),
                                              m_transition_bullish(false),
                                              m_last_bar_processed(0),
                                              m_has_ref_high(false), m_has_ref_low(false)
     {
      m_last_event.valid = false;
     }

   void              Configure(const string symbol, const ENUM_TIMEFRAMES tf,
                               CSwingDetector *swings, CMarketDataService *md, CLogger *log,
                               const ENUM_STRUCTURE_BREAK_MODE break_mode,
                               const double buffer_points, const double buffer_atr,
                               const int atr_period,
                               const bool require_displacement, const double min_disp_body_atr)
     {
      m_symbol               = symbol;
      m_tf                   = tf;
      m_swings               = swings;
      m_md                   = md;
      m_log                  = log;
      m_break_mode           = break_mode;
      m_buffer_points        = buffer_points;
      m_buffer_atr           = buffer_atr;
      m_atr_period           = atr_period;
      m_require_displacement = require_displacement;
      m_min_disp_body_atr    = min_disp_body_atr;
     }

   ENUM_HTF_BIAS     Bias(void) const { return m_bias; }
   bool              LastEvent(StructureEvent &out) const { out = m_last_event; return m_last_event.valid; }
   void              ConsumeEvent(void) { m_last_event.valid = false; }

   //--- Pure break check, testable in scripts.
   static bool       IsBullishBreak(const double close_, const double high_,
                                    const double level, const double buffer,
                                    const ENUM_STRUCTURE_BREAK_MODE mode)
     {
      const bool close_ok = (close_ > level + buffer);
      if(mode == BREAK_CLOSE_ONLY) return close_ok;
      return close_ok && (high_ > level + buffer);
     }
   static bool       IsBearishBreak(const double close_, const double low_,
                                    const double level, const double buffer,
                                    const ENUM_STRUCTURE_BREAK_MODE mode)
     {
      const bool close_ok = (close_ < level - buffer);
      if(mode == BREAK_CLOSE_ONLY) return close_ok;
      return close_ok && (low_ < level - buffer);
     }

   // Call once per new bar of m_tf (after m_swings.Update()).
   void              Update(void)
     {
      if(m_swings == NULL || m_md == NULL) return;
      MqlRates r[];
      if(m_md.GetClosedRates(m_symbol, m_tf, 2, r) < 1) return;
      if(r[0].time == m_last_bar_processed) return;
      m_last_bar_processed = r[0].time;

      RefreshReferences();
      const double buffer = BreakBuffer();
      const double body   = MathAbs(r[0].close - r[0].open);
      double disp_min = 0.0;
      if(m_require_displacement && m_min_disp_body_atr > 0.0)
         disp_min = m_min_disp_body_atr * m_md.GetATR(m_symbol, m_tf, m_atr_period, 1);

      //--- bullish break of reference high?
      if(m_has_ref_high &&
         IsBullishBreak(r[0].close, r[0].high, m_ref_high.price, buffer, m_break_mode))
        {
         if(!(m_require_displacement && body < disp_min))
           {
            StructureEvent ev;
            ev.valid             = true;
            ev.bullish           = true;
            // CHOCH only when structure was against the break. A bullish break
            // while TRANSITIONAL-after-bullish-CHOCH is the confirming BOS.
            ev.is_choch          = (m_bias == BIAS_BEARISH ||
                                    (m_bias == BIAS_TRANSITIONAL && !m_transition_bullish));
            ev.broken_level      = m_ref_high.price;
            ev.break_time        = r[0].time;
            ev.confirm_time      = (datetime)SeriesInfoInteger(m_symbol, m_tf, SERIES_LASTBAR_DATE);
            ev.break_close       = r[0].close;
            ev.displacement_body = body;
            m_last_event = ev;
            m_swings.MarkBroken(m_ref_high.time, true, ev.confirm_time);
            if(ev.is_choch) { m_bias = BIAS_TRANSITIONAL; m_transition_bullish = true; }
            else              m_bias = BIAS_BULLISH;
            if(m_log != NULL)
               m_log.LogOnce(LOG_DEBUG, "SE|" + (string)ev.confirm_time + "|BU",
                  StringFormat("%s %s bullish %s of %.5f (close %.5f)",
                     m_symbol, EnumToString(m_tf), ev.is_choch ? "CHOCH" : "BOS",
                     ev.broken_level, ev.break_close));
            return;
           }
        }
      else if(m_has_ref_high && r[0].high > m_ref_high.price + buffer)
         m_swings.MarkSwept(m_ref_high.time, true, r[0].time); // wick-only = sweep, not break

      //--- bearish break of reference low?
      if(m_has_ref_low &&
         IsBearishBreak(r[0].close, r[0].low, m_ref_low.price, buffer, m_break_mode))
        {
         if(!(m_require_displacement && body < disp_min))
           {
            StructureEvent ev;
            ev.valid             = true;
            ev.bullish           = false;
            ev.is_choch          = (m_bias == BIAS_BULLISH ||
                                    (m_bias == BIAS_TRANSITIONAL && m_transition_bullish));
            ev.broken_level      = m_ref_low.price;
            ev.break_time        = r[0].time;
            ev.confirm_time      = (datetime)SeriesInfoInteger(m_symbol, m_tf, SERIES_LASTBAR_DATE);
            ev.break_close       = r[0].close;
            ev.displacement_body = body;
            m_last_event = ev;
            m_swings.MarkBroken(m_ref_low.time, false, ev.confirm_time);
            if(ev.is_choch) { m_bias = BIAS_TRANSITIONAL; m_transition_bullish = false; }
            else              m_bias = BIAS_BEARISH;
            if(m_log != NULL)
               m_log.LogOnce(LOG_DEBUG, "SE|" + (string)ev.confirm_time + "|BE",
                  StringFormat("%s %s bearish %s of %.5f (close %.5f)",
                     m_symbol, EnumToString(m_tf), ev.is_choch ? "CHOCH" : "BOS",
                     ev.broken_level, ev.break_close));
            return;
           }
        }
      else if(m_has_ref_low && r[0].low < m_ref_low.price - buffer)
         m_swings.MarkSwept(m_ref_low.time, false, r[0].time);
     }
  };

#endif // ALCHEMIST_STRUCTURE_MQH
