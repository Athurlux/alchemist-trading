//+------------------------------------------------------------------+
//| TestSessionConversion.mq5 - session windows + QT quarter math    |
//+------------------------------------------------------------------+
#property script_show_inputs false
#include <Alchemist/SessionEngine.mqh>
#include <Alchemist/QuarterlyTheoryEngine.mqh>

int g_pass = 0, g_fail = 0;

void CheckB(const string name, const bool got, const bool want)
  {
   if(got == want) { ++g_pass; Print("PASS " + name); }
   else { ++g_fail; Print("FAIL " + name + StringFormat(" got=%d want=%d", got, want)); }
  }
void CheckI(const string name, const long got, const long want)
  {
   if(got == want) { ++g_pass; Print("PASS " + name); }
   else { ++g_fail; Print("FAIL " + name + StringFormat(" got=%I64d want=%I64d", got, want)); }
  }

void OnStart(void)
  {
   //--- InWindow: normal window 07:00-20:00
   CheckB("07:00 in [07:00,20:00)",  CSessionEngine::InWindow(7*60,      7*60, 20*60), true);
   CheckB("06:59 out",               CSessionEngine::InWindow(7*60-1,    7*60, 20*60), false);
   CheckB("19:59 in",                CSessionEngine::InWindow(20*60-1,   7*60, 20*60), true);
   CheckB("20:00 out (exclusive)",   CSessionEngine::InWindow(20*60,     7*60, 20*60), false);
   //--- window crossing midnight 22:00-02:00
   CheckB("23:00 in [22:00,02:00)",  CSessionEngine::InWindow(23*60,     22*60, 2*60), true);
   CheckB("01:59 in",                CSessionEngine::InWindow(2*60-1,    22*60, 2*60), true);
   CheckB("02:00 out",               CSessionEngine::InWindow(2*60,      22*60, 2*60), false);
   CheckB("12:00 out",               CSessionEngine::InWindow(12*60,     22*60, 2*60), false);
   //--- 24h window (start == end)
   CheckB("start==end means 24h",    CSessionEngine::InWindow(5*60,      6*60, 6*60), true);

   //--- QT quarter arithmetic: daily cycle anchored at 00:00
   datetime cs;
   const datetime day = D'2026.07.20 00:00:00'; // Monday
   CheckI("00:30 -> Q1", CQuarterlyTheoryEngine::QuarterOf(day + 30*60,        0, 24*60, cs), 1);
   CheckI("06:30 -> Q2", CQuarterlyTheoryEngine::QuarterOf(day + 6*3600+1800,  0, 24*60, cs), 2);
   CheckI("12:30 -> Q3", CQuarterlyTheoryEngine::QuarterOf(day + 12*3600+1800, 0, 24*60, cs), 3);
   CheckI("23:59 -> Q4", CQuarterlyTheoryEngine::QuarterOf(day + 23*3600+3540, 0, 24*60, cs), 4);
   //--- 90-minute cycle: quarter length 22.5 min
   CheckI("90m cycle t=0 -> Q1",   CQuarterlyTheoryEngine::QuarterOf(day,          0, 90, cs), 1);
   CheckI("90m cycle t=23m -> Q2", CQuarterlyTheoryEngine::QuarterOf(day + 23*60,  0, 90, cs), 2);
   CheckI("90m cycle t=68m -> Q4", CQuarterlyTheoryEngine::QuarterOf(day + 68*60,  0, 90, cs), 4);
   CheckI("90m cycle t=91m -> Q1 of next", CQuarterlyTheoryEngine::QuarterOf(day + 91*60, 0, 90, cs), 1);
   //--- anchored at 06:00, time 05:00 belongs to previous day's cycle
   CheckI("pre-anchor time uses prior cycle",
          CQuarterlyTheoryEngine::QuarterOf(day + 5*3600, 6*3600, 24*60, cs), 4);
   //--- cycle_start consistency
   CQuarterlyTheoryEngine::QuarterOf(day + 30*60, 0, 24*60, cs);
   CheckI("cycle start = midnight", (long)cs, (long)day);

   PrintFormat("=== TestSessionConversion: %d passed, %d failed ===", g_pass, g_fail);
  }
