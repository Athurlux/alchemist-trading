//+------------------------------------------------------------------+
//| BrokerValidator.mqh - pre-trade broker/symbol validation         |
//+------------------------------------------------------------------+
#ifndef ALCHEMIST_BROKERVALIDATOR_MQH
#define ALCHEMIST_BROKERVALIDATOR_MQH

#include <Alchemist/Logger.mqh>

class CBrokerValidator
  {
private:
   string            m_symbol;
   CLogger          *m_log;

   double            m_max_spread_points;         // 0 = disabled
   double            m_max_spread_frac_of_stop;   // 0 = disabled
   double            m_min_free_margin_after_pct; // of equity
   double            m_max_margin_usage_pct;
   bool              m_reject_on_margin_calc_fail;

public:
                     CBrokerValidator(void) : m_log(NULL),
                                              m_max_spread_points(0),
                                              m_max_spread_frac_of_stop(0.25),
                                              m_min_free_margin_after_pct(50.0),
                                              m_max_margin_usage_pct(50.0),
                                              m_reject_on_margin_calc_fail(true) {}

   void              Configure(const string symbol, CLogger *log,
                               const double max_spread_points,
                               const double max_spread_frac_of_stop,
                               const double min_free_margin_after_pct,
                               const double max_margin_usage_pct,
                               const bool reject_on_margin_calc_fail)
     {
      m_symbol                     = symbol;
      m_log                        = log;
      m_max_spread_points          = max_spread_points;
      m_max_spread_frac_of_stop    = max_spread_frac_of_stop;
      m_min_free_margin_after_pct  = min_free_margin_after_pct;
      m_max_margin_usage_pct       = max_margin_usage_pct;
      m_reject_on_margin_calc_fail = reject_on_margin_calc_fail;
     }

   double            SpreadPoints(void) const
     {
      const double pt = SymbolInfoDouble(m_symbol, SYMBOL_POINT);
      if(pt <= 0) return 0;
      return (SymbolInfoDouble(m_symbol, SYMBOL_ASK) -
              SymbolInfoDouble(m_symbol, SYMBOL_BID)) / pt;
     }

   // Pick a supported filling mode for the symbol.
   ENUM_ORDER_TYPE_FILLING PickFilling(void) const
     {
      const long flags = SymbolInfoInteger(m_symbol, SYMBOL_FILLING_MODE);
      if((flags & SYMBOL_FILLING_FOK) != 0) return ORDER_FILLING_FOK;
      if((flags & SYMBOL_FILLING_IOC) != 0) return ORDER_FILLING_IOC;
      return ORDER_FILLING_RETURN;
     }

   // Full pre-trade validation. entry=0 means market order (uses live price).
   ENUM_REJECT_CODE  Validate(const bool is_buy, double entry, const double sl,
                              const double tp, const double volume, string &detail)
     {
      detail = "";
      //--- terminal / account / symbol trade permissions
      if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED))
        { detail = "terminal autotrading disabled"; return REJ_TRADING_DISABLED; }
      if(!MQLInfoInteger(MQL_TRADE_ALLOWED))
        { detail = "EA trading not allowed"; return REJ_TRADING_DISABLED; }
      if(!AccountInfoInteger(ACCOUNT_TRADE_ALLOWED))
        { detail = "account trading disabled"; return REJ_TRADING_DISABLED; }
      if(!AccountInfoInteger(ACCOUNT_TRADE_EXPERT))
        { detail = "expert trading disabled on account"; return REJ_TRADING_DISABLED; }
      const long trade_mode = SymbolInfoInteger(m_symbol, SYMBOL_TRADE_MODE);
      if(trade_mode == SYMBOL_TRADE_MODE_DISABLED)
        { detail = "symbol trading disabled"; return REJ_TRADING_DISABLED; }
      if(trade_mode == SYMBOL_TRADE_MODE_CLOSEONLY)
        { detail = "symbol is close-only"; return REJ_TRADING_DISABLED; }
      if(is_buy && trade_mode == SYMBOL_TRADE_MODE_SHORTONLY)
        { detail = "symbol short-only"; return REJ_TRADING_DISABLED; }
      if(!is_buy && trade_mode == SYMBOL_TRADE_MODE_LONGONLY)
        { detail = "symbol long-only"; return REJ_TRADING_DISABLED; }

      //--- prices present (market open enough to quote)
      const double bid = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      const double ask = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      if(bid <= 0.0 || ask <= 0.0)
        { detail = "no valid bid/ask"; return REJ_MARKET_CLOSED; }

      const double pt = SymbolInfoDouble(m_symbol, SYMBOL_POINT);
      const double spread_pts = SpreadPoints();

      //--- spread checks (fixed and relative-to-stop)
      if(m_max_spread_points > 0 && spread_pts > m_max_spread_points)
        {
         detail = StringFormat("spread %.1f > max %.1f pts", spread_pts, m_max_spread_points);
         return REJ_SPREAD_TOO_HIGH;
        }
      const double ref_entry = (entry > 0.0 ? entry : (is_buy ? ask : bid));
      const double stop_pts = MathAbs(ref_entry - sl) / pt;
      if(m_max_spread_frac_of_stop > 0 && stop_pts > 0 &&
         spread_pts > stop_pts * m_max_spread_frac_of_stop)
        {
         detail = StringFormat("spread %.1f pts > %.0f%% of stop %.1f pts",
                               spread_pts, m_max_spread_frac_of_stop * 100.0, stop_pts);
         return REJ_SPREAD_TOO_HIGH;
        }

      //--- stop level / freeze level
      const double stops_level  = (double)SymbolInfoInteger(m_symbol, SYMBOL_TRADE_STOPS_LEVEL)  * pt;
      const double freeze_level = (double)SymbolInfoInteger(m_symbol, SYMBOL_TRADE_FREEZE_LEVEL) * pt;
      const double min_dist = MathMax(stops_level, freeze_level);
      if(sl > 0.0 && MathAbs(ref_entry - sl) < min_dist)
        {
         detail = StringFormat("stop distance %.5f < broker minimum %.5f",
                               MathAbs(ref_entry - sl), min_dist);
         return REJ_STOP_TOO_CLOSE;
        }
      if(tp > 0.0 && MathAbs(ref_entry - tp) < min_dist)
        {
         detail = "target closer than broker stop level";
         return REJ_STOP_TOO_CLOSE;
        }
      // sanity of sides
      if(sl > 0.0 && ((is_buy && sl >= ref_entry) || (!is_buy && sl <= ref_entry)))
        { detail = "stop on wrong side of entry"; return REJ_STOP_TOO_CLOSE; }

      //--- volume
      const double vmin = SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_MIN);
      const double vmax = SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_MAX);
      if(volume < vmin - 1e-12 || (vmax > 0 && volume > vmax + 1e-12))
        {
         detail = StringFormat("volume %.2f outside [%.2f..%.2f]", volume, vmin, vmax);
         return REJ_VOLUME_BELOW_MINIMUM;
        }
      const double vlimit = SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_LIMIT);
      if(vlimit > 0)
        {
         double open_vol = 0.0;
         for(int i = PositionsTotal() - 1; i >= 0; --i)
           {
            const ulong ticket = PositionGetTicket(i);
            if(ticket == 0) continue;
            if(PositionGetString(POSITION_SYMBOL) == m_symbol)
               open_vol += PositionGetDouble(POSITION_VOLUME);
           }
         if(open_vol + volume > vlimit + 1e-12)
           {
            detail = StringFormat("volume limit: open %.2f + new %.2f > %.2f",
                                  open_vol, volume, vlimit);
            return REJ_VOLUME_BELOW_MINIMUM;
           }
        }

      //--- margin
      double margin = 0.0;
      const double px = (entry > 0.0 ? entry : (is_buy ? ask : bid));
      if(!OrderCalcMargin(is_buy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL,
                          m_symbol, volume, px, margin))
        {
         detail = "OrderCalcMargin failed err=" + (string)GetLastError();
         return (m_reject_on_margin_calc_fail ? REJ_MARGIN_CALC_FAILED : REJ_NONE);
        }
      const double free   = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
      const double equity = AccountInfoDouble(ACCOUNT_EQUITY);
      if(margin > free)
        {
         detail = StringFormat("margin %.2f > free %.2f", margin, free);
         return REJ_INSUFFICIENT_MARGIN;
        }
      if(equity > 0 && m_min_free_margin_after_pct > 0 &&
         (free - margin) < equity * m_min_free_margin_after_pct / 100.0)
        {
         detail = StringFormat("free margin after trade %.2f < %.0f%% of equity",
                               free - margin, m_min_free_margin_after_pct);
         return REJ_INSUFFICIENT_MARGIN;
        }
      if(equity > 0 && m_max_margin_usage_pct > 0)
        {
         const double used = AccountInfoDouble(ACCOUNT_MARGIN) + margin;
         if(used > equity * m_max_margin_usage_pct / 100.0)
           {
            detail = StringFormat("margin usage %.2f > %.0f%% of equity",
                                  used, m_max_margin_usage_pct);
            return REJ_INSUFFICIENT_MARGIN;
           }
        }
      return REJ_NONE;
     }
  };

#endif // ALCHEMIST_BROKERVALIDATOR_MQH
