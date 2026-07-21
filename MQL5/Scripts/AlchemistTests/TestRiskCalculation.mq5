//+------------------------------------------------------------------+
//| TestRiskCalculation.mq5 - risk sizing on the CURRENT symbol      |
//|                                                                  |
//| Runs against the attached chart's symbol and the live account    |
//| spec (works on demo). Verifies:                                  |
//|  - loss scales linearly with volume (OrderCalcProfit sanity)     |
//|  - fixed-money sizing lands within tolerance                     |
//|  - a $10-account-equivalent risk (e.g. $0.05) is SKIPPED when    |
//|    the broker minimum lot would exceed it                        |
//|  - commission estimate raises expected loss                      |
//+------------------------------------------------------------------+
#property script_show_inputs true
#include <Alchemist/RiskManager.mqh>

input double StopDistancePoints = 200;   // simulated stop distance

int g_pass = 0, g_fail = 0;
void Check(const string name, const bool ok, const string info = "")
  {
   if(ok) { ++g_pass; Print("PASS " + name + (info == "" ? "" : " | " + info)); }
   else   { ++g_fail; Print("FAIL " + name + (info == "" ? "" : " | " + info)); }
  }

void RunFixedMoneyCase(const string label, const double risk_money,
                       const double entry, const double sl, CLogger &log)
  {
   CRiskManager rm;
   rm.Configure(_Symbol, GetPointer(log), RISK_FIXED_MONEY, 0, risk_money, 0.01,
                100.0 /*ceiling generous for the test*/, 0.0, 5.0, true);
   double vol = 0, loss = 0, rmoney = 0;
   const ENUM_REJECT_CODE code = rm.CalculateVolume(true, entry, sl, vol, loss, rmoney);
   const double vmin = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   if(code == REJ_NONE)
     {
      Check(label + ": sized ok", vol >= vmin,
            StringFormat("risk=%.2f vol=%.2f loss=%.2f", risk_money, vol, loss));
      Check(label + ": loss within tolerance", loss <= risk_money * 1.05 + 1e-6,
            StringFormat("loss=%.4f cap=%.4f", loss, risk_money * 1.05));
     }
   else if(code == REJ_MINIMUM_LOT_EXCEEDS_RISK)
      Check(label + ": correctly SKIPPED (min lot exceeds risk)", true,
            StringFormat("risk=%.2f minlot=%.2f", risk_money, vmin));
   else
      Check(label, false, "unexpected code " + RejectCodeToString(code));
  }

void OnStart(void)
  {
   CLogger log;
   log.Init(_Symbol, 999, LOG_WARNING, false, false, false, 0, false, false, false);

   const double pt    = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   const double entry = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   const double sl    = entry - StopDistancePoints * pt;
   if(entry <= 0 || pt <= 0) { Print("FAIL no market data for " + _Symbol); return; }

   //--- linearity of OrderCalcProfit
   double l1 = 0, l2 = 0;
   CRiskManager probe;
   probe.Configure(_Symbol, GetPointer(log), RISK_FIXED_MONEY, 0, 10, 0.01, 100, 0, 5, true);
   const bool ok1 = probe.ExpectedLoss(true, 1.0, entry, sl, l1);
   const bool ok2 = probe.ExpectedLoss(true, 2.0, entry, sl, l2);
   Check("OrderCalcProfit works", ok1 && ok2, StringFormat("loss/lot=%.2f", l1));
   if(ok1 && ok2)
      Check("loss scales linearly", MathAbs(l2 - 2.0 * l1) < l1 * 0.01,
            StringFormat("l1=%.4f l2=%.4f", l1, l2));

   //--- account-size scenarios (0.5% risk of the given balance)
   RunFixedMoneyCase("$10 acct (risk $0.05)",    0.05,    entry, sl, log);
   RunFixedMoneyCase("$100 acct (risk $0.50)",   0.50,    entry, sl, log);
   RunFixedMoneyCase("$1k acct (risk $5)",       5.00,    entry, sl, log);
   RunFixedMoneyCase("$10k acct (risk $50)",     50.00,   entry, sl, log);

   //--- narrow and wide stops
   RunFixedMoneyCase("narrow stop", 5.0, entry, entry - 30 * pt, log);
   RunFixedMoneyCase("wide stop",   5.0, entry, entry - 2000 * pt, log);

   //--- commission raises loss
   CRiskManager comm;
   comm.Configure(_Symbol, GetPointer(log), RISK_FIXED_MONEY, 0, 10, 0.01, 100, 7.0, 5, true);
   double lc = 0;
   if(comm.ExpectedLoss(true, 1.0, entry, sl, lc) && ok1)
      Check("commission included", MathAbs(lc - (l1 + 7.0)) < 0.01,
            StringFormat("with=%.2f without=%.2f", lc, l1));

   //--- fixed-lot ceiling guard: 1 lot must be rejected when ceiling tiny
   CRiskManager fl;
   fl.Configure(_Symbol, GetPointer(log), RISK_FIXED_LOT, 0, 0, 1.0, 0.0001, 0, 5, true);
   double v = 0, lo = 0, rm_ = 0;
   const ENUM_REJECT_CODE code = fl.CalculateVolume(true, entry, sl, v, lo, rm_);
   Check("fixed lot respects absolute ceiling", code == REJ_RISK_TOO_HIGH,
         "code=" + RejectCodeToString(code));

   PrintFormat("=== TestRiskCalculation (%s): %d passed, %d failed ===", _Symbol, g_pass, g_fail);
  }
