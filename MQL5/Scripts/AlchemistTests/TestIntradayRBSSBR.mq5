//+------------------------------------------------------------------+
//| TestIntradayRBSSBR.mq5 - RBS/SBR zone construction + supersession|
//+------------------------------------------------------------------+
#property script_show_inputs false
#include <Alchemist/IntradayOpportunityEngine.mqh>
#include <Alchemist/SetupRouter.mqh>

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

void MakeRBS(IntradaySetup &s, const string id, const bool bullish, const datetime struct_t,
                      const double zh, const double zl)
  {
   s.Reset();
   s.id = id;
   s.family = bullish ? SETUP_RBS_CONTINUATION : SETUP_SBR_CONTINUATION;
   s.bullish = bullish;
   s.source_tf = PERIOD_M5;
   s.structure_time = struct_t;
   s.zone_high = zh;
   s.zone_low = zl;
   s.state = INTRADAY_VALIDATED;
  }

void OnStart(void)
  {
   //--- zone construction around the broken level
   double zh = 0, zl = 0;
   CIntradayOpportunityEngine::BuildBreakRetestZone(1.10000, 0.00020, zh, zl);
   CheckD("bullish break: RBS zone high", zh, 1.10020);
   CheckD("bullish break: RBS zone low",  zl, 1.09980);
   CIntradayOpportunityEngine::BuildBreakRetestZone(2650.00, 0.50, zh, zl);
   CheckD("bearish break: SBR zone high (XAU-scale)", zh, 2650.50);
   CheckD("bearish break: SBR zone low",              zl, 2649.50);

   //--- entry placement: BUY approaches from above -> proximal = zone high
   CheckD("RBS proximal entry (buy)",
          CIntradayOpportunityEngine::EntryFromZone(true, 1.10020, 1.09980,
                                                    PLACE_ZONE_PROXIMAL, 50), 1.10020);
   CheckD("SBR proximal entry (sell)",
          CIntradayOpportunityEngine::EntryFromZone(false, 1.10020, 1.09980,
                                                    PLACE_ZONE_PROXIMAL, 50), 1.09980);
   CheckD("RBS midpoint entry",
          CIntradayOpportunityEngine::EntryFromZone(true, 1.10020, 1.09980,
                                                    PLACE_ZONE_MIDPOINT, 50), 1.10000);
   CheckD("RBS custom 25% entry (from proximal into zone)",
          CIntradayOpportunityEngine::EntryFromZone(true, 1.10020, 1.09980,
                                                    PLACE_ZONE_CUSTOM_PERCENT, 25), 1.10010);

   //--- fresh setup only: no RBS before a confirmed break is structural
   //    (candidates derive exclusively from confirmed StructureEvents);
   //    here we verify the supersession rule: newer break replaces older.
   IntradaySetup old_rbs;
   MakeRBS(old_rbs, "RBS-M5-B-100", true, (datetime)100, 1.10020, 1.09980);
   IntradaySetup new_rbs;
   MakeRBS(new_rbs, "RBS-M5-B-200", true, (datetime)200, 1.10030, 1.09990);
   IntradaySetup existing[1];
   existing[0] = old_rbs;
   string superseded = "";
   ENUM_ROUTE_DECISION d = CSetupRouter::DecideCore(new_rbs, existing, 1,
                                                    false, true, 0, 0, 0, 3, superseded);
   Check("newer RBS supersedes older overlapping RBS", d == ROUTE_ACCEPT_SUPERSEDES, true);
   Check("superseded id is the old setup", superseded == "RBS-M5-B-100", true);

   //--- an OLDER candidate never replaces a newer live one
   IntradaySetup older;
   MakeRBS(older, "RBS-M5-B-050", true, (datetime)50, 1.10025, 1.09985);
   existing[0] = new_rbs;
   d = CSetupRouter::DecideCore(older, existing, 1, false, true, 0, 0, 0, 3, superseded);
   Check("older overlapping RBS rejected as confluence", d == ROUTE_REJECT_CONFLUENCE, true);

   //--- deterministic setup id
   Check("setup id encodes family+tf+dir+generation",
         BuildIntradaySetupId(SETUP_SBR_CONTINUATION, PERIOD_M15, false, (datetime)12345)
         == "SBR-M15-S-12345", true);

   PrintFormat("=== TestIntradayRBSSBR: %d passed, %d failed ===", g_pass, g_fail);
  }
