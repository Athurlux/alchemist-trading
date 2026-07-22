//+------------------------------------------------------------------+
//| QualityScorer.mqh - normalized setup quality grading (V2)        |
//|                                                                  |
//| VALIDITY FIRST, SCORE SECOND: a setup only reaches this scorer   |
//| after its family-mandatory rules passed. The score never decides |
//| validity; it grades confidence for logging and (optionally, off  |
//| by default) a quality gate.                                      |
//|                                                                  |
//| Disabled optional modules (SMT/QT) are N/A: they are removed     |
//| from the AVAILABLE-score denominator entirely, never counted as  |
//| failures. quality_percent = achieved / available * 100.          |
//+------------------------------------------------------------------+
#ifndef ALCHEMIST_QUALITYSCORER_MQH
#define ALCHEMIST_QUALITYSCORER_MQH

#include <Alchemist/AlchemistTypes.mqh>

class CQualityScorer
  {
public:
   //--- criterion weights (documented in V2_SETUP_FAMILIES.md)
   static int        WeightHTFAlignment(void)  { return 2; }
   static int        WeightSweep(void)         { return 1; }
   static int        WeightIDM(void)           { return 1; }
   static int        WeightDisplacement(void)  { return 1; }
   static int        WeightSMT(void)           { return 1; }
   static int        WeightQT(void)            { return 1; }

   // Pure scoring routine (deterministically testable).
   //  *_enabled  : whether the criterion participates at all. A criterion
   //               that is mandatory for the family should be passed with
   //               enabled=false here (it is validity, not quality).
   //  *_met      : whether the criterion was satisfied.
   // Returns quality percent (0..100). available_out/achieved_out expose
   // the raw normalization terms for tests and logs.
   static double     Score(const bool htf_enabled,  const bool htf_aligned,
                           const bool sweep_enabled, const bool sweep_met,
                           const bool idm_enabled,   const bool idm_met,
                           const bool disp_enabled,  const bool disp_met,
                           const bool smt_enabled,   const bool smt_met,
                           const bool qt_enabled,    const bool qt_met,
                           int &achieved_out, int &available_out)
     {
      int achieved = 0, available = 0;
      if(htf_enabled)   { available += WeightHTFAlignment(); if(htf_aligned) achieved += WeightHTFAlignment(); }
      if(sweep_enabled) { available += WeightSweep();        if(sweep_met)   achieved += WeightSweep(); }
      if(idm_enabled)   { available += WeightIDM();          if(idm_met)     achieved += WeightIDM(); }
      if(disp_enabled)  { available += WeightDisplacement(); if(disp_met)    achieved += WeightDisplacement(); }
      if(smt_enabled)   { available += WeightSMT();          if(smt_met)     achieved += WeightSMT(); }
      if(qt_enabled)    { available += WeightQT();           if(qt_met)      achieved += WeightQT(); }
      achieved_out  = achieved;
      available_out = available;
      // no optional criteria active: a valid setup is simply 100%
      if(available <= 0) return 100.0;
      return (double)achieved / (double)available * 100.0;
     }

   // Descriptive grade. No profitability claim is attached to any grade.
   static string     Grade(const double percent)
     {
      if(percent >= 90.0) return "A+";
      if(percent >= 75.0) return "A";
      if(percent >= 60.0) return "B+";
      if(percent >= 45.0) return "B";
      return "C";
     }

   // Convenience: score an IntradaySetup in place using module-enable flags.
   // HTF alignment always participates as a QUALITY criterion for intraday
   // families (it is never a validity kill switch for them). Sweep
   // participates unless the family made it mandatory (mandatory criteria
   // are validity, so they are excluded here). Disabled modules (IDM/SMT/QT)
   // are N/A and leave the denominator entirely.
   static void       Apply(IntradaySetup &s,
                           const bool sweep_is_mandatory_for_family,
                           const bool use_idm, const bool use_smt, const bool use_qt)
     {
      int ach = 0, avail = 0;
      s.quality_percent = Score(
         true,                          s.context == CONTEXT_HTF_ALIGNED,
         !sweep_is_mandatory_for_family, s.sweep_present,
         use_idm,                       s.idm_confirmed,
         true,                          s.displacement_confirmed,
         use_smt,                       s.smt_confirmed,
         use_qt,                        s.qt_confirmed,
         ach, avail);
      s.quality_grade = Grade(s.quality_percent);
     }
  };

#endif // ALCHEMIST_QUALITYSCORER_MQH
