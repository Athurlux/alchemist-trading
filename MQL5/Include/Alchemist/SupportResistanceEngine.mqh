//+------------------------------------------------------------------+
//| SupportResistanceEngine.mqh - deterministic intraday S/R (V2)    |
//|                                                                  |
//| No subjective lines, no round-number guesses: a zone is a        |
//| CLUSTER of confirmed swing pivots (SwingDetector semantics) of   |
//| the same type whose prices lie within a configurable tolerance.  |
//| A cluster needs >= SRMinimumTouches pivots. Zones age out, are   |
//| invalidated by a confirmed close through them (+buffer), and an  |
//| invalidated anchor can never rebuild the same zone.              |
//+------------------------------------------------------------------+
#ifndef ALCHEMIST_SRENGINE_MQH
#define ALCHEMIST_SRENGINE_MQH

#include <Alchemist/SwingDetector.mqh>

struct SRZone
  {
   bool              valid;
   bool              is_support;      // support = cluster of swing lows
   double            high;
   double            low;
   datetime          anchor_time;     // newest pivot in the cluster (identity)
   datetime          newest_touch;    // time of the newest pivot
   int               touches;         // pivots in the cluster
   bool              invalidated;
  };

class CSupportResistanceEngine
  {
private:
   string            m_symbol;
   ENUM_TIMEFRAMES   m_tf;
   CSwingDetector   *m_swings;
   CMarketDataService *m_md;
   CLogger          *m_log;

   bool              m_use;
   int               m_min_touches;
   double            m_tol_points;
   double            m_tol_atr;
   int               m_atr_period;
   int               m_max_age_bars;
   bool              m_invalidate_on_close_through;
   double            m_invalidation_buffer_points;

   SRZone            m_zones[];          // bounded (see MaxZones)
   datetime          m_dead_anchors[];   // invalidated anchors never rebuild
   int               m_dead_count;
   datetime          m_last_bar;

   static int        MaxZones(void)       { return 12; }
   static int        MaxDeadAnchors(void) { return 64; }

   bool              IsDeadAnchor(const datetime anchor) const
     {
      for(int i = 0; i < ArraySize(m_dead_anchors); ++i)
         if(m_dead_anchors[i] == anchor) return true;
      return false;
     }

   void              MarkDead(const datetime anchor)
     {
      if(IsDeadAnchor(anchor)) return;
      const int n = ArraySize(m_dead_anchors);
      if(n < MaxDeadAnchors())
        {
         ArrayResize(m_dead_anchors, n + 1);
         m_dead_anchors[n] = anchor;
        }
      else
        {
         // ring: overwrite oldest slot
         m_dead_anchors[m_dead_count % MaxDeadAnchors()] = anchor;
        }
      m_dead_count++;
     }

   double            Tolerance(void)
     {
      double atr = 0.0;
      if(m_tol_atr > 0.0 && m_md != NULL)
         atr = m_md.GetATR(m_symbol, m_tf, m_atr_period, 1);
      const double pt = SymbolInfoDouble(m_symbol, SYMBOL_POINT);
      return MathMax(m_tol_points * pt, m_tol_atr * atr);
     }

public:
                     CSupportResistanceEngine(void) : m_swings(NULL), m_md(NULL), m_log(NULL),
                                                      m_use(false), m_min_touches(2),
                                                      m_tol_points(50), m_tol_atr(0.3),
                                                      m_atr_period(14), m_max_age_bars(200),
                                                      m_invalidate_on_close_through(true),
                                                      m_invalidation_buffer_points(10),
                                                      m_dead_count(0), m_last_bar(0) {}

   void              Configure(const string symbol, const ENUM_TIMEFRAMES tf,
                               CSwingDetector *swings, CMarketDataService *md, CLogger *log,
                               const bool use, const int min_touches,
                               const double tol_points, const double tol_atr,
                               const int atr_period, const int max_age_bars,
                               const bool invalidate_on_close_through,
                               const double invalidation_buffer_points)
     {
      m_symbol      = symbol;
      m_tf          = tf;
      m_swings      = swings;
      m_md          = md;
      m_log         = log;
      m_use         = use;
      m_min_touches = MathMax(2, min_touches);
      m_tol_points  = tol_points;
      m_tol_atr     = tol_atr;
      m_atr_period  = atr_period;
      m_max_age_bars= MathMax(10, max_age_bars);
      m_invalidate_on_close_through = invalidate_on_close_through;
      m_invalidation_buffer_points  = invalidation_buffer_points;
     }

   bool              Enabled(void) const { return m_use; }
   ENUM_TIMEFRAMES   Timeframe(void) const { return m_tf; }
   int               Count(void) const { return ArraySize(m_zones); }
   bool              Get(const int i, SRZone &out) const
     {
      if(i < 0 || i >= ArraySize(m_zones)) return false;
      out = m_zones[i];
      return true;
     }

   //--- Pure clustering (testable). pivots ordered newest-first. ----
   // Builds the cluster containing pivot `seed`: all pivots within
   // `tolerance` of the seed price. Returns the touch count; outputs
   // zone bounds padded by tolerance/2 and the newest pivot time.
   static int        BuildCluster(const double &prices[], const datetime &times[],
                                  const int total, const int seed, const double tolerance,
                                  double &zone_high, double &zone_low,
                                  datetime &anchor_time, datetime &newest_time)
     {
      if(seed < 0 || seed >= total || tolerance <= 0.0) return 0;
      const double ref = prices[seed];
      double hi = ref, lo = ref;
      datetime newest = times[seed];
      int touches = 0;
      for(int i = 0; i < total; ++i)
        {
         if(MathAbs(prices[i] - ref) > tolerance) continue;
         ++touches;
         if(prices[i] > hi) hi = prices[i];
         if(prices[i] < lo) lo = prices[i];
         if(times[i] > newest) newest = times[i];
        }
      zone_high   = hi + tolerance / 2.0;
      zone_low    = lo - tolerance / 2.0;
      anchor_time = times[seed];
      newest_time = newest;
      return touches;
     }

   // Rebuild zones from confirmed swings. Call once per new m_tf bar.
   void              Update(void)
     {
      if(!m_use || m_swings == NULL || m_md == NULL) return;
      MqlRates r[];
      if(m_md.GetClosedRates(m_symbol, m_tf, 1, r) < 1) return;
      if(r[0].time == m_last_bar) return;
      m_last_bar = r[0].time;

      //--- close-through invalidation of existing zones (persisted
      //    via the dead-anchor list before the rebuild wipes them)
      if(m_invalidate_on_close_through)
        {
         const double buf = m_invalidation_buffer_points *
                            SymbolInfoDouble(m_symbol, SYMBOL_POINT);
         for(int i = 0; i < ArraySize(m_zones); ++i)
           {
            if(!m_zones[i].valid) continue;
            const bool through = m_zones[i].is_support
                                 ? (r[0].close < m_zones[i].low  - buf)
                                 : (r[0].close > m_zones[i].high + buf);
            if(through)
              {
               MarkDead(m_zones[i].anchor_time);
               if(m_log != NULL)
                  m_log.LogOnce(LOG_DEBUG, "SR|DEAD|" + (string)(long)m_zones[i].anchor_time,
                     StringFormat("S/R zone [%.5f..%.5f] invalidated by close-through",
                                  m_zones[i].low, m_zones[i].high));
              }
           }
        }

      ArrayResize(m_zones, 0);
      const double tol = Tolerance();
      if(tol <= 0.0) return;
      const datetime oldest_allowed =
         r[0].time - (datetime)((long)m_max_age_bars * PeriodSeconds(m_tf));

      //--- gather confirmed external pivots per side (bounded scan)
      for(int side = 0; side < 2; ++side)
        {
         const bool want_high = (side == 0);    // resistance from highs
         double   prices[];
         datetime times[];
         SwingPoint sp;
         int total = 0;
         for(int n = 0; n < 30; ++n)
           {
            if(!m_swings.GetByType(want_high, n, sp)) break;
            if(sp.internal) continue;
            ArrayResize(prices, total + 1);
            ArrayResize(times,  total + 1);
            prices[total] = sp.price;
            times[total]  = sp.time;
            ++total;
           }
         //--- cluster newest-first; each pivot joins one zone at most
         bool used[];
         ArrayResize(used, total);
         for(int i = 0; i < total; ++i) used[i] = false;
         for(int seed = 0; seed < total; ++seed)
           {
            if(used[seed]) continue;
            double zh = 0, zl = 0;
            datetime anchor = 0, newest = 0;
            const int touches = BuildCluster(prices, times, total, seed, tol,
                                             zh, zl, anchor, newest);
            // consume all members of this cluster
            for(int i = 0; i < total; ++i)
               if(MathAbs(prices[i] - prices[seed]) <= tol) used[i] = true;
            if(touches < m_min_touches) continue;
            if(newest < oldest_allowed) continue;       // stale cluster
            if(IsDeadAnchor(anchor)) continue;          // no resurrection
            const int nz = ArraySize(m_zones);
            if(nz >= MaxZones()) break;
            ArrayResize(m_zones, nz + 1);
            m_zones[nz].valid        = true;
            m_zones[nz].is_support   = !want_high;
            m_zones[nz].high         = zh;
            m_zones[nz].low          = zl;
            m_zones[nz].anchor_time  = anchor;
            m_zones[nz].newest_touch = newest;
            m_zones[nz].touches      = touches;
            m_zones[nz].invalidated  = false;
           }
        }
     }
  };

#endif // ALCHEMIST_SRENGINE_MQH
