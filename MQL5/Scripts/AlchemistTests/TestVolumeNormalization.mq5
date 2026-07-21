//+------------------------------------------------------------------+
//| TestVolumeNormalization.mq5 - pure volume-normalisation tests    |
//| Run as a script; prints PASS/FAIL per case and a summary.        |
//+------------------------------------------------------------------+
#property script_show_inputs false
#include <Alchemist/AlchemistTypes.mqh>

int g_pass = 0, g_fail = 0;

void Check(const string name, const double got, const double want)
  {
   if(MathAbs(got - want) < 1e-9) { ++g_pass; PrintFormat("PASS %s: %.8f", name, got); }
   else { ++g_fail; PrintFormat("FAIL %s: got %.8f want %.8f", name, got, want); }
  }

void OnStart(void)
  {
   // standard 0.01-step symbol
   Check("round down mid-step",  AlchNormalizeVolumeDownEx(0.057, 0.01, 100.0, 0.01), 0.05);
   Check("exact step",           AlchNormalizeVolumeDownEx(0.05, 0.01, 100.0, 0.01),  0.05);
   Check("below minimum -> 0",   AlchNormalizeVolumeDownEx(0.004, 0.01, 100.0, 0.01), 0.0);
   Check("clamp to maximum",     AlchNormalizeVolumeDownEx(500.0, 0.01, 100.0, 0.01), 100.0);
   Check("zero volume",          AlchNormalizeVolumeDownEx(0.0, 0.01, 100.0, 0.01),   0.0);
   Check("negative volume",      AlchNormalizeVolumeDownEx(-1.0, 0.01, 100.0, 0.01),  0.0);
   // 0.1 minimum lot broker (some CFDs/metals)
   Check("0.1 min: below",       AlchNormalizeVolumeDownEx(0.07, 0.1, 50.0, 0.1),     0.0);
   Check("0.1 min: above",       AlchNormalizeVolumeDownEx(0.27, 0.1, 50.0, 0.1),     0.2);
   // unusual step 0.25
   Check("0.25 step",            AlchNormalizeVolumeDownEx(0.9, 0.25, 10.0, 0.25),    0.75);
   Check("0.25 step exact",      AlchNormalizeVolumeDownEx(0.75, 0.25, 10.0, 0.25),   0.75);
   // integer lots (some indices)
   Check("1-lot step",           AlchNormalizeVolumeDownEx(2.9, 1.0, 100.0, 1.0),     2.0);
   // degenerate step -> falls back to min
   Check("zero step fallback",   AlchNormalizeVolumeDownEx(0.057, 0.01, 100.0, 0.0),  0.05);
   // float-noise guard: 0.29999999 with 0.01 step
   Check("float noise",          AlchNormalizeVolumeDownEx(0.29999999999, 0.01, 100.0, 0.01), 0.29);
   PrintFormat("=== TestVolumeNormalization: %d passed, %d failed ===", g_pass, g_fail);
  }
