//+------------------------------------------------------------------+
//| SessionEngine.mqh - strategy clock, Asia range, trading windows  |
//|                                                                  |
//| Time bases: SERVER, UTC, CUSTOM_OFFSET (UTC+n), NEW_YORK         |
//| (UTC-5, or UTC-4 during US DST when enabled).                    |
//| NOTE: in the Strategy Tester TimeGMT() may equal server time;    |
//| use SERVER_TIME or CUSTOM_OFFSET for reproducible backtests.     |
//+------------------------------------------------------------------+
#ifndef ALCHEMIST_SESSION_MQH
#define ALCHEMIST_SESSION_MQH

#include <Alchemist/Logger.mqh>

class CSessionEngine
  {
private:
   string            m_symbol;
   CLogger          *m_log;

   ENUM_SESSION_CLOCK m_clock_mode;
   int               m_custom_offset_hours;
   bool              m_use_us_dst;
   int               m_broker_offset_override_hours; // manual server-vs-UTC offset (0 = auto)

   //--- Asia range config
   bool              m_use_asia;
   int               m_asia_start_hour, m_asia_start_min;
   int               m_asia_end_hour,   m_asia_end_min;

   //--- trading window (entries allowed)
   bool              m_use_window;
   int               m_win_start_hour, m_win_start_min;
   int               m_win_end_hour,   m_win_end_min;

   //--- Asia range state
   double            m_asia_high, m_asia_low;
   bool              m_asia_complete;
   datetime          m_asia_range_date;   // strategy-date the range belongs to
   datetime          m_asia_built_for;    // strategy-day anchor already built

   //--- US DST: second Sunday of March .. first Sunday of November
   static bool       IsUSDST(const datetime utc)
     {
      MqlDateTime dt;
      TimeToStruct(utc, dt);
      if(dt.mon < 3 || dt.mon > 11) return false;
      if(dt.mon > 3 && dt.mon < 11) return true;
      // day-of-week of the 1st of the month
      MqlDateTime first = dt;
      first.day = 1; first.hour = 0; first.min = 0; first.sec = 0;
      const datetime t1 = StructToTime(first);
      MqlDateTime f;
      TimeToStruct(t1, f);
      const int first_sunday = (f.day_of_week == 0 ? 1 : 8 - f.day_of_week);
      if(dt.mon == 3)  return (dt.day >= first_sunday + 7);  // 2nd Sunday
      /* dt.mon == 11 */
      return (dt.day < first_sunday);                        // before 1st Sunday
     }

public:
                     CSessionEngine(void) : m_log(NULL),
                                            m_clock_mode(CLOCK_SERVER_TIME),
                                            m_custom_offset_hours(0), m_use_us_dst(true),
                                            m_broker_offset_override_hours(0),
                                            m_use_asia(false),
                                            m_asia_start_hour(0), m_asia_start_min(0),
                                            m_asia_end_hour(6), m_asia_end_min(0),
                                            m_use_window(false),
                                            m_win_start_hour(0), m_win_start_min(0),
                                            m_win_end_hour(23), m_win_end_min(59),
                                            m_asia_high(0), m_asia_low(0),
                                            m_asia_complete(false),
                                            m_asia_range_date(0), m_asia_built_for(0) {}

   void              Configure(const string symbol, CLogger *log,
                               const ENUM_SESSION_CLOCK clock_mode,
                               const int custom_offset_hours, const bool use_us_dst,
                               const int broker_offset_override_hours,
                               const bool use_asia,
                               const int asia_sh, const int asia_sm,
                               const int asia_eh, const int asia_em,
                               const bool use_window,
                               const int win_sh, const int win_sm,
                               const int win_eh, const int win_em)
     {
      m_symbol = symbol;
      m_log    = log;
      m_clock_mode = clock_mode;
      m_custom_offset_hours = custom_offset_hours;
      m_use_us_dst = use_us_dst;
      m_broker_offset_override_hours = broker_offset_override_hours;
      m_use_asia = use_asia;
      m_asia_start_hour = asia_sh; m_asia_start_min = asia_sm;
      m_asia_end_hour   = asia_eh; m_asia_end_min   = asia_em;
      m_use_window = use_window;
      m_win_start_hour = win_sh; m_win_start_min = win_sm;
      m_win_end_hour   = win_eh; m_win_end_min   = win_em;
     }

   //--- clock ------------------------------------------------------
   datetime          UTCNow(void) const
     {
      if(m_broker_offset_override_hours != 0)
         return TimeCurrent() - m_broker_offset_override_hours * 3600;
      return TimeGMT();
     }

   // Strategy time: all session/QT arithmetic uses this clock.
   datetime          StrategyNow(void) const
     {
      switch(m_clock_mode)
        {
         case CLOCK_SERVER_TIME:   return TimeCurrent();
         case CLOCK_UTC:           return UTCNow();
         case CLOCK_CUSTOM_OFFSET: return UTCNow() + m_custom_offset_hours * 3600;
         case CLOCK_NEW_YORK_TIME:
           {
            const datetime utc = UTCNow();
            const int off = (m_use_us_dst && IsUSDST(utc)) ? -4 : -5;
            return utc + off * 3600;
           }
        }
      return TimeCurrent();
     }

   // Convert a server-time timestamp into strategy time.
   datetime          ServerToStrategy(const datetime server_t) const
     {
      return server_t + (StrategyNow() - TimeCurrent());
     }
   // Convert a strategy-time timestamp back into server time.
   datetime          StrategyToServer(const datetime strat_t) const
     {
      return strat_t - (StrategyNow() - TimeCurrent());
     }

   string            ClockModeName(void) const
     {
      switch(m_clock_mode)
        {
         case CLOCK_SERVER_TIME:   return "SERVER";
         case CLOCK_UTC:           return "UTC";
         case CLOCK_CUSTOM_OFFSET: return StringFormat("UTC%+d", m_custom_offset_hours);
         case CLOCK_NEW_YORK_TIME: return "NEW_YORK";
        }
      return "?";
     }

   // Midnight of the current strategy day.
   datetime          StrategyDayStart(void) const
     {
      const datetime now = StrategyNow();
      return now - (now % 86400);
     }
   // Monday 00:00 of the current strategy week.
   datetime          StrategyWeekStart(void) const
     {
      const datetime day = StrategyDayStart();
      MqlDateTime dt;
      TimeToStruct(day, dt);
      const int dow = (dt.day_of_week == 0 ? 7 : dt.day_of_week); // Mon=1..Sun=7
      return day - (dow - 1) * 86400;
     }

   //--- trading window --------------------------------------------
   // Pure helper (testable): is minute-of-day inside [start, end),
   // handling windows that cross midnight.
   static bool       InWindow(const int minute_of_day, const int start_min, const int end_min)
     {
      if(start_min == end_min) return true;             // 24h window
      if(start_min < end_min)
         return (minute_of_day >= start_min && minute_of_day < end_min);
      return (minute_of_day >= start_min || minute_of_day < end_min); // crosses midnight
     }

   bool              TradingWindowOpen(void) const
     {
      if(!m_use_window) return true;
      MqlDateTime dt;
      TimeToStruct(StrategyNow(), dt);
      const int mod = dt.hour * 60 + dt.min;
      return InWindow(mod, m_win_start_hour * 60 + m_win_start_min,
                      m_win_end_hour * 60 + m_win_end_min);
     }

   bool              InAsiaSession(void) const
     {
      MqlDateTime dt;
      TimeToStruct(StrategyNow(), dt);
      const int mod = dt.hour * 60 + dt.min;
      return InWindow(mod, m_asia_start_hour * 60 + m_asia_start_min,
                      m_asia_end_hour * 60 + m_asia_end_min);
     }

   //--- Asia range -------------------------------------------------
   bool              AsiaEnabled(void) const       { return m_use_asia; }
   bool              AsiaRangeComplete(void) const { return m_asia_complete; }
   double            AsiaHigh(void) const          { return m_asia_high; }
   double            AsiaLow(void)  const          { return m_asia_low; }
   datetime          AsiaRangeDate(void) const     { return m_asia_range_date; }

   // Rebuild the Asia range once per strategy day after the session ends.
   // Uses M5 closed bars between session start/end (strategy clock),
   // converted to server time for the series lookup.
   void              Update(void)
     {
      if(!m_use_asia) return;
      const datetime day = StrategyDayStart();
      if(m_asia_built_for == day && m_asia_complete) return;

      const int start_min = m_asia_start_hour * 60 + m_asia_start_min;
      const int end_min   = m_asia_end_hour * 60 + m_asia_end_min;
      datetime s_start = day + start_min * 60;
      datetime s_end   = day + end_min * 60;
      if(end_min <= start_min) s_start -= 86400;  // session crossed midnight into today

      const datetime now = StrategyNow();
      if(now < s_end) { m_asia_complete = false; return; } // still forming

      const datetime srv_start = StrategyToServer(s_start);
      const datetime srv_end   = StrategyToServer(s_end);

      double hi = 0.0, lo = 0.0;
      bool found = false;
      MqlRates r[];
      ArraySetAsSeries(r, true);
      const int copied = CopyRates(m_symbol, PERIOD_M5, srv_start, srv_end, r);
      for(int i = 0; i < copied; ++i)
        {
         if(r[i].time < srv_start || r[i].time >= srv_end) continue;
         if(!found) { hi = r[i].high; lo = r[i].low; found = true; }
         else       { hi = MathMax(hi, r[i].high); lo = MathMin(lo, r[i].low); }
        }
      if(!found) { m_asia_complete = false; return; }

      m_asia_high       = hi;
      m_asia_low        = lo;
      m_asia_complete   = true;
      m_asia_range_date = day;
      m_asia_built_for  = day;
      if(m_log != NULL)
         m_log.Info(StringFormat("Asia range (%s) complete: H=%.5f L=%.5f",
                    ClockModeName(), hi, lo));
     }
  };

#endif // ALCHEMIST_SESSION_MQH
