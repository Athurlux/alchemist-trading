//+------------------------------------------------------------------+
//| TestStructureDetection.mq5 - BOS/CHOCH break-rule tests          |
//+------------------------------------------------------------------+
#property script_show_inputs false
#include <Alchemist/StructureEngine.mqh>

int g_pass = 0, g_fail = 0;

void Check(const string name, const bool got, const bool want)
  {
   if(got == want) { ++g_pass; Print("PASS " + name); }
   else { ++g_fail; Print("FAIL " + name + StringFormat(" got=%d want=%d", got, want)); }
  }

void OnStart(void)
  {
   const double level = 1.10000;
   const double buf   = 0.00010;

   // CLOSE_ONLY: close beyond level+buffer confirms
   Check("bull close-only: confirmed",
         CStructureEngine::IsBullishBreak(1.10020, 1.10030, level, buf, BREAK_CLOSE_ONLY), true);
   Check("bull close-only: close inside buffer rejects",
         CStructureEngine::IsBullishBreak(1.10005, 1.10100, level, buf, BREAK_CLOSE_ONLY), false);
   Check("bull close-only: wick-only rejects",
         CStructureEngine::IsBullishBreak(1.09990, 1.10100, level, buf, BREAK_CLOSE_ONLY), false);
   Check("bull close-only: exact level rejects",
         CStructureEngine::IsBullishBreak(1.10010, 1.10010, level, buf, BREAK_CLOSE_ONLY), false);

   // WICK_AND_CLOSE: both required
   Check("bull wick+close: both beyond confirms",
         CStructureEngine::IsBullishBreak(1.10020, 1.10030, level, buf, BREAK_WICK_AND_CLOSE), true);
   Check("bull wick+close: close beyond but high at close rejects nothing extra",
         CStructureEngine::IsBullishBreak(1.10020, 1.10020, level, buf, BREAK_WICK_AND_CLOSE), true);

   // Bearish side
   Check("bear close-only: confirmed",
         CStructureEngine::IsBearishBreak(1.09980, 1.09970, level, buf, BREAK_CLOSE_ONLY), true);
   Check("bear close-only: wick-only rejects",
         CStructureEngine::IsBearishBreak(1.10010, 1.09900, level, buf, BREAK_CLOSE_ONLY), false);
   Check("bear wick+close: confirmed",
         CStructureEngine::IsBearishBreak(1.09980, 1.09970, level, buf, BREAK_WICK_AND_CLOSE), true);

   // Zero buffer edge: strictly-greater semantics
   Check("zero buffer: equal close rejects",
         CStructureEngine::IsBullishBreak(1.10000, 1.10100, level, 0.0, BREAK_CLOSE_ONLY), false);
   Check("zero buffer: 1-tick beyond confirms",
         CStructureEngine::IsBullishBreak(1.10001, 1.10100, level, 0.0, BREAK_CLOSE_ONLY), true);

   PrintFormat("=== TestStructureDetection: %d passed, %d failed ===", g_pass, g_fail);
  }
