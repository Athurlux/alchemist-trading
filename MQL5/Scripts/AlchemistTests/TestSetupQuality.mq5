//+------------------------------------------------------------------+
//| TestSetupQuality.mq5 - normalized quality scoring                |
//| Verifies: disabled QT/SMT/IDM are N/A (removed from the          |
//| denominator, never failures); score normalization; validity is   |
//| independent of the optional score; grades.                       |
//+------------------------------------------------------------------+
#property script_show_inputs false
#include <Alchemist/QualityScorer.mqh>

int g_pass = 0, g_fail = 0;

void CheckD(const string name, const double got, const double want, const double eps = 1e-6)
  {
   if(MathAbs(got - want) <= eps) { ++g_pass; Print("PASS " + name); }
   else { ++g_fail; Print("FAIL " + name + StringFormat(" got=%.2f want=%.2f", got, want)); }
  }
void CheckI(const string name, const long got, const long want)
  {
   if(got == want) { ++g_pass; Print("PASS " + name); }
   else { ++g_fail; Print("FAIL " + name + StringFormat(" got=%I64d want=%I64d", got, want)); }
  }
void CheckS(const string name, const string got, const string want)
  {
   if(got == want) { ++g_pass; Print("PASS " + name); }
   else { ++g_fail; Print("FAIL " + name + " got=" + got + " want=" + want); }
  }

void OnStart(void)
  {
   int ach = 0, avail = 0;

   //--- everything enabled and met: 2+1+1+1+1+1 = 7/7
   double pct = CQualityScorer::Score(true, true, true, true, true, true,
                                      true, true, true, true, true, true, ach, avail);
   CheckI("all enabled: available = 7", avail, 7);
   CheckI("all enabled+met: achieved = 7", ach, 7);
   CheckD("all met = 100%", pct, 100.0);

   //--- QT and SMT DISABLED: they leave the denominator entirely.
   //    HTF(2) + sweep(1) + IDM(1) + displacement(1) = 5 available.
   pct = CQualityScorer::Score(true, true, true, true, true, true,
                               true, true, false, false, false, false, ach, avail);
   CheckI("SMT/QT disabled: available = 5 (N/A, not failed)", avail, 5);
   CheckD("SMT/QT disabled, all active met = still 100%", pct, 100.0);

   //--- the same setup must NOT lose quality merely because SMT/QT are off:
   //    compare against SMT/QT enabled-but-unmet (which SHOULD cost points)
   pct = CQualityScorer::Score(true, true, true, true, true, true,
                               true, true, true, false, true, false, ach, avail);
   CheckI("SMT/QT enabled but unmet: available = 7", avail, 7);
   CheckD("enabled-but-unmet costs points (5/7)", pct, 5.0 / 7.0 * 100.0);

   //--- enabling a module later raises the available maximum (renormalized)
   pct = CQualityScorer::Score(true, true, true, true, true, true,
                               true, true, true, true, false, false, ach, avail);
   CheckI("enable SMT: available grows to 6", avail, 6);
   CheckD("6/6 = 100%", pct, 100.0);

   //--- HTF misaligned only: 3/5 with SMT/QT off
   pct = CQualityScorer::Score(true, false, true, true, true, true,
                               true, false, false, false, false, false, ach, avail);
   CheckI("countertrend, no displacement: achieved = 2", ach, 2);
   CheckD("2/5 = 40%", pct, 40.0);

   //--- family with mandatory sweep: sweep excluded from quality entirely
   pct = CQualityScorer::Score(true, true, false, true, true, true,
                               true, true, false, false, false, false, ach, avail);
   CheckI("mandatory sweep excluded: available = 4", avail, 4);
   CheckD("4/4 = 100%", pct, 100.0);

   //--- no optional criteria at all: a valid setup is simply 100%
   pct = CQualityScorer::Score(false, false, false, false, false, false,
                               false, false, false, false, false, false, ach, avail);
   CheckD("no active criteria: valid setup = 100%", pct, 100.0);
   CheckI("no active criteria: available = 0", avail, 0);

   //--- grades are descriptive only
   CheckS("90 -> A+", CQualityScorer::Grade(90.0), "A+");
   CheckS("80 -> A",  CQualityScorer::Grade(80.0), "A");
   CheckS("60 -> B+", CQualityScorer::Grade(60.0), "B+");
   CheckS("50 -> B",  CQualityScorer::Grade(50.0), "B");
   CheckS("10 -> C",  CQualityScorer::Grade(10.0), "C");

   //--- validity is independent of score: a C-grade setup with the quality
   //    gate OFF must still be executable - the scorer only grades, it can
   //    never invalidate (there is no reject path in this class at all).
   CheckS("scorer has no gate: grade of 0% is still just a label",
          CQualityScorer::Grade(0.0), "C");

   PrintFormat("=== TestSetupQuality: %d passed, %d failed ===", g_pass, g_fail);
  }
