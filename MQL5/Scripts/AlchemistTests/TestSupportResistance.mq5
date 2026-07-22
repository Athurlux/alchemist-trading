//+------------------------------------------------------------------+
//| TestSupportResistance.mq5 - deterministic S/R clustering         |
//+------------------------------------------------------------------+
#property script_show_inputs false
#include <Alchemist/SupportResistanceEngine.mqh>

int g_pass = 0, g_fail = 0;

void Check(const string name, const bool got, const bool want)
  {
   if(got == want) { ++g_pass; Print("PASS " + name); }
   else { ++g_fail; Print("FAIL " + name + StringFormat(" got=%d want=%d", got, want)); }
  }
void CheckI(const string name, const long got, const long want)
  {
   if(got == want) { ++g_pass; Print("PASS " + name); }
   else { ++g_fail; Print("FAIL " + name + StringFormat(" got=%I64d want=%I64d", got, want)); }
  }
void CheckD(const string name, const double got, const double want, const double eps = 1e-9)
  {
   if(MathAbs(got - want) <= eps) { ++g_pass; Print("PASS " + name); }
   else { ++g_fail; Print("FAIL " + name + StringFormat(" got=%.5f want=%.5f", got, want)); }
  }

void OnStart(void)
  {
   // pivots newest-first
   double   p1[5] = { 1.10010, 1.10500, 1.09990, 1.10005, 1.10800 };
   datetime t1[5] = { 5000, 4000, 3000, 2000, 1000 };
   double zh = 0, zl = 0;
   datetime anchor = 0, newest = 0;
   const double tol = 0.00030;

   //--- cluster around seed 0 (1.10010): members 1.10010/1.09990/1.10005
   int touches = CSupportResistanceEngine::BuildCluster(p1, t1, 5, 0, tol,
                                                        zh, zl, anchor, newest);
   CheckI("cluster around 1.10010 counts 3 touches", touches, 3);
   CheckD("zone high = max member + tol/2", zh, 1.10010 + tol / 2.0);
   CheckD("zone low  = min member - tol/2", zl, 1.09990 - tol / 2.0);
   Check("anchor = seed pivot time", anchor == (datetime)5000, true);
   Check("newest member time tracked", newest == (datetime)5000, true);

   //--- isolated pivot: only itself
   touches = CSupportResistanceEngine::BuildCluster(p1, t1, 5, 4, tol,
                                                    zh, zl, anchor, newest);
   CheckI("isolated 1.10800 clusters alone", touches, 1);

   //--- two distant pivots inside tolerance of each other but not of seed
   double   p2[3] = { 1.10000, 1.10025, 1.10060 };
   datetime t2[3] = { 3000, 2000, 1000 };
   touches = CSupportResistanceEngine::BuildCluster(p2, t2, 3, 0, tol,
                                                    zh, zl, anchor, newest);
   CheckI("tolerance measured from the seed price", touches, 2); // 1.10060 is out

   //--- zero/negative tolerance rejected
   CheckI("zero tolerance yields no cluster",
          CSupportResistanceEngine::BuildCluster(p2, t2, 3, 0, 0.0,
                                                 zh, zl, anchor, newest), 0);
   //--- bad seed rejected
   CheckI("out-of-range seed rejected",
          CSupportResistanceEngine::BuildCluster(p2, t2, 3, 7, tol,
                                                 zh, zl, anchor, newest), 0);

   PrintFormat("=== TestSupportResistance: %d passed, %d failed ===", g_pass, g_fail);
  }
