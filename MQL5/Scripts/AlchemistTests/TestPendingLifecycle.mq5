//+------------------------------------------------------------------+
//| TestPendingLifecycle.mq5 - pending order + restart reconciliation|
//| Verifies: single placement bookkeeping; invalidation cancels the |
//| pending; fill/removal reconciliation; restart never duplicates;  |
//| expiration; terminal journaling.                                 |
//+------------------------------------------------------------------+
#property script_show_inputs false
#include <Alchemist/ArmedSetupManager.mqh>

int g_pass = 0, g_fail = 0;

void Check(const string name, const bool got, const bool want)
  {
   if(got == want) { ++g_pass; Print("PASS " + name); }
   else { ++g_fail; Print("FAIL " + name + StringFormat(" got=%d want=%d", got, want)); }
  }

void MakePending(IntradaySetup &s, const string id, const bool bullish, const datetime struct_t)
  {
   s.Reset();
   s.id = id;
   s.family = bullish ? SETUP_RBS_CONTINUATION : SETUP_SBR_CONTINUATION;
   s.bullish = bullish;
   s.source_tf = PERIOD_M5;
   s.structure_time = struct_t;
   s.entry_price = 1.1000;
   s.sl = bullish ? 1.0990 : 1.1010;
   s.tp = bullish ? 1.1020 : 1.0980;
   s.invalidation_price = s.sl;
   s.zone_high = 1.1002;
   s.zone_low  = 1.0998;
   s.touch_mode = TOUCH_PENDING_LIMIT;
   s.expiry_time = TimeCurrent() + 86400;
   s.state = INTRADAY_VALIDATED;
  }

void OnStart(void)
  {
   CArmedSetupManager mgr;
   mgr.Configure(_Symbol, NULL, NULL, true, 0, true, true, true, true, 3);

   //--- submit bookkeeping
   IntradaySetup s;
   MakePending(s, "RBS-M5-B-100", true, (datetime)100);
   mgr.Add(s);
   Check("arm ok", mgr.Arm(0, 1.1009, 1.1010), true);
   mgr.MarkOrderSubmitted(0, 777001, 0.02, 1.50);
   IntradaySetup live;
   mgr.Get(0, live);
   Check("state = ORDER_SUBMITTED", live.state == INTRADAY_ORDER_SUBMITTED, true);
   Check("ticket recorded", live.pending_ticket == 777001, true);

   //--- fill reconciliation by order ticket
   Check("fill claims by order ticket",
         mgr.NotifyOrderFilled(777001, 900001, 1.10005), true);
   mgr.Get(0, live);
   Check("state = POSITION_OPEN", live.state == INTRADAY_POSITION_OPEN, true);
   Check("unknown ticket not claimed", mgr.NotifyOrderFilled(123456, 1, 1.0), false);

   //--- close reconciliation
   Check("close claims by position id", mgr.NotifyPositionClosed(900001, 3.21), true);
   IntradaySetup done;
   Check("terminal drained", mgr.DrainTerminal(done), true);
   Check("completed with pnl recorded",
         done.state == INTRADAY_COMPLETED && MathAbs(done.result_money - 3.21) < 1e-9, true);

   //--- pending removed without fill -> EXPIRED terminal state
   IntradaySetup e;
   MakePending(e, "SBR-M5-S-200", false, (datetime)200);
   mgr.Add(e);
   const int ei = mgr.IndexOfId("SBR-M5-S-200");
   Check("arm sell ok", mgr.Arm(ei, 1.0995, 1.0996), true);
   mgr.MarkOrderSubmitted(mgr.IndexOfId("SBR-M5-S-200"), 777002, 0.02, 1.50);
   Check("order-removed reconciles", mgr.NotifyOrderRemoved(777002), true);
   Check("no live slots left", mgr.Count() == 0, true);
   mgr.DrainTerminal(done);
   Check("expired state + reason",
         done.state == INTRADAY_EXPIRED && done.cancel_reason == CANCEL_PENDING_EXPIRED, true);

   //--- invalidation cancels its own pending (exec NULL: broker skip is safe)
   IntradaySetup v;
   MakePending(v, "RBS-M5-B-300", true, (datetime)300);
   mgr.Add(v);
   const int vi = mgr.IndexOfId("RBS-M5-B-300");
   mgr.Arm(vi, 1.1009, 1.1010);
   mgr.MarkOrderSubmitted(mgr.IndexOfId("RBS-M5-B-300"), 777003, 0.02, 1.50);
   StructureEvent opp;
   opp.valid = true; opp.bullish = false; opp.is_choch = true;
   opp.broken_level = 0; opp.break_time = (datetime)400;
   opp.confirm_time = (datetime)400; opp.break_close = 0; opp.displacement_body = 0;
   mgr.OnStructureEvent(PERIOD_M5, opp);
   Check("opposite structure cancels submitted setup", mgr.Count() == 0, true);
   mgr.DrainTerminal(done);
   Check("pending ticket cleared on cancel", done.pending_ticket == 0, true);

   //--- RESTART: persisted ORDER_SUBMITTED whose broker ticket no longer
   //    exists must NOT be re-placed (reconciled to CANCELLED, id dead)
   CStateStore store;
   CLogger dummy_log;
   store.Init("TESTPEND", 999999, GetPointer(dummy_log));
   IntradaySetup r;
   MakePending(r, "RBS-M5-B-500", true, (datetime)500);
   mgr.Add(r);
   const int ri = mgr.IndexOfId("RBS-M5-B-500");
   mgr.Arm(ri, 1.1009, 1.1010);
   mgr.MarkOrderSubmitted(mgr.IndexOfId("RBS-M5-B-500"), 777004, 0.02, 1.50);
   mgr.SaveTo(store);

   CArmedSetupManager restored;
   restored.Configure(_Symbol, NULL, NULL, true, 0, true, true, true, true, 3);
   restored.RestoreFrom(store);   // ticket 777004 does not exist at the broker
   Check("stale pending not resurrected as live", restored.Count() == 0, true);
   Check("stale id is dead after restart", restored.IsDeadId("RBS-M5-B-500"), true);
   IntradaySetup stale;
   MakePending(stale, "RBS-M5-B-500", true, (datetime)500);
   Check("restart cannot duplicate the order", restored.Add(stale), false);

   //--- VALIDATED setups survive a restart while still fresh
   CStateStore store2;
   store2.Init("TESTPEND2", 999998, GetPointer(dummy_log));
   CArmedSetupManager mgr2;
   mgr2.Configure(_Symbol, NULL, NULL, true, 0, true, true, true, true, 3);
   IntradaySetup fresh_v;
   MakePending(fresh_v, "OCL-M5-B-600", true, (datetime)600);
   mgr2.Add(fresh_v);
   mgr2.SaveTo(store2);
   CArmedSetupManager mgr3;
   mgr3.Configure(_Symbol, NULL, NULL, true, 0, true, true, true, true, 3);
   mgr3.RestoreFrom(store2);
   Check("fresh validated setup restored", mgr3.HasId("OCL-M5-B-600"), true);

   store.Clear();
   store2.Clear();
   PrintFormat("=== TestPendingLifecycle: %d passed, %d failed ===", g_pass, g_fail);
  }
