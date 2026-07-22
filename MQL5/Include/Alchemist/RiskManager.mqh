//+------------------------------------------------------------------+
//| RiskManager.mqh - risk-based position sizing                     |
//|                                                                  |
//| Sizing is based on the ACTUAL expected monetary loss between     |
//| entry and stop in the account currency via OrderCalcProfit,      |
//| never a hardcoded pip-value formula. Volume is normalised DOWN.  |
//| If even the broker minimum lot would exceed the allowed risk,    |
//| the trade is SKIPPED (essential for ~$10 accounts).              |
//+------------------------------------------------------------------+
#ifndef ALCHEMIST_RISK_MQH
#define ALCHEMIST_RISK_MQH

#include <Alchemist/Logger.mqh>

class CRiskManager
  {
private:
   string            m_symbol;
   CLogger          *m_log;

   ENUM_RISK_MODE    m_mode;
   double            m_risk_percent;
   double            m_fixed_money;
   double            m_fixed_lot;
   double            m_max_allowed_risk_percent;
   double            m_commission_per_lot;      // estimated round-turn, account ccy
   double            m_max_overshoot_percent;   // tolerated overshoot after rounding
   bool              m_skip_if_min_lot_exceeds_risk;

public:
                     CRiskManager(void) : m_log(NULL), m_mode(RISK_PERCENT_EQUITY),
                                          m_risk_percent(0.5), m_fixed_money(1.0),
                                          m_fixed_lot(0.01),
                                          m_max_allowed_risk_percent(1.0),
                                          m_commission_per_lot(0.0),
                                          m_max_overshoot_percent(5.0),
                                          m_skip_if_min_lot_exceeds_risk(true) {}

   void              Configure(const string symbol, CLogger *log,
                               const ENUM_RISK_MODE mode, const double risk_percent,
                               const double fixed_money, const double fixed_lot,
                               const double max_allowed_risk_percent,
                               const double commission_per_lot,
                               const double max_overshoot_percent,
                               const bool skip_if_min_lot_exceeds_risk)
     {
      m_symbol                       = symbol;
      m_log                          = log;
      m_mode                         = mode;
      m_risk_percent                 = risk_percent;
      m_fixed_money                  = fixed_money;
      m_fixed_lot                    = fixed_lot;
      m_max_allowed_risk_percent     = max_allowed_risk_percent;
      m_commission_per_lot           = commission_per_lot;
      m_max_overshoot_percent        = max_overshoot_percent;
      m_skip_if_min_lot_exceeds_risk = skip_if_min_lot_exceeds_risk;
     }

   double            DesiredRiskMoney(void) const
     {
      switch(m_mode)
        {
         case RISK_PERCENT_EQUITY:  return AccountInfoDouble(ACCOUNT_EQUITY)  * m_risk_percent / 100.0;
         case RISK_PERCENT_BALANCE: return AccountInfoDouble(ACCOUNT_BALANCE) * m_risk_percent / 100.0;
         case RISK_FIXED_MONEY:     return m_fixed_money;
         case RISK_FIXED_LOT:       return 0.0; // no monetary target
        }
      return 0.0;
     }

   // Expected loss (account currency, positive number) for `volume` between
   // entry and sl, including estimated commission. False on calc failure.
   bool              ExpectedLoss(const bool is_buy, const double volume,
                                  const double entry, const double sl, double &loss) const
     {
      double p = 0.0;
      if(!OrderCalcProfit(is_buy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL,
                          m_symbol, volume, entry, sl, p))
         return false;
      loss = -p + m_commission_per_lot * volume;
      return (loss > 0.0);
     }

   // Main sizing routine. Returns REJ_NONE and a valid volume, or a
   // rejection code with volume = 0.
   // risk_multiplier (V2): transparent per-family scaling of the desired
   // risk money (e.g. lower risk for countertrend intraday setups). The
   // scaled risk is still hard-capped by MaximumAllowedRiskPercent - a
   // multiplier can never raise effective risk past the absolute ceiling.
   ENUM_REJECT_CODE  CalculateVolume(const bool is_buy, const double entry, const double sl,
                                     double &volume, double &expected_loss, double &risk_money,
                                     const double risk_multiplier = 1.0)
     {
      volume = 0.0;
      expected_loss = 0.0;
      risk_money = DesiredRiskMoney();
      if(risk_multiplier > 0.0 && risk_multiplier != 1.0)
        {
         risk_money *= risk_multiplier;
         const double eq = AccountInfoDouble(ACCOUNT_EQUITY);
         if(eq > 0 && m_max_allowed_risk_percent > 0)
            risk_money = MathMin(risk_money, eq * m_max_allowed_risk_percent / 100.0);
        }

      const double vmin = SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_MIN);
      const double vmax = SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_MAX);
      const double step = SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_STEP);

      if(m_mode == RISK_FIXED_LOT)
        {
         volume = AlchNormalizeVolumeDownEx(m_fixed_lot, vmin, vmax, step);
         if(volume <= 0.0) return REJ_VOLUME_BELOW_MINIMUM;
         if(!ExpectedLoss(is_buy, volume, entry, sl, expected_loss))
            return REJ_MARGIN_CALC_FAILED;
         // guard: even fixed lot must respect the absolute risk ceiling
         const double equity = AccountInfoDouble(ACCOUNT_EQUITY);
         if(equity > 0 && expected_loss > equity * m_max_allowed_risk_percent / 100.0)
            return REJ_RISK_TOO_HIGH;
         return REJ_NONE;
        }

      if(risk_money <= 0.0) return REJ_RISK_TOO_HIGH;

      //--- reference loss for 1.0 lot (loss scales linearly with volume)
      double loss_per_lot = 0.0;
      if(!ExpectedLoss(is_buy, 1.0, entry, sl, loss_per_lot) || loss_per_lot <= 0.0)
         return REJ_MARGIN_CALC_FAILED;

      const double raw = risk_money / loss_per_lot;
      volume = AlchNormalizeVolumeDownEx(raw, vmin, vmax, step);

      const double tolerance = risk_money * (1.0 + m_max_overshoot_percent / 100.0);

      if(volume <= 0.0)
        {
         // raw volume below broker minimum: may the minimum be used?
         if(vmin <= 0.0) return REJ_VOLUME_BELOW_MINIMUM;
         double min_loss = 0.0;
         if(!ExpectedLoss(is_buy, vmin, entry, sl, min_loss))
            return REJ_MARGIN_CALC_FAILED;
         if(min_loss <= tolerance)
           {
            volume = vmin;
            expected_loss = min_loss;
            return REJ_NONE;
           }
         if(m_skip_if_min_lot_exceeds_risk)
           {
            if(m_log != NULL)
               m_log.Info(StringFormat(
                  "Skip: broker min lot %.2f would risk %.2f > allowed %.2f",
                  vmin, min_loss, tolerance));
            volume = 0.0;
            return REJ_MINIMUM_LOT_EXCEEDS_RISK;
           }
         // explicit user override (SkipIfMinimumLotExceedsRisk=false):
         // still bounded by the absolute ceiling
         const double equity = AccountInfoDouble(ACCOUNT_EQUITY);
         if(equity > 0 && min_loss > equity * m_max_allowed_risk_percent / 100.0)
            return REJ_RISK_TOO_HIGH;
         volume = vmin;
         expected_loss = min_loss;
         return REJ_NONE;
        }

      //--- recalculate actual loss for the normalised volume
      if(!ExpectedLoss(is_buy, volume, entry, sl, expected_loss))
         return REJ_MARGIN_CALC_FAILED;
      if(expected_loss > tolerance)
         return REJ_RISK_TOO_HIGH; // should not happen after down-rounding

      return REJ_NONE;
     }

   // Total open risk (entry->SL loss) of this EA's positions, as % of equity.
   double            OpenRiskPercent(const long magic) const
     {
      double total = 0.0;
      for(int i = PositionsTotal() - 1; i >= 0; --i)
        {
         const ulong ticket = PositionGetTicket(i);
         if(ticket == 0) continue;
         if(PositionGetInteger(POSITION_MAGIC) != magic) continue;
         const string sym = PositionGetString(POSITION_SYMBOL);
         const double sl  = PositionGetDouble(POSITION_SL);
         if(sl <= 0.0) continue;
         const double open  = PositionGetDouble(POSITION_PRICE_OPEN);
         const double vol   = PositionGetDouble(POSITION_VOLUME);
         const bool is_buy  = ((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
         double p = 0.0;
         if(OrderCalcProfit(is_buy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL, sym, vol, open, sl, p))
            if(p < 0) total += -p;
        }
      const double equity = AccountInfoDouble(ACCOUNT_EQUITY);
      return (equity > 0 ? total / equity * 100.0 : 0.0);
     }
  };

#endif // ALCHEMIST_RISK_MQH
