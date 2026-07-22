//+------------------------------------------------------------------+
//| TestTouchEntry.mq5 - touch-based execution semantics             |
//| Verifies: setup is confirmed BEFORE the touch; the touching tick |
//| triggers immediately (no candle-close wait); BUY uses ASK, SELL  |
//| uses BID; no duplicate touch execution; entry already consumed   |
//| before arming is rejected.                                       |
//+------------------------------------------------------------------+
#property script_show_inputs false
#include <Alchemist/ArmedSetupManager.mqh>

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

void MakeSetup(IntradaySetup &s, const string id, const bool bullish, const double entry,
                        const double sl, const double tp)
  {
   s.Reset();
   s.id = id;
   s.family = bullish ? SETUP_RBS_CONTINUATION : SETUP_SBR_CONTINUATION;
   s.bullish = bullish;
   s.source_tf = PERIOD_M5;
   s.structure_time = (datetime)1000;
   s.entry_price = entry;
   s.sl = sl;
   s.tp = tp;
   s.invalidation_price = sl;
   s.zone_high = entry + 0.0002;
   s.zone_low  = entry - 0.0002;
   s.touch_mode = TOUCH_MARKET_ON_TICK;
   s.expiry_time = TimeCurrent() + 86400;
   s.state = INTRADAY_VALIDATED;
  }

void OnStart(void)
  {
   //--- pure trigger semantics: BUY accounts for ASK, SELL for BID
   Check("buy touch: ask at entry triggers",
         CArmedSetupManager::TouchTriggered(true, 1.0999, 1.1000, 1.1000, 0), true);
   Check("buy touch: ask above entry does not",
         CArmedSetupManager::TouchTriggered(true, 1.1000, 1.1001, 1.1000, 0), false);
   Check("buy touch: bid irrelevant for buys",
         CArmedSetupManager::TouchTriggered(true, 1.0990, 1.1002, 1.1000, 0), false);
   Check("sell touch: bid at entry triggers",
         CArmedSetupManager::TouchTriggered(false, 1.1000, 1.1001, 1.1000, 0), true);
   Check("sell touch: bid below entry does not",
         CArmedSetupManager::TouchTriggered(false, 1.0999, 1.1000, 1.1000, 0), false);
   Check("tolerance widens the trigger",
         CArmedSetupManager::TouchTriggered(true, 1.1001, 1.1002, 1.1000, 0.0002), true);

   //--- consumed-entry semantics
   Check("buy: ask already at/below entry = consumed",
         CArmedSetupManager::EntryAlreadyConsumed(true, 1.0998, 1.0999, 1.1000), true);
   Check("buy: ask above entry = fresh",
         CArmedSetupManager::EntryAlreadyConsumed(true, 1.1001, 1.1002, 1.1000), false);
   Check("sell: bid already at/above entry = consumed",
         CArmedSetupManager::EntryAlreadyConsumed(false, 1.1001, 1.1002, 1.1000), true);

   //--- lifecycle: armed BEFORE the touch, executes ON the touching tick
   CArmedSetupManager mgr;
   mgr.Configure(_Symbol, NULL, NULL, true, 0, true, true, true, true, 3);
   IntradaySetup s;
   MakeSetup(s, "RBS-M5-B-1000", true, 1.1000, 1.0990, 1.1020);
   Check("candidate accepted", mgr.Add(s), true);
   Check("duplicate id rejected", mgr.Add(s), false);

   // price above entry: fresh -> arms
   Check("arming succeeds while entry is fresh", mgr.Arm(0, 1.1009, 1.1010), true);

   string touched[];
   // T3-tick equivalent: price has not reached entry yet -> nothing fires
   CheckI("no touch, no trigger", mgr.OnTick(1.1005, 1.1006, touched), 0);
   // the FIRST tick that reaches the entry fires immediately (no bar close)
   CheckI("touching tick triggers immediately", mgr.OnTick(1.0999, 1.1000, touched), 1);
   Check("triggered id matches", touched[0] == "RBS-M5-B-1000", true);

   // simulate the fill; afterwards the same prices must NOT re-trigger
   const int idx = mgr.IndexOfId("RBS-M5-B-1000");
   mgr.MarkMarketFilled(idx, 555, 0.01, 1.0, 1.1000);
   CheckI("no duplicate touch execution after fill", mgr.OnTick(1.0999, 1.1000, touched), 0);

   //--- entry already consumed before arming -> rejected, never retroactive
   IntradaySetup c;
   MakeSetup(c, "RBS-M5-B-2000", true, 1.1000, 1.0990, 1.1020);
   Check("second candidate accepted", mgr.Add(c), true);
   const int cidx = mgr.IndexOfId("RBS-M5-B-2000");
   Check("arming rejected when price already through entry",
         mgr.Arm(cidx, 1.0997, 1.0998), false);
   Check("consumed setup id is dead forever", mgr.IsDeadId("RBS-M5-B-2000"), true);
   Check("dead id cannot be re-added", mgr.Add(c), false);

   PrintFormat("=== TestTouchEntry: %d passed, %d failed ===", g_pass, g_fail);
  }
