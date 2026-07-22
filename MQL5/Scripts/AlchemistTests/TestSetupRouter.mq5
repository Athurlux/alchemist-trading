//+------------------------------------------------------------------+
//| TestSetupRouter.mq5 - routing / conflict / duplicate rules       |
//+------------------------------------------------------------------+
#property script_show_inputs false
#include <Alchemist/SetupRouter.mqh>

int g_pass = 0, g_fail = 0;

void Check(const string name, const bool got, const bool want)
  {
   if(got == want) { ++g_pass; Print("PASS " + name); }
   else { ++g_fail; Print("FAIL " + name + StringFormat(" got=%d want=%d", got, want)); }
  }

void Make(IntradaySetup &s, const string id, const ENUM_SETUP_FAMILY fam, const bool bullish,
                   const datetime struct_t, const double zh, const double zl,
                   const ENUM_TIMEFRAMES tf, const ENUM_INTRADAY_SETUP_STATE st)
  {
   s.Reset();
   s.id = id;
   s.family = fam;
   s.bullish = bullish;
   s.structure_time = struct_t;
   s.zone_high = zh;
   s.zone_low = zl;
   s.source_tf = tf;
   s.state = st;
  }

void OnStart(void)
  {
   Check("zones overlap", CSetupRouter::ZonesOverlap(1.1010, 1.0990, 1.1005, 1.0995), true);
   Check("zones disjoint", CSetupRouter::ZonesOverlap(1.1010, 1.1000, 1.0995, 1.0990), false);

   string sup = "";
   IntradaySetup none[1];   // MQL5: fixed minimal array for empty-list calls
   none[0].Reset();

   //--- empty book: accept
   IntradaySetup c;
   Make(c, "RBS-M5-B-100", SETUP_RBS_CONTINUATION, true,
                          (datetime)100, 1.1010, 1.0990, PERIOD_M5, INTRADAY_VALIDATED);
   Check("empty book accepts",
         CSetupRouter::DecideCore(c, none, 0, false, true, 0, 0, 0, 3, sup) == ROUTE_ACCEPT, true);

   //--- duplicate id rejected
   IntradaySetup book1[1];
   book1[0] = c;
   Check("duplicate id rejected",
         CSetupRouter::DecideCore(c, book1, 1, false, true, 0, 0, 1, 3, sup)
         == ROUTE_REJECT_DUPLICATE, true);

   //--- same-direction overlap, different family: confluence keeps incumbent
   IntradaySetup ocl;
   Make(ocl, "OCL-M5-B-100", SETUP_OCL_RETEST, true,
                            (datetime)100, 1.1008, 1.0992, PERIOD_M5, INTRADAY_ARMED);
   Check("same-direction overlap = confluence reject",
         CSetupRouter::DecideCore(ocl, book1, 1, false, true, 0, 0, 1, 3, sup)
         == ROUTE_REJECT_CONFLUENCE, true);

   //--- same family+TF, newer structure: supersedes
   IntradaySetup newer;
   Make(newer, "RBS-M5-B-200", SETUP_RBS_CONTINUATION, true,
                              (datetime)200, 1.1012, 1.0992, PERIOD_M5, INTRADAY_VALIDATED);
   Check("newer same-family supersedes",
         CSetupRouter::DecideCore(newer, book1, 1, false, true, 0, 0, 1, 3, sup)
         == ROUTE_ACCEPT_SUPERSEDES, true);
   Check("superseded id reported", sup == "RBS-M5-B-100", true);

   //--- non-overlapping same direction: independent, accepted
   IntradaySetup far_zone;
   Make(far_zone, "RBS-M5-B-300", SETUP_RBS_CONTINUATION, true,
                                 (datetime)300, 1.2010, 1.1990, PERIOD_M5, INTRADAY_VALIDATED);
   Check("non-overlapping accepted",
         CSetupRouter::DecideCore(far_zone, book1, 1, false, true, 0, 0, 1, 3, sup)
         == ROUTE_ACCEPT, true);

   //--- opposite conflict: live commitment has priority
   IntradaySetup live_sell;
   Make(live_sell, "SBR-M5-S-100", SETUP_SBR_CONTINUATION, false,
                                  (datetime)100, 1.1010, 1.0990, PERIOD_M5,
                                  INTRADAY_ORDER_SUBMITTED);
   IntradaySetup book2[1];
   book2[0] = live_sell;
   IntradaySetup opp_buy;
   Make(opp_buy, "RBS-M5-B-400", SETUP_RBS_CONTINUATION, true,
                                (datetime)400, 1.1010, 1.0990, PERIOD_M5, INTRADAY_VALIDATED);
   Check("opposite vs submitted order: rejected",
         CSetupRouter::DecideCore(opp_buy, book2, 1, false, true, 0, 0, 1, 3, sup)
         == ROUTE_REJECT_OPPOSITE, true);

   //--- opposite vs merely-armed OLDER setup: newer structure wins
   book2[0].state = INTRADAY_ARMED;
   Check("opposite vs armed older setup: newer wins",
         CSetupRouter::DecideCore(opp_buy, book2, 1, false, true, 0, 0, 1, 3, sup)
         == ROUTE_ACCEPT_SUPERSEDES, true);
   //--- opposite where the newcomer is OLDER: rejected deterministically
   IntradaySetup old_buy;
   Make(old_buy, "RBS-M5-B-050", SETUP_RBS_CONTINUATION, true,
                                (datetime)50, 1.1010, 1.0990, PERIOD_M5, INTRADAY_VALIDATED);
   Check("older opposite candidate rejected",
         CSetupRouter::DecideCore(old_buy, book2, 1, false, true, 0, 0, 1, 3, sup)
         == ROUTE_REJECT_OPPOSITE, true);

   //--- sniper conflict: same direction, overlapping zone
   Check("sniper same-direction overlap blocks duplicate idea",
         CSetupRouter::DecideCore(c, none, 0, true, true, 1.1005, 1.0995, 0, 3, sup)
         == ROUTE_REJECT_SNIPER_CONFLICT, true);
   Check("sniper opposite direction does not block",
         CSetupRouter::DecideCore(c, none, 0, true, false, 1.1005, 1.0995, 0, 3, sup)
         == ROUTE_ACCEPT, true);

   //--- capacity: armed cap respected
   Check("capacity reached rejects",
         CSetupRouter::DecideCore(c, none, 0, false, true, 0, 0, 3, 3, sup)
         == ROUTE_REJECT_CAPACITY, true);

   PrintFormat("=== TestSetupRouter: %d passed, %d failed ===", g_pass, g_fail);
  }
