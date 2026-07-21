//+------------------------------------------------------------------+
//| SMTEngine.mqh - SMT divergence vs a correlated companion symbol  |
//|                                                                  |
//| PDF basis (SMT DIVERGENT pages + SMT x QT): two correlated       |
//| instruments; when one takes a prior low and the companion fails  |
//| to take its corresponding low -> bullish SMT; inverse for highs. |
//| Swings are matched BY TIME (max bar difference), never by index. |
//+------------------------------------------------------------------+
#ifndef ALCHEMIST_SMT_MQH
#define ALCHEMIST_SMT_MQH

#include <Alchemist/MarketDataService.mqh>
#include <Alchemist/SwingDetector.mqh>

class CSMTEngine
  {
private:
   string            m_primary;
   string            m_companion;
   CMarketDataService *m_md;
   CLogger          *m_log;

   bool              m_use;
   bool              m_required;
   ENUM_SMT_RELATION m_relation;
   ENUM_TIMEFRAMES   m_tf;
   int               m_lookback;
   int               m_max_time_diff_bars;
   double            m_swing_tolerance_points;
   int               m_pivot_wing;          // left/right bars for mini pivots

   bool              m_companion_ok;
   bool              m_bull_smt;
   bool              m_bear_smt;
   datetime          m_bull_smt_time;
   datetime          m_bear_smt_time;
   datetime          m_last_bar;

   // find most recent two pivot lows/highs in a closed-rates series
   static int        FindPivots(const MqlRates &r[], const int total, const bool highs,
                                const int wing, datetime &times[], double &prices[])
     {
      int found = 0;
      ArrayResize(times, 0); ArrayResize(prices, 0);
      for(int c = wing; c < total - wing && found < 4; ++c)
        {
         bool ok = true;
         for(int k = 1; k <= wing && ok; ++k)
           {
            if(highs)  ok = (r[c].high > r[c - k].high && r[c].high >= r[c + k].high);
            else       ok = (r[c].low  < r[c - k].low  && r[c].low  <= r[c + k].low);
           }
         if(!ok) continue;
         ArrayResize(times, found + 1); ArrayResize(prices, found + 1);
         times[found]  = r[c].time;
         prices[found] = highs ? r[c].high : r[c].low;
         ++found;
        }
      return found;
     }

public:
                     CSMTEngine(void) : m_md(NULL), m_log(NULL), m_use(false),
                                        m_required(false), m_relation(SMT_POSITIVE),
                                        m_tf(PERIOD_M15), m_lookback(120),
                                        m_max_time_diff_bars(3),
                                        m_swing_tolerance_points(0), m_pivot_wing(2),
                                        m_companion_ok(false),
                                        m_bull_smt(false), m_bear_smt(false),
                                        m_bull_smt_time(0), m_bear_smt_time(0),
                                        m_last_bar(0) {}

   void              Configure(const string primary, const string companion,
                               CMarketDataService *md, CLogger *log,
                               const bool use, const bool required,
                               const ENUM_SMT_RELATION relation, const ENUM_TIMEFRAMES tf,
                               const int lookback, const int max_time_diff_bars,
                               const double swing_tolerance_points, const int pivot_wing)
     {
      m_primary   = primary;
      m_companion = companion;
      m_md  = md;
      m_log = log;
      m_use = use;
      m_required = required;
      m_relation = relation;
      m_tf = tf;
      m_lookback = MathMax(30, lookback);
      m_max_time_diff_bars = MathMax(0, max_time_diff_bars);
      m_swing_tolerance_points = swing_tolerance_points;
      m_pivot_wing = MathMax(1, pivot_wing);

      m_companion_ok = false;
      if(m_use && StringLen(m_companion) > 0)
        {
         if(SymbolSelect(m_companion, true))
           {
            if(Bars(m_companion, m_tf) > m_lookback / 2) m_companion_ok = true;
            else if(m_log != NULL)
               m_log.Warn("SMT companion " + m_companion + " has insufficient history yet");
           }
         else if(m_log != NULL)
            m_log.Warn("SMT companion symbol not found: " + m_companion);
        }
     }

   bool              Enabled(void)      const { return m_use; }
   bool              Required(void)     const { return m_required; }
   bool              CompanionOK(void)  const { return m_companion_ok; }
   string            Companion(void)    const { return m_companion; }

   void              Update(void)
     {
      if(!m_use || m_md == NULL) return;
      if(!m_companion_ok)
        {
         // retry: history may arrive late for a freshly selected symbol
         if(StringLen(m_companion) > 0 && Bars(m_companion, m_tf) > m_lookback / 2)
            m_companion_ok = true;
         else
            return;
        }
      MqlRates rp[];
      if(m_md.GetClosedRates(m_primary, m_tf, m_lookback, rp) < m_lookback / 2) return;
      if(rp[0].time == m_last_bar) return;
      m_last_bar = rp[0].time;

      MqlRates rc[];
      ArraySetAsSeries(rc, true);
      if(CopyRates(m_companion, m_tf, 1, m_lookback, rc) < m_lookback / 2) return;

      const long max_dt = (long)m_max_time_diff_bars * PeriodSeconds(m_tf);
      const double tol_p = m_swing_tolerance_points * SymbolInfoDouble(m_primary,   SYMBOL_POINT);
      const double tol_c = m_swing_tolerance_points * SymbolInfoDouble(m_companion, SYMBOL_POINT);

      //--- bullish SMT: primary makes lower low, companion fails to.
      datetime tp_[], tc_[];
      double   pp_[], pc_[];
      const int np = FindPivots(rp, ArraySize(rp), false, m_pivot_wing, tp_, pp_);
      const bool comp_use_highs = (m_relation == SMT_INVERSE);
      const int nc = FindPivots(rc, ArraySize(rc), comp_use_highs, m_pivot_wing, tc_, pc_);
      if(np >= 2 && nc >= 2)
        {
         // primary: newest pivot low [0] vs previous [1]
         const bool primary_ll = (pp_[0] < pp_[1] - tol_p);
         // companion matched by time
         int c0 = -1, c1 = -1;
         for(int i = 0; i < nc && (c0 < 0 || c1 < 0); ++i)
           {
            if(c0 < 0 && MathAbs((long)(tc_[i] - tp_[0])) <= max_dt) c0 = i;
            else if(c0 >= 0 && c1 < 0 && MathAbs((long)(tc_[i] - tp_[1])) <= max_dt) c1 = i;
           }
         if(primary_ll && c0 >= 0 && c1 >= 0)
           {
            bool comp_failed;
            if(m_relation == SMT_POSITIVE)
               comp_failed = (pc_[c0] >= pc_[c1] - tol_c);        // no lower low
            else
               comp_failed = (pc_[c0] <= pc_[c1] + tol_c);        // no higher high
            if(comp_failed && (!m_bull_smt || m_bull_smt_time != tp_[0]))
              {
               m_bull_smt = true;
               m_bull_smt_time = tp_[0];
               if(m_log != NULL)
                  m_log.Info("Bullish SMT: " + m_primary + " LL not confirmed by " + m_companion);
              }
           }
        }
      //--- bearish SMT: primary makes higher high, companion fails to.
      const int nph = FindPivots(rp, ArraySize(rp), true, m_pivot_wing, tp_, pp_);
      const int nch = FindPivots(rc, ArraySize(rc), !comp_use_highs ? true : false, m_pivot_wing, tc_, pc_);
      if(nph >= 2 && nch >= 2)
        {
         const bool primary_hh = (pp_[0] > pp_[1] + tol_p);
         int c0 = -1, c1 = -1;
         for(int i = 0; i < nch && (c0 < 0 || c1 < 0); ++i)
           {
            if(c0 < 0 && MathAbs((long)(tc_[i] - tp_[0])) <= max_dt) c0 = i;
            else if(c0 >= 0 && c1 < 0 && MathAbs((long)(tc_[i] - tp_[1])) <= max_dt) c1 = i;
           }
         if(primary_hh && c0 >= 0 && c1 >= 0)
           {
            bool comp_failed;
            if(m_relation == SMT_POSITIVE)
               comp_failed = (pc_[c0] <= pc_[c1] + tol_c);        // no higher high
            else
               comp_failed = (pc_[c0] >= pc_[c1] - tol_c);        // no lower low
            if(comp_failed && (!m_bear_smt || m_bear_smt_time != tp_[0]))
              {
               m_bear_smt = true;
               m_bear_smt_time = tp_[0];
               if(m_log != NULL)
                  m_log.Info("Bearish SMT: " + m_primary + " HH not confirmed by " + m_companion);
              }
           }
        }
     }

   // Divergence in the requested direction observed at/after `since`?
   bool              HasDivergence(const bool bullish, const datetime since) const
     {
      if(bullish) return (m_bull_smt && m_bull_smt_time >= since);
      return (m_bear_smt && m_bear_smt_time >= since);
     }

   // Gate used by the FSM: pass unless SMT is required and absent.
   bool              Pass(const bool bullish, const datetime since) const
     {
      if(!m_use) return true;
      if(!m_companion_ok) return !m_required;  // degrade unless mandatory
      if(!m_required) return true;
      return HasDivergence(bullish, since);
     }
  };

#endif // ALCHEMIST_SMT_MQH
