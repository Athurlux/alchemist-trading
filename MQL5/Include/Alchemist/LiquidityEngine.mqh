//+------------------------------------------------------------------+
//| LiquidityEngine.mqh - liquidity pools and sweep detection        |
//|                                                                  |
//| Sweep baseline (docs/STRATEGY_SPECIFICATION.md §Liquidity):      |
//|  Bullish sweep (buy context): a closed bar's LOW breaches a      |
//|  sell-side liquidity level by >= minimum breach, and within      |
//|  SweepReclaimBars a closed bar CLOSES back above the level.      |
//|  The sweep must sit within MaxDistanceFromPOI of the active POI. |
//+------------------------------------------------------------------+
#ifndef ALCHEMIST_LIQUIDITY_MQH
#define ALCHEMIST_LIQUIDITY_MQH

#include <Alchemist/SwingDetector.mqh>
#include <Alchemist/SessionEngine.mqh>

struct LiquidityLevel
  {
   double            price;
   datetime          time;
   bool              is_high;    // buy-side liquidity above / sell-side below
   string            source;     // SWING, EQL, PDH, PDL, PWH, PWL, ASIA_H, ASIA_L
   bool              swept;
   datetime          swept_time;
  };

class CLiquidityEngine
  {
private:
   string            m_symbol;
   ENUM_TIMEFRAMES   m_tf;             // sweep-detection timeframe (entry TF)
   CMarketDataService *m_md;
   CLogger          *m_log;
   CSwingDetector   *m_swings;         // confirmation-TF swings as liquidity
   CSessionEngine   *m_session;        // Asia range provider (optional)

   bool              m_use_swings;
   bool              m_use_equal_levels;
   bool              m_use_daily_levels;
   bool              m_use_weekly_levels;
   bool              m_use_asia;
   double            m_min_breach_points;
   double            m_min_breach_atr;
   int               m_atr_period;
   double            m_max_dist_from_poi_points;
   bool              m_reclaim_required;
   int               m_reclaim_bars;
   double            m_equal_tolerance_points;
   int               m_lookback_bars;

   LiquidityLevel    m_levels[];
   SweepEvent        m_last_sweep;
   datetime          m_last_bar;
   //--- pending (breached, waiting for reclaim)
   bool              m_pending_valid;
   LiquidityLevel    m_pending_level;
   double            m_pending_extreme;
   datetime          m_pending_time;
   int               m_pending_age;
   bool              m_pending_bullish;

   void              AddLevel(const double price, const datetime time,
                              const bool is_high, const string source)
     {
      const int n = ArraySize(m_levels);
      ArrayResize(m_levels, n + 1);
      m_levels[n].price      = price;
      m_levels[n].time       = time;
      m_levels[n].is_high    = is_high;
      m_levels[n].source     = source;
      m_levels[n].swept      = false;
      m_levels[n].swept_time = 0;
     }

   void              RebuildLevels(void)
     {
      ArrayResize(m_levels, 0);
      //--- confirmed swings
      if(m_use_swings && m_swings != NULL)
        {
         SwingPoint sp;
         for(int n = 0; n < 20; ++n)
           {
            if(!m_swings.GetByType(true, n, sp)) break;
            if(!sp.broken && !sp.swept) AddLevel(sp.price, sp.time, true, "SWING");
           }
         for(int n = 0; n < 20; ++n)
           {
            if(!m_swings.GetByType(false, n, sp)) break;
            if(!sp.broken && !sp.swept) AddLevel(sp.price, sp.time, false, "SWING");
           }
        }
      //--- equal highs/lows: two confirmed swings of same type within tolerance
      if(m_use_equal_levels && m_swings != NULL)
        {
         const double tol = m_equal_tolerance_points * SymbolInfoDouble(m_symbol, SYMBOL_POINT);
         SwingPoint a, b;
         for(int n = 0; n + 1 < 20; ++n)
           {
            if(!m_swings.GetByType(true, n, a) || !m_swings.GetByType(true, n + 1, b)) break;
            if(!a.broken && !b.broken && MathAbs(a.price - b.price) <= tol)
               AddLevel(MathMax(a.price, b.price), a.time, true, "EQL");
           }
         for(int n = 0; n + 1 < 20; ++n)
           {
            if(!m_swings.GetByType(false, n, a) || !m_swings.GetByType(false, n + 1, b)) break;
            if(!a.broken && !b.broken && MathAbs(a.price - b.price) <= tol)
               AddLevel(MathMin(a.price, b.price), a.time, false, "EQL");
           }
        }
      //--- previous day / week highs and lows (closed candles only)
      if(m_use_daily_levels)
        {
         const double pdh = iHigh(m_symbol, PERIOD_D1, 1);
         const double pdl = iLow(m_symbol, PERIOD_D1, 1);
         const datetime pdt = iTime(m_symbol, PERIOD_D1, 1);
         if(pdh > 0) AddLevel(pdh, pdt, true, "PDH");
         if(pdl > 0) AddLevel(pdl, pdt, false, "PDL");
        }
      if(m_use_weekly_levels)
        {
         const double pwh = iHigh(m_symbol, PERIOD_W1, 1);
         const double pwl = iLow(m_symbol, PERIOD_W1, 1);
         const datetime pwt = iTime(m_symbol, PERIOD_W1, 1);
         if(pwh > 0) AddLevel(pwh, pwt, true, "PWH");
         if(pwl > 0) AddLevel(pwl, pwt, false, "PWL");
        }
      //--- Asia range
      if(m_use_asia && m_session != NULL && m_session.AsiaRangeComplete())
        {
         AddLevel(m_session.AsiaHigh(), m_session.AsiaRangeDate(), true, "ASIA_H");
         AddLevel(m_session.AsiaLow(),  m_session.AsiaRangeDate(), false, "ASIA_L");
        }
     }

   double            MinBreach(void)
     {
      double atr = 0.0;
      if(m_min_breach_atr > 0.0)
         atr = m_md.GetATR(m_symbol, m_tf, m_atr_period, 1);
      const double pt = SymbolInfoDouble(m_symbol, SYMBOL_POINT);
      return MathMax(m_min_breach_points * pt, m_min_breach_atr * atr);
     }

public:
                     CLiquidityEngine(void) : m_md(NULL), m_log(NULL), m_swings(NULL),
                                              m_session(NULL),
                                              m_use_swings(true), m_use_equal_levels(true),
                                              m_use_daily_levels(true), m_use_weekly_levels(false),
                                              m_use_asia(false),
                                              m_min_breach_points(10), m_min_breach_atr(0),
                                              m_atr_period(14),
                                              m_max_dist_from_poi_points(0),
                                              m_reclaim_required(true), m_reclaim_bars(3),
                                              m_equal_tolerance_points(20),
                                              m_lookback_bars(300),
                                              m_last_bar(0), m_pending_valid(false),
                                              m_pending_extreme(0), m_pending_time(0),
                                              m_pending_age(0), m_pending_bullish(false)
     {
      m_last_sweep.valid = false;
     }

   void              Configure(const string symbol, const ENUM_TIMEFRAMES tf,
                               CMarketDataService *md, CLogger *log,
                               CSwingDetector *swings, CSessionEngine *session,
                               const bool use_swings, const bool use_equal,
                               const bool use_daily, const bool use_weekly, const bool use_asia,
                               const double min_breach_points, const double min_breach_atr,
                               const int atr_period, const double max_dist_from_poi_points,
                               const bool reclaim_required, const int reclaim_bars,
                               const double equal_tolerance_points, const int lookback_bars)
     {
      m_symbol                   = symbol;
      m_tf                       = tf;
      m_md                       = md;
      m_log                      = log;
      m_swings                   = swings;
      m_session                  = session;
      m_use_swings               = use_swings;
      m_use_equal_levels         = use_equal;
      m_use_daily_levels         = use_daily;
      m_use_weekly_levels        = use_weekly;
      m_use_asia                 = use_asia;
      m_min_breach_points        = min_breach_points;
      m_min_breach_atr           = min_breach_atr;
      m_atr_period               = atr_period;
      m_max_dist_from_poi_points = max_dist_from_poi_points;
      m_reclaim_required         = reclaim_required;
      m_reclaim_bars             = MathMax(1, reclaim_bars);
      m_equal_tolerance_points   = equal_tolerance_points;
      m_lookback_bars            = lookback_bars;
     }

   bool              LastSweep(SweepEvent &out) const { out = m_last_sweep; return m_last_sweep.valid; }
   void              ConsumeSweep(void) { m_last_sweep.valid = false; m_pending_valid = false; }
   int               LevelCount(void) const { return ArraySize(m_levels); }
   bool              GetLevel(const int i, LiquidityLevel &out) const
     {
      if(i < 0 || i >= ArraySize(m_levels)) return false;
      out = m_levels[i];
      return true;
     }

   // Nearest un-swept opposing liquidity beyond `from_price` in trade
   // direction - used as a liquidity take-profit target.
   bool              NearestTarget(const bool bullish, const double from_price, double &out) const
     {
      bool found = false;
      double best = 0.0;
      for(int i = 0; i < ArraySize(m_levels); ++i)
        {
         if(m_levels[i].swept) continue;
         if(bullish && m_levels[i].is_high && m_levels[i].price > from_price)
            if(!found || m_levels[i].price < best) { best = m_levels[i].price; found = true; }
         if(!bullish && !m_levels[i].is_high && m_levels[i].price < from_price)
            if(!found || m_levels[i].price > best) { best = m_levels[i].price; found = true; }
        }
      if(found) out = best;
      return found;
     }

   // Detect sweeps relevant to the POI direction. Call once per new entry-TF
   // bar. poi_valid/poi_low/poi_high describe the active POI (0s if none).
   void              Update(const bool poi_valid, const bool poi_bullish,
                           const double poi_low, const double poi_high)
     {
      if(m_md == NULL) return;
      MqlRates r[];
      if(m_md.GetClosedRates(m_symbol, m_tf, 1, r) < 1) return;
      if(r[0].time == m_last_bar) return;
      m_last_bar = r[0].time;

      RebuildLevels();
      if(!poi_valid) { m_pending_valid = false; return; }

      const double breach = MinBreach();
      const double pt = SymbolInfoDouble(m_symbol, SYMBOL_POINT);
      const double max_dist = m_max_dist_from_poi_points * pt;

      //--- resolve pending sweep (waiting for reclaim close)
      if(m_pending_valid)
        {
         m_pending_age++;
         bool reclaimed = false;
         if(m_pending_bullish  && r[0].close > m_pending_level.price) reclaimed = true;
         if(!m_pending_bullish && r[0].close < m_pending_level.price) reclaimed = true;
         // track deeper extreme while pending
         if(m_pending_bullish  && r[0].low  < m_pending_extreme) m_pending_extreme = r[0].low;
         if(!m_pending_bullish && r[0].high > m_pending_extreme) m_pending_extreme = r[0].high;
         if(reclaimed)
           {
            m_last_sweep.valid        = true;
            m_last_sweep.bullish      = m_pending_bullish;
            m_last_sweep.level        = m_pending_level.price;
            m_last_sweep.extreme      = m_pending_extreme;
            m_last_sweep.time         = m_pending_time;
            m_last_sweep.confirm_time = r[0].time;
            m_last_sweep.source       = m_pending_level.source;
            m_pending_valid = false;
            if(m_log != NULL)
               m_log.Info(StringFormat("Liquidity sweep confirmed (%s %s) level=%.5f extreme=%.5f",
                          m_last_sweep.bullish ? "sell-side" : "buy-side",
                          m_last_sweep.source, m_last_sweep.level, m_last_sweep.extreme));
            return;
           }
         if(m_pending_age > m_reclaim_bars) m_pending_valid = false;
        }

      //--- new breach? (direction follows POI: buy setup sweeps lows)
      for(int i = 0; i < ArraySize(m_levels); ++i)
        {
         if(m_levels[i].swept) continue;
         if(poi_bullish && !m_levels[i].is_high)
           {
            if(r[0].low < m_levels[i].price - breach)
              {
               // proximity to POI: level must be near/inside the zone
               if(max_dist > 0 && m_levels[i].price > poi_high + max_dist) continue;
               m_levels[i].swept = true;
               m_levels[i].swept_time = r[0].time;
               // persist onto the source swing so a rebuilt level list
               // does not resurrect an already-swept pool
               if(m_swings != NULL &&
                  (m_levels[i].source == "SWING" || m_levels[i].source == "EQL"))
                  m_swings.MarkSwept(m_levels[i].time, false, r[0].time);
               if(m_reclaim_required && r[0].close < m_levels[i].price)
                 {
                  m_pending_valid   = true;
                  m_pending_level   = m_levels[i];
                  m_pending_extreme = r[0].low;
                  m_pending_time    = r[0].time;
                  m_pending_age     = 0;
                  m_pending_bullish = true;
                 }
               else
                 {
                  m_last_sweep.valid        = true;
                  m_last_sweep.bullish      = true;
                  m_last_sweep.level        = m_levels[i].price;
                  m_last_sweep.extreme      = r[0].low;
                  m_last_sweep.time         = r[0].time;
                  m_last_sweep.confirm_time = r[0].time;
                  m_last_sweep.source       = m_levels[i].source;
                 }
               return;
              }
           }
         if(!poi_bullish && m_levels[i].is_high)
           {
            if(r[0].high > m_levels[i].price + breach)
              {
               if(max_dist > 0 && m_levels[i].price < poi_low - max_dist) continue;
               m_levels[i].swept = true;
               m_levels[i].swept_time = r[0].time;
               if(m_swings != NULL &&
                  (m_levels[i].source == "SWING" || m_levels[i].source == "EQL"))
                  m_swings.MarkSwept(m_levels[i].time, true, r[0].time);
               if(m_reclaim_required && r[0].close > m_levels[i].price)
                 {
                  m_pending_valid   = true;
                  m_pending_level   = m_levels[i];
                  m_pending_extreme = r[0].high;
                  m_pending_time    = r[0].time;
                  m_pending_age     = 0;
                  m_pending_bullish = false;
                 }
               else
                 {
                  m_last_sweep.valid        = true;
                  m_last_sweep.bullish      = false;
                  m_last_sweep.level        = m_levels[i].price;
                  m_last_sweep.extreme      = r[0].high;
                  m_last_sweep.time         = r[0].time;
                  m_last_sweep.confirm_time = r[0].time;
                  m_last_sweep.source       = m_levels[i].source;
                 }
               return;
              }
           }
        }
     }
  };

#endif // ALCHEMIST_LIQUIDITY_MQH
