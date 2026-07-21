//+------------------------------------------------------------------+
//| QuarterlyTheoryEngine.mqh - AMDX quarter timing (optional)       |
//|                                                                  |
//| PDF basis (QUARTERLY - QT pages): Q1 Accumulation, Q2            |
//| Manipulation, Q3 Distribution, Q4 Continuation/Reversal;         |
//| daily quarters = Asia/London/NY-AM/NY-PM; 90-minute microcycles. |
//| The engine is a TIMING FILTER ONLY: it never creates a trade.    |
//| "Manipulation evidence" = during the current cycle, Q2 price     |
//| exceeded either extreme of Q1's range (a fake-out beyond Q1).    |
//+------------------------------------------------------------------+
#ifndef ALCHEMIST_QT_MQH
#define ALCHEMIST_QT_MQH

#include <Alchemist/SessionEngine.mqh>
#include <Alchemist/MarketDataService.mqh>

class CQuarterlyTheoryEngine
  {
private:
   string            m_symbol;
   CSessionEngine   *m_session;
   CMarketDataService *m_md;
   CLogger          *m_log;

   bool              m_use;
   ENUM_QT_MODE      m_mode;
   int               m_anchor_hour;
   int               m_anchor_min;
   int               m_custom_cycle_minutes;
   bool              m_allow_q[4];
   bool              m_require_manipulation;

   //--- current-cycle manipulation tracking
   datetime          m_cycle_start_tracked;
   double            m_q1_high, m_q1_low;
   bool              m_q1_done;
   bool              m_manipulation_seen;
   datetime          m_last_bar;

   int               CycleMinutes(void) const
     {
      switch(m_mode)
        {
         case QT_DAILY:          return 24 * 60;
         case QT_SESSION:        return 6 * 60;
         case QT_NINETY_MINUTE:  return 90;
         case QT_CUSTOM_DURATION:return MathMax(4, m_custom_cycle_minutes);
        }
      return 24 * 60;
     }

public:
                     CQuarterlyTheoryEngine(void) : m_session(NULL), m_md(NULL), m_log(NULL),
                                                    m_use(false), m_mode(QT_SESSION),
                                                    m_anchor_hour(0), m_anchor_min(0),
                                                    m_custom_cycle_minutes(360),
                                                    m_require_manipulation(false),
                                                    m_cycle_start_tracked(0),
                                                    m_q1_high(0), m_q1_low(0), m_q1_done(false),
                                                    m_manipulation_seen(false), m_last_bar(0)
     {
      for(int i = 0; i < 4; ++i) m_allow_q[i] = true;
     }

   void              Configure(const string symbol, CSessionEngine *session,
                               CMarketDataService *md, CLogger *log,
                               const bool use, const ENUM_QT_MODE mode,
                               const int anchor_hour, const int anchor_min,
                               const int custom_cycle_minutes,
                               const string allowed_quarters_csv, // e.g. "3" or "3,4"
                               const bool require_manipulation)
     {
      m_symbol = symbol;
      m_session = session;
      m_md = md;
      m_log = log;
      m_use = use;
      m_mode = mode;
      m_anchor_hour = anchor_hour;
      m_anchor_min = anchor_min;
      m_custom_cycle_minutes = custom_cycle_minutes;
      m_require_manipulation = require_manipulation;
      for(int i = 0; i < 4; ++i) m_allow_q[i] = false;
      string parts[];
      const int n = StringSplit(allowed_quarters_csv, ',', parts);
      if(n <= 0) { for(int i = 0; i < 4; ++i) m_allow_q[i] = true; }
      else
         for(int i = 0; i < n; ++i)
           {
            const int q = (int)StringToInteger(parts[i]);
            if(q >= 1 && q <= 4) m_allow_q[q - 1] = true;
           }
     }

   bool              Enabled(void) const { return m_use; }

   //--- pure, testable quarter arithmetic --------------------------
   // Returns quarter 1..4 for `t` given anchor seconds-of-day and cycle
   // length in minutes; also outputs the current cycle start time.
   static int        QuarterOf(const datetime t, const int anchor_sec_of_day,
                               const int cycle_minutes, datetime &cycle_start)
     {
      const long cycle_sec = (long)cycle_minutes * 60;
      const datetime day = t - (t % 86400);
      datetime anchor = day + anchor_sec_of_day;
      if(anchor > t) anchor -= 86400;
      const long elapsed = (long)(t - anchor);
      const long into_cycle = elapsed % cycle_sec;
      cycle_start = (datetime)(t - into_cycle);
      const long quarter_len = cycle_sec / 4;
      const int q = (int)(into_cycle / quarter_len) + 1;
      return MathMin(4, MathMax(1, q));
     }

   int               CurrentQuarter(datetime &cycle_start) const
     {
      const datetime now = (m_session != NULL ? m_session.StrategyNow() : TimeCurrent());
      return QuarterOf(now, m_anchor_hour * 3600 + m_anchor_min * 60,
                       CycleMinutes(), cycle_start);
     }
   int               CurrentQuarter(void) const
     {
      datetime cs;
      return CurrentQuarter(cs);
     }

   // Track Q1 range and Q2 manipulation with entry-TF closed bars.
   void              Update(const ENUM_TIMEFRAMES tf)
     {
      if(!m_use || m_md == NULL) return;
      MqlRates r[];
      if(m_md.GetClosedRates(m_symbol, tf, 1, r) < 1) return;
      if(r[0].time == m_last_bar) return;
      m_last_bar = r[0].time;

      datetime cycle_start;
      const int q = CurrentQuarter(cycle_start);
      if(cycle_start != m_cycle_start_tracked)
        {
         m_cycle_start_tracked = cycle_start;
         m_q1_high = 0; m_q1_low = 0; m_q1_done = false;
         m_manipulation_seen = false;
        }
      if(q == 1)
        {
         if(m_q1_high == 0 || r[0].high > m_q1_high) m_q1_high = r[0].high;
         if(m_q1_low == 0 || r[0].low  < m_q1_low)  m_q1_low  = r[0].low;
        }
      else
        {
         if(m_q1_high > 0) m_q1_done = true;
         if(q == 2 && m_q1_done && !m_manipulation_seen)
            if(r[0].high > m_q1_high || r[0].low < m_q1_low)
               m_manipulation_seen = true;
        }
     }

   // Filter: may an entry be taken right now? Never creates trades.
   bool              EntryAllowed(string &why_not) const
     {
      if(!m_use) return true;
      const int q = CurrentQuarter();
      if(!m_allow_q[q - 1])
        {
         why_not = StringFormat("QT quarter Q%d not in allowed set", q);
         return false;
        }
      if(m_require_manipulation && q >= 3 && !m_manipulation_seen)
        {
         why_not = "QT: no Q2 manipulation evidence this cycle";
         return false;
        }
      return true;
     }

   bool              ManipulationSeen(void) const { return m_manipulation_seen; }
  };

#endif // ALCHEMIST_QT_MQH
