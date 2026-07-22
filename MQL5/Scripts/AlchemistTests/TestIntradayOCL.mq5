//+------------------------------------------------------------------+
//| TestIntradayOCL.mq5 - OCL level derivation from synthetic rates  |
//+------------------------------------------------------------------+
#property script_show_inputs false
#include <Alchemist/IntradayOpportunityEngine.mqh>

int g_pass = 0, g_fail = 0;

void Check(const string name, const bool got, const bool want)
  {
   if(got == want) { ++g_pass; Print("PASS " + name); }
   else { ++g_fail; Print("FAIL " + name + StringFormat(" got=%d want=%d", got, want)); }
  }
void CheckD(const string name, const double got, const double want, const double eps = 1e-9)
  {
   if(MathAbs(got - want) <= eps) { ++g_pass; Print("PASS " + name); }
   else { ++g_fail; Print("FAIL " + name + StringFormat(" got=%.5f want=%.5f", got, want)); }
  }

void SetBar(MqlRates &r, const datetime t, const double o, const double h,
            const double l, const double c)
  {
   r.time = t; r.open = o; r.high = h; r.low = l; r.close = c;
   r.tick_volume = 1; r.real_volume = 1; r.spread = 0;
  }

void OnStart(void)
  {
   // Series order: index 0 = newest closed bar.
   // Bullish leg: [3]=last bearish candle, [2]=first displacement candle,
   // [1]=breaking candle, [0]=newest.
   MqlRates r[5];
   SetBar(r[0], (datetime)5000, 1.1030, 1.1040, 1.1025, 1.1035);
   SetBar(r[1], (datetime)4000, 1.1015, 1.1032, 1.1014, 1.1030);  // breaking candle
   SetBar(r[2], (datetime)3000, 1.1002, 1.1016, 1.1000, 1.1015);  // 1st displacement
   SetBar(r[3], (datetime)2000, 1.1008, 1.1010, 1.0998, 1.1002);  // last bearish candle
   SetBar(r[4], (datetime)1000, 1.1000, 1.1010, 1.0995, 1.1008);  // bullish before it

   double level = 0;
   Check("bullish OCL found for known break time",
         CIntradayOpportunityEngine::FindOCLLevel(r, 5, (datetime)4000, true, level), true);
   CheckD("bullish OCL = open of first displacement candle", level, 1.1002);

   // unknown break time -> not found
   Check("unknown break time rejected",
         CIntradayOpportunityEngine::FindOCLLevel(r, 5, (datetime)9999, true, level), false);

   // Bearish leg: [3]=last bullish candle, [2]=first displacement down candle
   MqlRates b[5];
   SetBar(b[0], (datetime)5000, 1.0970, 1.0975, 1.0960, 1.0965);
   SetBar(b[1], (datetime)4000, 1.0990, 1.0991, 1.0968, 1.0970);  // breaking candle
   SetBar(b[2], (datetime)3000, 1.1002, 1.1003, 1.0988, 1.0990);  // 1st displacement
   SetBar(b[3], (datetime)2000, 1.0995, 1.1004, 1.0994, 1.1002);  // last bullish candle
   SetBar(b[4], (datetime)1000, 1.1000, 1.1002, 1.0992, 1.0995);

   Check("bearish OCL found",
         CIntradayOpportunityEngine::FindOCLLevel(b, 5, (datetime)4000, false, level), true);
   CheckD("bearish OCL = open of first displacement candle", level, 1.1002);

   // No opposing candle within scan window -> falls back to breaking candle open
   MqlRates m[4];
   SetBar(m[0], (datetime)4000, 1.1030, 1.1040, 1.1025, 1.1035);
   SetBar(m[1], (datetime)3000, 1.1015, 1.1032, 1.1014, 1.1030);  // breaking candle
   SetBar(m[2], (datetime)2000, 1.1005, 1.1016, 1.1004, 1.1015);  // bullish
   SetBar(m[3], (datetime)1000, 1.1000, 1.1006, 1.0999, 1.1005);  // bullish
   Check("all-bullish leg still yields a level",
         CIntradayOpportunityEngine::FindOCLLevel(m, 4, (datetime)3000, true, level), true);
   CheckD("fallback level = breaking candle open", level, 1.1015);

   PrintFormat("=== TestIntradayOCL: %d passed, %d failed ===", g_pass, g_fail);
  }
