//+------------------------------------------------------------------+
//| TestQMDetection.mq5 - Quasimodo pattern detection                |
//| [SUPPLEMENTARY V2 RULE] - definition documented in               |
//| docs/V2_SETUP_FAMILIES.md, not claimed from the source PDF.      |
//+------------------------------------------------------------------+
#property script_show_inputs false
#include <Alchemist/QMEngine.mqh>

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

void OnStart(void)
  {
   double sh = 0, bl = 0, ex = 0;
   datetime sht = 0;

   //--- bearish QM: L1(t=1000, 1.0950) -> H1(t=2000, 1.1000) ->
   //    H2(t=3000, 1.1050 higher high) -> close 1.0940 < L1
   double   hp[2] = { 1.1050, 1.1000 };   // newest-first
   datetime ht[2] = { 3000, 2000 };
   double   lp[1] = { 1.0950 };
   datetime lt[1] = { 1000 };
   Check("bearish QM detected on close below L1",
         CQMEngine::DetectBearish(hp, ht, 2, lp, lt, 1, 1.0940, 0.0, sh, sht, bl, ex), true);
   CheckD("shoulder = H1 (left shoulder)", sh, 1.1000);
   CheckD("broken level = L1", bl, 1.0950);
   CheckD("extreme = H2 (SL anchor)", ex, 1.1050);
   Check("shoulder time = H1 time", sht == (datetime)2000, true);

   //--- close above L1: no QM yet (break must be CONFIRMED by close)
   Check("no bearish QM without confirmed close below L1",
         CQMEngine::DetectBearish(hp, ht, 2, lp, lt, 1, 1.0960, 0.0, sh, sht, bl, ex), false);

   //--- H2 not a higher high: no QM
   double hp2[2] = { 1.0990, 1.1000 };    // newest high is LOWER
   Check("no bearish QM when H2 <= H1",
         CQMEngine::DetectBearish(hp2, ht, 2, lp, lt, 1, 1.0940, 0.0, sh, sht, bl, ex), false);

   //--- buffer respected
   Check("break buffer respected",
         CQMEngine::DetectBearish(hp, ht, 2, lp, lt, 1, 1.0949, 0.0002, sh, sht, bl, ex), false);

   //--- bullish QM: H1(t=1000, 1.1000) -> L1(t=2000, 1.0950) ->
   //    L2(t=3000, 1.0900 lower low) -> close 1.1010 > H1
   double   bhp[1] = { 1.1000 };
   datetime bht[1] = { 1000 };
   double   blp[2] = { 1.0900, 1.0950 };  // newest-first
   datetime blt[2] = { 3000, 2000 };
   Check("bullish QM detected on close above prior high",
         CQMEngine::DetectBullish(bhp, bht, 1, blp, blt, 2, 1.1010, 0.0, sh, sht, bl, ex), true);
   CheckD("bullish shoulder = L1", sh, 1.0950);
   CheckD("bullish broken level = H1", bl, 1.1000);
   CheckD("bullish extreme = L2 (SL anchor)", ex, 1.0900);

   //--- L2 not a lower low: no QM
   double blp2[2] = { 1.0960, 1.0950 };
   Check("no bullish QM when L2 >= L1",
         CQMEngine::DetectBullish(bhp, bht, 1, blp2, blt, 2, 1.1010, 0.0, sh, sht, bl, ex), false);

   //--- insufficient pivots: never uses unconfirmed/future data
   Check("one high is not enough for bearish QM",
         CQMEngine::DetectBearish(hp, ht, 1, lp, lt, 1, 1.0940, 0.0, sh, sht, bl, ex), false);

   PrintFormat("=== TestQMDetection: %d passed, %d failed ===", g_pass, g_fail);
  }
