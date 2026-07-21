//+------------------------------------------------------------------+
//| SwingDetector.mqh - confirmed pivot detection (non-repainting)   |
//|                                                                  |
//| A pivot at bar C is confirmed only after `right` bars to its     |
//| right have CLOSED. Confirmation time is recorded so downstream   |
//| logic can never act on a pivot before it was actually knowable.  |
//+------------------------------------------------------------------+
#ifndef ALCHEMIST_SWING_MQH
#define ALCHEMIST_SWING_MQH

#include <Alchemist/AlchemistTypes.mqh>
#include <Alchemist/MarketDataService.mqh>

class CSwingDetector
  {
private:
   string            m_symbol;
   ENUM_TIMEFRAMES   m_tf;
   int               m_left;
   int               m_right;
   double            m_min_dist_points;   // external-swing filter (points)
   double            m_min_dist_atr;      // external-swing filter (ATR multiple)
   int               m_atr_period;
   int               m_lookback;          // bars scanned on warmup
   int               m_max_swings;        // bounded storage
   CMarketDataService *m_md;
   CLogger          *m_log;
   datetime          m_last_scanned_bar;  // open time of newest closed bar processed

   SwingPoint        m_swings[];          // chronological, newest last

   void              Push(const SwingPoint &sp)
     {
      const int n = ArraySize(m_swings);
      ArrayResize(m_swings, n + 1);
      m_swings[n] = sp;
      if(ArraySize(m_swings) > m_max_swings)
        {
         const int excess = ArraySize(m_swings) - m_max_swings;
         for(int i = 0; i < ArraySize(m_swings) - excess; ++i)
            m_swings[i] = m_swings[i + excess];
         ArrayResize(m_swings, m_max_swings);
        }
     }

   // External filter: distance from the most recent confirmed swing of the
   // OPPOSITE type must exceed the configured minimum.
   bool              PassesExternalFilter(const bool is_high, const double price)
     {
      double atr = 0.0;
      if(m_min_dist_atr > 0.0 && m_md != NULL)
         atr = m_md.GetATR(m_symbol, m_tf, m_atr_period, 1);
      const double pt = SymbolInfoDouble(m_symbol, SYMBOL_POINT);
      const double min_dist = MathMax(m_min_dist_points * pt, m_min_dist_atr * atr);
      if(min_dist <= 0.0) return true;
      for(int i = ArraySize(m_swings) - 1; i >= 0; --i)
        {
         if(m_swings[i].is_high == is_high) continue;
         return (MathAbs(price - m_swings[i].price) >= min_dist);
        }
      return true; // no opposite swing yet
     }

public:
                     CSwingDetector(void) : m_symbol(""), m_tf(PERIOD_CURRENT),
                                            m_left(3), m_right(3),
                                            m_min_dist_points(0), m_min_dist_atr(0),
                                            m_atr_period(14), m_lookback(500),
                                            m_max_swings(400), m_md(NULL), m_log(NULL),
                                            m_last_scanned_bar(0) {}

   void              Configure(const string symbol, const ENUM_TIMEFRAMES tf,
                               const int left, const int right,
                               const double min_dist_points, const double min_dist_atr,
                               const int atr_period, const int lookback,
                               CMarketDataService *md, CLogger *log)
     {
      m_symbol          = symbol;
      m_tf              = tf;
      m_left            = MathMax(1, left);
      m_right           = MathMax(1, right);
      m_min_dist_points = min_dist_points;
      m_min_dist_atr    = min_dist_atr;
      m_atr_period      = atr_period;
      m_lookback        = MathMax(m_left + m_right + 10, lookback);
      m_md              = md;
      m_log             = log;
     }

   string            Symbol(void)    const { return m_symbol; }
   ENUM_TIMEFRAMES   Timeframe(void) const { return m_tf; }
   int               Count(void)     const { return ArraySize(m_swings); }

   // idx_from_newest: 0 = most recent confirmed swing (of either type)
   bool              Get(const int idx_from_newest, SwingPoint &out) const
     {
      const int n = ArraySize(m_swings);
      const int i = n - 1 - idx_from_newest;
      if(i < 0 || i >= n) return false;
      out = m_swings[i];
      return true;
     }

   // nth most recent swing of one type (0-based). Returns false if absent.
   bool              GetByType(const bool is_high, const int nth, SwingPoint &out) const
     {
      int seen = 0;
      for(int i = ArraySize(m_swings) - 1; i >= 0; --i)
        {
         if(m_swings[i].is_high != is_high) continue;
         if(seen == nth) { out = m_swings[i]; return true; }
         ++seen;
        }
      return false;
     }

   // Direct mutable access for engines that mark swept/broken flags.
   bool              MarkSwept(const datetime pivot_time, const bool is_high, const datetime when)
     {
      for(int i = ArraySize(m_swings) - 1; i >= 0; --i)
         if(m_swings[i].time == pivot_time && m_swings[i].is_high == is_high)
           {
            if(!m_swings[i].swept) { m_swings[i].swept = true; m_swings[i].swept_time = when; }
            return true;
           }
      return false;
     }
   bool              MarkBroken(const datetime pivot_time, const bool is_high, const datetime when)
     {
      for(int i = ArraySize(m_swings) - 1; i >= 0; --i)
         if(m_swings[i].time == pivot_time && m_swings[i].is_high == is_high)
           {
            if(!m_swings[i].broken) { m_swings[i].broken = true; m_swings[i].broken_time = when; }
            return true;
           }
      return false;
     }

   //--- Pure detection on arrays (series order: index 0 = newest).
   //    Used both by Update() and by the deterministic test scripts.
   //    Checks whether the bar at `candidate_shift` is a pivot.
   static bool       IsPivotHigh(const double &highs[], const int candidate_shift,
                                 const int left, const int right, const int total)
     {
      if(candidate_shift - right < 0 || candidate_shift + left >= total) return false;
      const double h = highs[candidate_shift];
      for(int i = 1; i <= left; ++i)             // ties on the left allowed
         if(highs[candidate_shift + i] > h) return false;
      for(int i = 1; i <= right; ++i)            // strictly higher than the right side
         if(highs[candidate_shift - i] >= h) return false;
      return true;
     }
   static bool       IsPivotLow(const double &lows[], const int candidate_shift,
                                const int left, const int right, const int total)
     {
      if(candidate_shift - right < 0 || candidate_shift + left >= total) return false;
      const double l = lows[candidate_shift];
      for(int i = 1; i <= left; ++i)
         if(lows[candidate_shift + i] < l) return false;
      for(int i = 1; i <= right; ++i)
         if(lows[candidate_shift - i] <= l) return false;
      return true;
     }

   // Process newly closed bars. Call once per new bar of m_tf.
   // On warmup it scans the lookback window; historical pivots receive the
   // confirmation time they WOULD have had (open time of the bar that closed
   // `right` bars after the pivot) - never earlier.
   void              Update(void)
     {
      MqlRates rates[];
      const int need = MathMin(m_lookback, Bars(m_symbol, m_tf) - 1);
      if(need < m_left + m_right + 2) return;
      if(m_md == NULL) return;
      const int copied = m_md.GetClosedRates(m_symbol, m_tf, need, rates);
      if(copied < m_left + m_right + 2) return;

      // Determine which candidate shifts are newly confirmable.
      // rates[] is series: rates[0] = newest closed bar.
      // A pivot at shift c is confirmed by the close of shift c-right ... c-1;
      // the newest confirmable candidate is c = right (its right bars are 0..right-1).
      const int from_c = copied - m_left - 1;       // oldest candidate
      const int to_c = m_right;                     // newest candidate

      double highs[], lows[];
      ArrayResize(highs, copied);
      ArrayResize(lows,  copied);
      for(int i = 0; i < copied; ++i) { highs[i] = rates[i].high; lows[i] = rates[i].low; }

      for(int c = from_c; c >= to_c; --c)
        {
         if(m_last_scanned_bar > 0 && rates[c - m_right].time <= m_last_scanned_bar)
            continue; // confirmation bar already processed earlier

         if(IsPivotHigh(highs, c, m_left, m_right, copied))
           {
            SwingPoint sp;
            sp.is_high      = true;
            sp.price        = rates[c].high;
            sp.time         = rates[c].time;
            sp.confirm_time = rates[c - m_right].time; // bar whose close confirmed it
            sp.tf           = m_tf;
            sp.internal     = !PassesExternalFilter(true, rates[c].high);
            sp.swept        = false; sp.swept_time = 0;
            sp.broken       = false; sp.broken_time = 0;
            Push(sp);
           }
         if(IsPivotLow(lows, c, m_left, m_right, copied))
           {
            SwingPoint sp;
            sp.is_high      = false;
            sp.price        = rates[c].low;
            sp.time         = rates[c].time;
            sp.confirm_time = rates[c - m_right].time;
            sp.tf           = m_tf;
            sp.internal     = !PassesExternalFilter(false, rates[c].low);
            sp.swept        = false; sp.swept_time = 0;
            sp.broken       = false; sp.broken_time = 0;
            Push(sp);
           }
        }
      m_last_scanned_bar = rates[0].time;
     }
  };

#endif // ALCHEMIST_SWING_MQH
