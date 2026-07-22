//+------------------------------------------------------------------+
//| TestSetupInvalidation.mq5 - structural + price invalidation      |
//| Verifies: opposite CHOCH/BOS cancels; newer structure supersedes;|
//| target reached before entry cancels; invalidation breached before|
//| entry cancels; age expiry; cancelled setups never resurrect.     |
//+------------------------------------------------------------------+
#property script_show_inputs false
#include <Alchemist/ArmedSetupManager.mqh>

int g_pass = 0, g_fail = 0;

void Check(const string name, const bool got, const bool want)
  {
   if(got == want) { ++g_pass; Print("PASS " + name); }
   else { ++g_fail; Print("FAIL " + name + StringFormat(" got=%d want=%d", got, want)); }
  }

void MakeSetup(IntradaySetup &s, const string id, const ENUM_SETUP_FAMILY family, const bool bullish,
                        const double entry, const double sl, const double tp,
                        const datetime struct_t, const ENUM_TIMEFRAMES tf,
                        const datetime expiry)
  {
   s.Reset();
   s.id = id;
   s.family = family;
   s.bullish = bullish;
   s.source_tf = tf;
   s.structure_time = struct_t;
   s.entry_price = entry;
   s.sl = sl;
   s.tp = tp;
   s.invalidation_price = sl;
   s.zone_high = entry + 0.5;
   s.zone_low  = entry - 0.5;
   s.touch_mode = TOUCH_PENDING_LIMIT;
   s.expiry_time = expiry;
   s.state = INTRADAY_VALIDATED;
  }

StructureEvent MakeEvent(const bool bullish, const datetime confirm)
  {
   StructureEvent ev;
   ev.valid = true;
   ev.bullish = bullish;
   ev.is_choch = true;
   ev.broken_level = 0;
   ev.break_time = confirm;
   ev.confirm_time = confirm;
   ev.break_close = 0;
   ev.displacement_body = 0;
   return ev;
  }

void OnStart(void)
  {
   //--- CRITICAL TARGET-BEFORE-ENTRY (spec example): SELL entry 3350,
   //    TP 3345; price falls to 3344 without touching 3350 -> cancel.
   Check("sell: target reached before entry",
         CArmedSetupManager::PriceInvalidation(false, 3343.9, 3344.0, 3345.0, 3355.0)
         == CANCEL_TARGET_REACHED_BEFORE_ENTRY, true);
   Check("sell: price between tp and entry keeps setup",
         CArmedSetupManager::PriceInvalidation(false, 3347.9, 3348.0, 3345.0, 3355.0)
         == CANCEL_NONE, true);
   Check("sell: invalidation breached before entry",
         CArmedSetupManager::PriceInvalidation(false, 3355.0, 3355.2, 3345.0, 3355.0)
         == CANCEL_INVALIDATION_BREACHED_BEFORE_ENTRY, true);
   Check("buy: target reached before entry",
         CArmedSetupManager::PriceInvalidation(true, 3362.0, 3362.2, 3362.0, 3340.0)
         == CANCEL_TARGET_REACHED_BEFORE_ENTRY, true);
   Check("buy: invalidation breached before entry",
         CArmedSetupManager::PriceInvalidation(true, 3339.8, 3340.0, 3362.0, 3340.0)
         == CANCEL_INVALIDATION_BREACHED_BEFORE_ENTRY, true);

   //--- manager-level: the 3350/3345 scenario end to end
   CArmedSetupManager mgr;
   mgr.Configure(_Symbol, NULL, NULL, true, 0, true, true, true, true, 5);
   IntradaySetup sell;
   MakeSetup(sell, "SBR-M5-S-1000", SETUP_SBR_CONTINUATION, false,
                                  3350.0, 3355.0, 3345.0, (datetime)1000, PERIOD_M5,
                                  TimeCurrent() + 86400);
   Check("sell candidate accepted", mgr.Add(sell), true);
   Check("armed while fresh (bid below entry)", mgr.Arm(0, 3348.0, 3348.2), true);
   string touched[];
   mgr.OnTick(3343.9, 3344.1, touched);   // falls through TP without touching entry
   Check("setup cancelled TARGET_REACHED_BEFORE_ENTRY", mgr.Count() == 0, true);
   Check("id is dead", mgr.IsDeadId("SBR-M5-S-1000"), true);
   // later price returns to 3350: the dead setup must NEVER trade
   Check("dead setup cannot be re-added", mgr.Add(sell), false);
   IntradaySetup drained;
   Check("terminal record drained for journal", mgr.DrainTerminal(drained), true);
   Check("cancel reason recorded",
         drained.cancel_reason == CANCEL_TARGET_REACHED_BEFORE_ENTRY, true);

   //--- opposite structure invalidation (same source TF, newer event)
   IntradaySetup rbs;
   MakeSetup(rbs, "RBS-M5-B-2000", SETUP_RBS_CONTINUATION, true,
                                 1.1000, 1.0990, 1.1020, (datetime)2000, PERIOD_M5,
                                 TimeCurrent() + 86400);
   mgr.Add(rbs);
   StructureEvent bear = MakeEvent(false, (datetime)3000);
   mgr.OnStructureEvent(PERIOD_M5, bear);
   Check("opposite CHOCH cancels the buy setup", mgr.Count() == 0, true);
   mgr.DrainTerminal(drained);
   Check("reason = OPPOSITE_STRUCTURE_INVALIDATION",
         drained.cancel_reason == CANCEL_OPPOSITE_STRUCTURE, true);

   //--- SUPERSESSION (critical test): RBS #1 untouched, new bullish BOS
   IntradaySetup rbs1;
   MakeSetup(rbs1, "RBS-M5-B-4000", SETUP_RBS_CONTINUATION, true,
                                  1.1000, 1.0990, 1.1020, (datetime)4000, PERIOD_M5,
                                  TimeCurrent() + 86400);
   mgr.Add(rbs1);
   StructureEvent bull = MakeEvent(true, (datetime)5000);
   mgr.OnStructureEvent(PERIOD_M5, bull);
   Check("newer same-direction break supersedes old RBS", mgr.Count() == 0, true);
   mgr.DrainTerminal(drained);
   Check("state = SUPERSEDED", drained.state == INTRADAY_SUPERSEDED, true);
   Check("RBS #1 can never execute again", mgr.IsDeadId("RBS-M5-B-4000"), true);

   //--- TF isolation: an M5 event must not kill an M15 setup
   IntradaySetup m15;
   MakeSetup(m15, "RBS-M15-B-6000", SETUP_RBS_CONTINUATION, true,
                                 1.1000, 1.0990, 1.1020, (datetime)6000, PERIOD_M15,
                                 TimeCurrent() + 86400);
   mgr.Add(m15);
   StructureEvent m5ev = MakeEvent(false, (datetime)7000);
   mgr.OnStructureEvent(PERIOD_M5, m5ev);
   Check("M5 event leaves M15 setup alive", mgr.Count() == 1, true);

   //--- stale events (confirm_time <= structure_time) are ignored
   StructureEvent stale = MakeEvent(false, (datetime)6000);
   mgr.OnStructureEvent(PERIOD_M15, stale);
   Check("stale event ignored", mgr.Count() == 1, true);

   //--- age expiry
   IntradaySetup old_setup;
   MakeSetup(old_setup, "OCL-M5-B-8000", SETUP_OCL_RETEST, true,
                                       1.2000, 1.1990, 1.2020, (datetime)8000, PERIOD_M5,
                                       TimeCurrent() - 60);   // already past expiry
   mgr.Add(old_setup);
   mgr.OnEntryBar();
   Check("expired setup removed", mgr.IndexOfId("OCL-M5-B-8000") < 0, true);

   PrintFormat("=== TestSetupInvalidation: %d passed, %d failed ===", g_pass, g_fail);
  }
