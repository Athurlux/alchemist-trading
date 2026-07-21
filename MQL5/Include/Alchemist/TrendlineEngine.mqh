//+------------------------------------------------------------------+
//| TrendlineEngine.mqh - Trendline Key (optional, third-touch rule) |
//|                                                                  |
//| PDF basis (TRENDLINE KEY pages, 6 bullish + 6 bearish variants): |
//| the trendline must have been tested twice; the THIRD touch at a  |
//| KEY point is the entry trigger. This engine anchors lines on two |
//| CONFIRMED pivots (never redrawn with future pivots) and reports  |
//| a third touch with optional rejection confirmation.              |
//+------------------------------------------------------------------+
#ifndef ALCHEMIST_TRENDLINE_MQH
#define ALCHEMIST_TRENDLINE_MQH

#include <Alchemist/SwingDetector.mqh>

struct TrendlineDef
  {
   bool              valid;
   bool              bullish;       // anchored on lows (support line)
   datetime          t1, t2;        // original anchor times (immutable)
   double            p1, p2;
   int               touches;       // confirmed touches incl. anchors
   datetime          third_touch_time;
   bool              third_touch_confirmed;
   bool              broken;
  };

class CTrendlineEngine
  {
private:
   string            m_symbol;
   ENUM_TIMEFRAMES   m_tf;
   CMarketDataService *m_md;
   CSwingDetector   *m_swings;
   CLogger          *m_log;

   bool              m_use;
   double            m_touch_tolerance_points;
   double            m_touch_tolerance_atr;
   int               m_atr_period;
   int               m_min_bars_between;
   int               m_max_bars_between;
   bool              m_require_rejection;
   bool              m_allow_broken;

   TrendlineDef      m_bull_tl;
   TrendlineDef      m_bear_tl;
   datetime          m_last_bar;

   double            ValueAt(const TrendlineDef &tl, const datetime t) const
     {
      if(tl.t2 == tl.t1) return tl.p2;
      const double slope = (tl.p2 - tl.p1) / (double)(tl.t2 - tl.t1);
      return tl.p1 + slope * (double)(t - tl.t1);
     }

   double            Tolerance(void)
     {
      double atr = 0.0;
      if(m_touch_tolerance_atr > 0.0 && m_md != NULL)
         atr = m_md.GetATR(m_symbol, m_tf, m_atr_period, 1);
      const double pt = SymbolInfoDouble(m_symbol, SYMBOL_POINT);
      return MathMax(m_touch_tolerance_points * pt, m_touch_tolerance_atr * atr);
     }

   void              TryBuild(const bool bullish, TrendlineDef &tl)
     {
      if(tl.valid && !tl.broken) return;
      SwingPoint a, b;   // a = newer, b = older
      // bullish TL anchors on confirmed lows, bearish TL on confirmed highs
      const bool want_high = !bullish;
      if(!m_swings.GetByType(want_high, 0, a)) return;
      if(!m_swings.GetByType(want_high, 1, b)) return;
      const long bars_between = (long)(a.time - b.time) / PeriodSeconds(m_tf);
      if(bars_between < m_min_bars_between || bars_between > m_max_bars_between) return;

      tl.valid    = true;
      tl.bullish  = bullish;
      tl.t1 = b.time; tl.p1 = b.price;
      tl.t2 = a.time; tl.p2 = a.price;
      tl.touches  = 2;
      tl.third_touch_time = 0;
      tl.third_touch_confirmed = false;
      tl.broken   = false;
     }

public:
                     CTrendlineEngine(void) : m_md(NULL), m_swings(NULL), m_log(NULL),
                                              m_use(false),
                                              m_touch_tolerance_points(30),
                                              m_touch_tolerance_atr(0.2), m_atr_period(14),
                                              m_min_bars_between(5), m_max_bars_between(200),
                                              m_require_rejection(true), m_allow_broken(false),
                                              m_last_bar(0)
     {
      m_bull_tl.valid = false;
      m_bear_tl.valid = false;
     }

   void              Configure(const string symbol, const ENUM_TIMEFRAMES tf,
                               CMarketDataService *md, CSwingDetector *swings, CLogger *log,
                               const bool use, const double tol_points, const double tol_atr,
                               const int atr_period, const int min_bars, const int max_bars,
                               const bool require_rejection, const bool allow_broken)
     {
      m_symbol = symbol;
      m_tf = tf;
      m_md = md;
      m_swings = swings;
      m_log = log;
      m_use = use;
      m_touch_tolerance_points = tol_points;
      m_touch_tolerance_atr = tol_atr;
      m_atr_period = atr_period;
      m_min_bars_between = min_bars;
      m_max_bars_between = max_bars;
      m_require_rejection = require_rejection;
      m_allow_broken = allow_broken;
     }

   bool              Enabled(void) const { return m_use; }
   bool              Get(const bool bullish, TrendlineDef &out) const
     {
      out = bullish ? m_bull_tl : m_bear_tl;
      return out.valid;
     }

   void              Update(void)
     {
      if(!m_use || m_md == NULL || m_swings == NULL) return;
      MqlRates r[];
      if(m_md.GetClosedRates(m_symbol, m_tf, 1, r) < 1) return;
      if(r[0].time == m_last_bar) return;
      m_last_bar = r[0].time;

      TryBuild(true,  m_bull_tl);
      TryBuild(false, m_bear_tl);
      const double tol = Tolerance();

      //--- bullish TL: third touch = closed bar low within tolerance of line
      if(m_bull_tl.valid && !m_bull_tl.broken)
        {
         const double lv = ValueAt(m_bull_tl, r[0].time);
         if(r[0].close < lv - tol && !m_allow_broken)
            m_bull_tl.broken = true;
         else if(r[0].time > m_bull_tl.t2 && MathAbs(r[0].low - lv) <= tol)
           {
            const bool rejected = (r[0].close > lv); // closed back above the line
            if(!m_require_rejection || rejected)
              {
               m_bull_tl.touches++;
               m_bull_tl.third_touch_time = r[0].time;
               m_bull_tl.third_touch_confirmed = true;
              }
           }
        }
      //--- bearish TL
      if(m_bear_tl.valid && !m_bear_tl.broken)
        {
         const double lv = ValueAt(m_bear_tl, r[0].time);
         if(r[0].close > lv + tol && !m_allow_broken)
            m_bear_tl.broken = true;
         else if(r[0].time > m_bear_tl.t2 && MathAbs(r[0].high - lv) <= tol)
           {
            const bool rejected = (r[0].close < lv);
            if(!m_require_rejection || rejected)
              {
               m_bear_tl.touches++;
               m_bear_tl.third_touch_time = r[0].time;
               m_bear_tl.third_touch_confirmed = true;
              }
           }
        }
     }

   // Gate for the FSM: pass unless enabled and no confirmed third touch
   // at/after `since` in the requested direction.
   bool              Pass(const bool bullish, const datetime since) const
     {
      if(!m_use) return true;
      const TrendlineDef tl = bullish ? m_bull_tl : m_bear_tl;
      return (tl.valid && tl.third_touch_confirmed && tl.third_touch_time >= since);
     }
  };

#endif // ALCHEMIST_TRENDLINE_MQH
