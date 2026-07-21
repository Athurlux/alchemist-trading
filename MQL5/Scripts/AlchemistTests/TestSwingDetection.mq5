//+------------------------------------------------------------------+
//| TestSwingDetection.mq5 - pivot detection on synthetic series     |
//| Arrays are in SERIES order (index 0 = newest bar).               |
//+------------------------------------------------------------------+
#property script_show_inputs false
#include <Alchemist/SwingDetector.mqh>

int g_pass = 0, g_fail = 0;

void Check(const string name, const bool got, const bool want)
  {
   if(got == want) { ++g_pass; Print("PASS " + name); }
   else { ++g_fail; Print("FAIL " + name + StringFormat(" got=%d want=%d", got, want)); }
  }

void OnStart(void)
  {
   // Perfect pivot high at index 3 with wings of 3:
   // series (new->old): 1.0 1.1 1.2 [1.5] 1.2 1.1 1.0
   double highs1[7] = {1.0, 1.1, 1.2, 1.5, 1.2, 1.1, 1.0};
   Check("pivot high detected",  CSwingDetector::IsPivotHigh(highs1, 3, 3, 3, 7), true);
   Check("non-pivot (shifted)",  CSwingDetector::IsPivotHigh(highs1, 2, 3, 3, 7), false);
   Check("insufficient right",   CSwingDetector::IsPivotHigh(highs1, 1, 3, 3, 7), false);
   Check("insufficient left",    CSwingDetector::IsPivotHigh(highs1, 5, 3, 3, 7), false);

   // Equal high on the RIGHT side must reject (strict right rule)
   double highs2[7] = {1.0, 1.5, 1.2, 1.5, 1.2, 1.1, 1.0};
   Check("equal right high rejects", CSwingDetector::IsPivotHigh(highs2, 3, 3, 3, 7), false);
   // Equal high on the LEFT side is allowed (tie-break: newer bar wins)
   double highs3[7] = {1.0, 1.1, 1.2, 1.5, 1.2, 1.5, 1.0};
   Check("equal left high allowed",  CSwingDetector::IsPivotHigh(highs3, 3, 3, 3, 7), true);

   // Pivot low
   double lows1[7] = {2.0, 1.9, 1.8, 1.5, 1.8, 1.9, 2.0};
   Check("pivot low detected",   CSwingDetector::IsPivotLow(lows1, 3, 3, 3, 7), true);
   double lows2[7] = {2.0, 1.5, 1.8, 1.5, 1.8, 1.9, 2.0};
   Check("equal right low rejects", CSwingDetector::IsPivotLow(lows2, 3, 3, 3, 7), false);

   // 1-wing pivots (IDM-style)
   double highs4[3] = {1.0, 1.2, 1.0};
   Check("1-wing pivot high",    CSwingDetector::IsPivotHigh(highs4, 1, 1, 1, 3), true);
   double flat[3] = {1.0, 1.0, 1.0};
   Check("flat is not a pivot",  CSwingDetector::IsPivotHigh(flat, 1, 1, 1, 3), false);

   PrintFormat("=== TestSwingDetection: %d passed, %d failed ===", g_pass, g_fail);
  }
