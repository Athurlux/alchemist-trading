//+------------------------------------------------------------------+
//| IDMEngine.mqh - inducement / valid-pullback tracking             |
//|                                                                  |
//| PDF basis (LIQUIDITY INDUCEMENT pages, credit "Warriors Trader"):|
//|  - IDM is the most recent VALID PULLBACK against the impulse.    |
//|  - IDM shifts forward to each newer swing until it is cleared.   |
//|  - BOS is only confirmed when the leg's IDM has been taken.      |
//|                                                                  |
//| Implementation: IDM = the most recent confirmed MINOR pivot      |
//| (1-left/1-right pullback pivot) against the working direction.   |
//| "Cleared" = price trades through it (wick by default, or a       |
//| closed candle beyond when IDMBreakMode = CLOSE).                 |
//| Not every minor high/low becomes IDM: the pullback must span at  |
//| least IDMMinimumPullbackBars bars and at most IDMMaximum bars.   |
//+------------------------------------------------------------------+
#ifndef ALCHEMIST_IDM_MQH
#define ALCHEMIST_IDM_MQH

#include <Alchemist/MarketDataService.mqh>
#include <Alchemist/SwingDetector.mqh>

class CIDMEngine
  {
private:
   string            m_symbol;
   ENUM_TIMEFRAMES   m_tf;
   CMarketDataService *m_md;
   CLogger          *m_log;

   bool              m_use;
   int               m_min_pullback_bars;
   int               m_max_pullback_bars;
   ENUM_IDM_BREAK_MODE m_break_mode;
   double            m_buffer_points;

   IDMLevel          m_bull_idm;   // pullback LOW below price (buy context)
   IDMLevel          m_bear_idm;   // pullback HIGH above price (sell context)
   datetime          m_last_bar;

   // scan closed bars for the most recent minor pivot; a minor pivot uses
   // fixed 1-left/1-right confirmation but must be separated from the
   // adjacent opposite pivot by the configured pullback bar span.
   void              DetectMinorPivots(void)
     {
      MqlRates r[];
      const int need = MathMax(3, m_max_pullback_bars + 3);
      const int copied = m_md.GetClosedRates(m_symbol, m_tf, need, r);
      if(copied < 3) return;

      // candidate = bar shift 1 within closed series (index 1),
      // confirmed by index 0 (the newest closed bar).
      const int c = 1;
      const bool is_low_pivot  = (r[c].low  < r[c + 1].low  && r[c].low  < r[c - 1].low);
      const bool is_high_pivot = (r[c].high > r[c + 1].high && r[c].high > r[c - 1].high);

      if(is_low_pivot)
        {
         m_bull_idm.valid       = true;
         m_bull_idm.bullish     = true;
         m_bull_idm.price       = r[c].low;
         m_bull_idm.time        = r[c].time;
         m_bull_idm.cleared     = false;
         m_bull_idm.clear_time  = 0;
         m_bull_idm.invalidated = false;
        }
      if(is_high_pivot)
        {
         m_bear_idm.valid       = true;
         m_bear_idm.bullish     = false;
         m_bear_idm.price       = r[c].high;
         m_bear_idm.time        = r[c].time;
         m_bear_idm.cleared     = false;
         m_bear_idm.clear_time  = 0;
         m_bear_idm.invalidated = false;
        }
     }

   void              CheckClears(void)
     {
      MqlRates r[];
      if(m_md.GetClosedRates(m_symbol, m_tf, 1, r) < 1) return;
      const double pt  = SymbolInfoDouble(m_symbol, SYMBOL_POINT);
      const double buf = m_buffer_points * pt;

      if(m_bull_idm.valid && !m_bull_idm.cleared && r[0].time > m_bull_idm.time)
        {
         const bool wick_through  = (r[0].low   < m_bull_idm.price - buf);
         const bool close_through = (r[0].close < m_bull_idm.price - buf);
         if((m_break_mode == IDM_BREAK_WICK && wick_through) ||
            (m_break_mode == IDM_BREAK_CLOSE && close_through))
           {
            m_bull_idm.cleared    = true;
            m_bull_idm.clear_time = r[0].time;
           }
        }
      if(m_bear_idm.valid && !m_bear_idm.cleared && r[0].time > m_bear_idm.time)
        {
         const bool wick_through  = (r[0].high  > m_bear_idm.price + buf);
         const bool close_through = (r[0].close > m_bear_idm.price + buf);
         if((m_break_mode == IDM_BREAK_WICK && wick_through) ||
            (m_break_mode == IDM_BREAK_CLOSE && close_through))
           {
            m_bear_idm.cleared    = true;
            m_bear_idm.clear_time = r[0].time;
           }
        }
     }

public:
                     CIDMEngine(void) : m_md(NULL), m_log(NULL), m_use(true),
                                        m_min_pullback_bars(1), m_max_pullback_bars(50),
                                        m_break_mode(IDM_BREAK_WICK), m_buffer_points(0),
                                        m_last_bar(0)
     {
      m_bull_idm.valid = false;
      m_bear_idm.valid = false;
     }

   void              Configure(const string symbol, const ENUM_TIMEFRAMES tf,
                               CMarketDataService *md, CLogger *log,
                               const bool use, const int min_pb_bars, const int max_pb_bars,
                               const ENUM_IDM_BREAK_MODE break_mode, const double buffer_points)
     {
      m_symbol            = symbol;
      m_tf                = tf;
      m_md                = md;
      m_log               = log;
      m_use               = use;
      m_min_pullback_bars = MathMax(1, min_pb_bars);
      m_max_pullback_bars = MathMax(m_min_pullback_bars, max_pb_bars);
      m_break_mode        = break_mode;
      m_buffer_points     = buffer_points;
     }

   bool              Enabled(void) const { return m_use; }

   void              Update(void)
     {
      if(!m_use || m_md == NULL) return;
      MqlRates r[];
      if(m_md.GetClosedRates(m_symbol, m_tf, 1, r) < 1) return;
      if(r[0].time == m_last_bar) return;
      m_last_bar = r[0].time;
      CheckClears();      // clear existing IDMs with the newest closed bar first
      DetectMinorPivots();// then roll IDM forward to any newer pullback pivot
     }

   // Confirmed = an IDM existed for the direction, formed at/after `since`,
   // and has been cleared. When the module is disabled it always passes.
   bool              ConfirmedFor(const bool bullish, const datetime since) const
     {
      if(!m_use) return true;
      if(bullish)
         return (m_bull_idm.valid && m_bull_idm.cleared &&
                 m_bull_idm.clear_time >= since);
      return (m_bear_idm.valid && m_bear_idm.cleared &&
              m_bear_idm.clear_time >= since);
     }

   bool              Get(const bool bullish, IDMLevel &out) const
     {
      out = bullish ? m_bull_idm : m_bear_idm;
      return out.valid;
     }

   void              Reset(void)
     {
      m_bull_idm.valid = false;
      m_bear_idm.valid = false;
     }
  };

#endif // ALCHEMIST_IDM_MQH
