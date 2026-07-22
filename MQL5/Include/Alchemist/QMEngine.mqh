//+------------------------------------------------------------------+
//| QMEngine.mqh - Quasimodo (QM) detection (V2)                     |
//|                                                                  |
//| [SUPPLEMENTARY V2 RULE] The source PDF shows Quasimodo reversal  |
//| pages but never states a deterministic rule (Ambiguity register  |
//| #15). The definition below is therefore an explicitly documented |
//| V2 supplementary rule, NOT a claim about the original source.    |
//|                                                                  |
//| Bearish QM (bullish is the exact inverse):                       |
//|  1. confirmed swing low  L1                                      |
//|  2. confirmed swing high H1 with H1.time > L1.time               |
//|  3. later confirmed higher high H2: H2.time > H1.time,           |
//|     H2.price > H1.price                                          |
//|  4. a CLOSED candle after H2 closes below L1 - buffer            |
//|  5. return zone = H1 ("left shoulder") +/- tolerance             |
//|  6. armed only after the break close is confirmed; SL beyond H2. |
//| Confirmed pivots only (SwingDetector semantics) - future pivots  |
//| are never used before their right-side confirmation.             |
//+------------------------------------------------------------------+
#ifndef ALCHEMIST_QMENGINE_MQH
#define ALCHEMIST_QMENGINE_MQH

#include <Alchemist/SwingDetector.mqh>

struct QMPattern
  {
   bool              valid;
   bool              bullish;         // bullish QM = buy at the left-shoulder low
   double            shoulder_price;  // H1 (bearish) / L1-equivalent low (bullish)
   datetime          shoulder_time;
   double            broken_level;    // L1 (bearish) / prior swing high (bullish)
   double            extreme_price;   // H2 (bearish) / lower low (bullish): SL anchor
   datetime          break_time;      // open time of the closed breaking bar
   double            zone_high;
   double            zone_low;
  };

class CQMEngine
  {
private:
   string            m_symbol;
   ENUM_TIMEFRAMES   m_tf;
   CSwingDetector   *m_swings;
   CMarketDataService *m_md;
   CLogger          *m_log;

   bool              m_use;
   double            m_zone_tol_points;
   double            m_zone_tol_atr;
   int               m_atr_period;
   int               m_max_age_bars;
   double            m_break_buffer_points;

   QMPattern         m_bear;
   QMPattern         m_bull;
   datetime          m_last_bear_break;   // emitted-once guards
   datetime          m_last_bull_break;
   datetime          m_last_bar;

   double            ZoneTolerance(void)
     {
      double atr = 0.0;
      if(m_zone_tol_atr > 0.0 && m_md != NULL)
         atr = m_md.GetATR(m_symbol, m_tf, m_atr_period, 1);
      const double pt = SymbolInfoDouble(m_symbol, SYMBOL_POINT);
      return MathMax(m_zone_tol_points * pt, m_zone_tol_atr * atr);
     }

public:
                     CQMEngine(void) : m_swings(NULL), m_md(NULL), m_log(NULL),
                                       m_use(false), m_zone_tol_points(30),
                                       m_zone_tol_atr(0.2), m_atr_period(14),
                                       m_max_age_bars(120), m_break_buffer_points(0),
                                       m_last_bear_break(0), m_last_bull_break(0),
                                       m_last_bar(0)
     {
      m_bear.valid = false;
      m_bull.valid = false;
     }

   void              Configure(const string symbol, const ENUM_TIMEFRAMES tf,
                               CSwingDetector *swings, CMarketDataService *md, CLogger *log,
                               const bool use, const double zone_tol_points,
                               const double zone_tol_atr, const int atr_period,
                               const int max_age_bars, const double break_buffer_points)
     {
      m_symbol       = symbol;
      m_tf           = tf;
      m_swings       = swings;
      m_md           = md;
      m_log          = log;
      m_use          = use;
      m_zone_tol_points = zone_tol_points;
      m_zone_tol_atr = zone_tol_atr;
      m_atr_period   = atr_period;
      m_max_age_bars = MathMax(10, max_age_bars);
      m_break_buffer_points = break_buffer_points;
     }

   bool              Enabled(void) const { return m_use; }
   ENUM_TIMEFRAMES   Timeframe(void) const { return m_tf; }

   // Fresh (not yet consumed by a caller) pattern in one direction.
   bool              Get(const bool bullish, QMPattern &out) const
     {
      out = bullish ? m_bull : m_bear;
      return out.valid;
     }
   void              Consume(const bool bullish)
     {
      if(bullish) m_bull.valid = false;
      else        m_bear.valid = false;
     }

   //--- Pure detection (testable). Pivot arrays are ordered ---------
   //--- newest-first (SwingDetector::GetByType order). --------------
   // Bearish: newest high H2, an older lower high H1 before it, a low
   // L1 before H1, and `close` (of the newest closed bar) < L1 - buffer.
   static bool       DetectBearish(const double &high_p[], const datetime &high_t[], const int nh,
                                   const double &low_p[],  const datetime &low_t[],  const int nl,
                                   const double close_, const double buffer,
                                   double &shoulder_price, datetime &shoulder_time,
                                   double &broken_level, double &extreme_price)
     {
      if(nh < 2 || nl < 1) return false;
      for(int i2 = 0; i2 < nh - 1; ++i2)                    // H2 candidates, newest first
        {
         for(int i1 = i2 + 1; i1 < nh; ++i1)                // H1 older than H2
           {
            if(high_t[i1] >= high_t[i2]) continue;
            if(high_p[i2] <= high_p[i1]) continue;          // H2 must be the higher high
            for(int j = 0; j < nl; ++j)                     // L1 older than H1
              {
               if(low_t[j] >= high_t[i1]) continue;
               if(close_ < low_p[j] - buffer)               // confirmed close below L1
                 {
                  shoulder_price = high_p[i1];
                  shoulder_time  = high_t[i1];
                  broken_level   = low_p[j];
                  extreme_price  = high_p[i2];
                  return true;
                 }
               break;   // only the most recent low before H1 qualifies as L1
              }
            break;      // only the most recent lower high before H2 qualifies as H1
           }
         break;         // only the most recent high qualifies as H2
        }
      return false;
     }

   // Bullish: newest low L2 (lower low), older higher low L1 before it,
   // high H1 before L1, and close > H1 + buffer.
   static bool       DetectBullish(const double &high_p[], const datetime &high_t[], const int nh,
                                   const double &low_p[],  const datetime &low_t[],  const int nl,
                                   const double close_, const double buffer,
                                   double &shoulder_price, datetime &shoulder_time,
                                   double &broken_level, double &extreme_price)
     {
      if(nl < 2 || nh < 1) return false;
      for(int i2 = 0; i2 < nl - 1; ++i2)                    // L2 = newest low
        {
         for(int i1 = i2 + 1; i1 < nl; ++i1)                // L1 older than L2
           {
            if(low_t[i1] >= low_t[i2]) continue;
            if(low_p[i2] >= low_p[i1]) continue;            // L2 must be the lower low
            for(int j = 0; j < nh; ++j)                     // H1 older than L1
              {
               if(high_t[j] >= low_t[i1]) continue;
               if(close_ > high_p[j] + buffer)              // confirmed close above H1
                 {
                  shoulder_price = low_p[i1];
                  shoulder_time  = low_t[i1];
                  broken_level   = high_p[j];
                  extreme_price  = low_p[i2];
                  return true;
                 }
               break;
              }
            break;
           }
         break;
        }
      return false;
     }

   // Call once per new m_tf bar (after m_swings.Update()).
   void              Update(void)
     {
      if(!m_use || m_swings == NULL || m_md == NULL) return;
      MqlRates r[];
      if(m_md.GetClosedRates(m_symbol, m_tf, 1, r) < 1) return;
      if(r[0].time == m_last_bar) return;
      m_last_bar = r[0].time;

      //--- collect confirmed pivots (bounded)
      double   hp[], lp[];
      datetime ht[], lt[];
      SwingPoint sp;
      int nh = 0, nl = 0;
      for(int n = 0; n < 8; ++n)
        {
         if(!m_swings.GetByType(true, n, sp)) break;
         ArrayResize(hp, nh + 1); ArrayResize(ht, nh + 1);
         hp[nh] = sp.price; ht[nh] = sp.time; ++nh;
        }
      for(int n = 0; n < 8; ++n)
        {
         if(!m_swings.GetByType(false, n, sp)) break;
         ArrayResize(lp, nl + 1); ArrayResize(lt, nl + 1);
         lp[nl] = sp.price; lt[nl] = sp.time; ++nl;
        }
      const double buffer = m_break_buffer_points * SymbolInfoDouble(m_symbol, SYMBOL_POINT);
      const double tol    = ZoneTolerance();
      const datetime oldest_allowed =
         r[0].time - (datetime)((long)m_max_age_bars * PeriodSeconds(m_tf));

      double sh_p = 0, bl = 0, ex = 0;
      datetime sh_t = 0;
      //--- bearish QM
      if(DetectBearish(hp, ht, nh, lp, lt, nl, r[0].close, buffer, sh_p, sh_t, bl, ex))
        {
         if(r[0].time != m_last_bear_break && sh_t >= oldest_allowed)
           {
            m_bear.valid          = true;
            m_bear.bullish        = false;
            m_bear.shoulder_price = sh_p;
            m_bear.shoulder_time  = sh_t;
            m_bear.broken_level   = bl;
            m_bear.extreme_price  = ex;
            m_bear.break_time     = r[0].time;
            m_bear.zone_high      = sh_p + tol;
            m_bear.zone_low       = sh_p - tol;
            m_last_bear_break     = r[0].time;
            if(m_log != NULL)
               m_log.LogOnce(LOG_DEBUG, "QM|BE|" + (string)(long)r[0].time,
                  StringFormat("Bearish QM: shoulder %.5f broke %.5f (H2 %.5f)", sh_p, bl, ex));
           }
        }
      //--- bullish QM
      if(DetectBullish(hp, ht, nh, lp, lt, nl, r[0].close, buffer, sh_p, sh_t, bl, ex))
        {
         if(r[0].time != m_last_bull_break && sh_t >= oldest_allowed)
           {
            m_bull.valid          = true;
            m_bull.bullish        = true;
            m_bull.shoulder_price = sh_p;
            m_bull.shoulder_time  = sh_t;
            m_bull.broken_level   = bl;
            m_bull.extreme_price  = ex;
            m_bull.break_time     = r[0].time;
            m_bull.zone_high      = sh_p + tol;
            m_bull.zone_low       = sh_p - tol;
            m_last_bull_break     = r[0].time;
            if(m_log != NULL)
               m_log.LogOnce(LOG_DEBUG, "QM|BU|" + (string)(long)r[0].time,
                  StringFormat("Bullish QM: shoulder %.5f broke %.5f (L2 %.5f)", sh_p, bl, ex));
           }
        }
     }
  };

#endif // ALCHEMIST_QMENGINE_MQH
