//+------------------------------------------------------------------+
//| TestIntradayEOB.mq5 - engulfing order block zone derivation      |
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
   //--- body-engulf check (same definition as v1 EntryZoneEngine)
   MqlRates a, b;
   SetBar(a, 1, 1.1010, 1.1012, 1.0998, 1.1000);  // bearish, body [1.1000..1.1010]
   SetBar(b, 2, 1.0999, 1.1030, 1.0997, 1.1025);  // bullish, body [1.0999..1.1025]
   Check("body engulf: big bull body covers bear body",
         CEntryZoneEngine::Engulfs(a, b, ENGULF_BODY), true);
   SetBar(b, 2, 1.1002, 1.1030, 1.0997, 1.1008);  // body [1.1002..1.1008] inside
   Check("body engulf: small body does not engulf",
         CEntryZoneEngine::Engulfs(a, b, ENGULF_BODY), false);
   SetBar(b, 2, 1.0999, 1.1013, 1.0997, 1.1025);  // full range check
   Check("full-range engulf requires wick cover",
         CEntryZoneEngine::Engulfs(a, b, ENGULF_FULL_RANGE), true);

   //--- EOB zone from a synthetic bullish leg
   // [1]=breaking candle engulfing [2]=last bearish candle
   MqlRates r[4];
   SetBar(r[0], (datetime)4000, 1.1030, 1.1040, 1.1025, 1.1035);
   SetBar(r[1], (datetime)3000, 1.0999, 1.1032, 1.0996, 1.1030);  // engulfing break
   SetBar(r[2], (datetime)2000, 1.1010, 1.1012, 1.0998, 1.1000);  // last bearish candle
   SetBar(r[3], (datetime)1000, 1.1000, 1.1011, 1.0995, 1.1010);
   double zh = 0, zl = 0;
   Check("bullish EOB found",
         CIntradayOpportunityEngine::FindEOBZone(r, 4, (datetime)3000, true,
                                                 ENGULF_BODY, 1.0, zh, zl), true);
   CheckD("bullish EOB zone high = opposing body high", zh, 1.1010);
   CheckD("bullish EOB zone low = opposing candle low",  zl, 1.0998);

   //--- no engulfment -> no EOB (the LAST opposing candle must qualify)
   MqlRates n[4];
   SetBar(n[0], (datetime)4000, 1.1030, 1.1040, 1.1025, 1.1035);
   SetBar(n[1], (datetime)3000, 1.1004, 1.1032, 1.1002, 1.1006);  // tiny body break
   SetBar(n[2], (datetime)2000, 1.1010, 1.1012, 1.0998, 1.1000);  // bearish, big body
   SetBar(n[3], (datetime)1000, 1.1000, 1.1011, 1.0995, 1.1010);
   Check("no engulfment and ratio below minimum rejects EOB",
         CIntradayOpportunityEngine::FindEOBZone(n, 4, (datetime)3000, true,
                                                 ENGULF_BODY, 1.0, zh, zl), false);

   //--- bearish EOB
   MqlRates s[4];
   SetBar(s[0], (datetime)4000, 1.0970, 1.0975, 1.0960, 1.0965);
   SetBar(s[1], (datetime)3000, 1.1011, 1.1013, 1.0968, 1.0970);  // engulfing break down
   SetBar(s[2], (datetime)2000, 1.1000, 1.1012, 1.0999, 1.1010);  // last bullish candle
   SetBar(s[3], (datetime)1000, 1.1005, 1.1007, 1.0996, 1.1000);
   Check("bearish EOB found",
         CIntradayOpportunityEngine::FindEOBZone(s, 4, (datetime)3000, false,
                                                 ENGULF_BODY, 1.0, zh, zl), true);
   CheckD("bearish EOB zone high = opposing candle high", zh, 1.1012);
   CheckD("bearish EOB zone low = opposing body low",     zl, 1.1000);

   PrintFormat("=== TestIntradayEOB: %d passed, %d failed ===", g_pass, g_fail);
  }
