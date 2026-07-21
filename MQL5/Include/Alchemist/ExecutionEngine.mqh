//+------------------------------------------------------------------+
//| ExecutionEngine.mqh - idempotent order submission with bounded   |
//| retries; retcodes always inspected; OnTradeTransaction feeds     |
//| actual server-side events back through NoteTransaction().        |
//+------------------------------------------------------------------+
#ifndef ALCHEMIST_EXECUTION_MQH
#define ALCHEMIST_EXECUTION_MQH

#include <Trade/Trade.mqh>
#include <Alchemist/BrokerValidator.mqh>

struct ExecutionResult
  {
   bool              ok;
   uint              retcode;
   ulong             order_ticket;
   ulong             deal_ticket;
   double            requested_price;
   double            executed_price;
   double            requested_volume;
   double            executed_volume;
   string            broker_comment;
   int               attempts;

   void              Reset(void)
     {
      ok = false; retcode = 0; order_ticket = 0; deal_ticket = 0;
      requested_price = 0; executed_price = 0;
      requested_volume = 0; executed_volume = 0;
      broker_comment = ""; attempts = 0;
     }
  };

class CExecutionEngine
  {
private:
   CTrade            m_trade;
   string            m_symbol;
   long              m_magic;
   CLogger          *m_log;
   CBrokerValidator *m_validator;

   int               m_max_retries;
   int               m_retry_delay_ms;
   int               m_deviation_points;
   bool              m_dry_run;

   //--- idempotency: setup IDs already submitted
   string            m_submitted_setups[];

   bool              AlreadySubmitted(const string setup_id)
     {
      for(int i = 0; i < ArraySize(m_submitted_setups); ++i)
         if(m_submitted_setups[i] == setup_id) return true;
      return false;
     }
   void              RememberSetup(const string setup_id)
     {
      const int n = ArraySize(m_submitted_setups);
      ArrayResize(m_submitted_setups, n + 1);
      m_submitted_setups[n] = setup_id;
      if(ArraySize(m_submitted_setups) > 100)
        {
         for(int i = 0; i < 99; ++i)
            m_submitted_setups[i] = m_submitted_setups[i + 1];
         ArrayResize(m_submitted_setups, 100);
        }
     }

   static bool       IsRetryable(const uint retcode)
     {
      return (retcode == TRADE_RETCODE_REQUOTE ||
              retcode == TRADE_RETCODE_PRICE_CHANGED ||
              retcode == TRADE_RETCODE_PRICE_OFF ||
              retcode == TRADE_RETCODE_TIMEOUT ||
              retcode == TRADE_RETCODE_CONNECTION);
     }

   void              LogResult(const string action, const string setup_id, const ExecutionResult &res)
     {
      if(m_log == NULL) return;
      m_log.Info(StringFormat(
         "%s setup=%s ok=%s retcode=%u order=%I64u deal=%I64u req_px=%.5f exec_px=%.5f req_vol=%.2f exec_vol=%.2f attempts=%d comment='%s'",
         action, setup_id, res.ok ? "yes" : "no", res.retcode,
         res.order_ticket, res.deal_ticket, res.requested_price, res.executed_price,
         res.requested_volume, res.executed_volume, res.attempts, res.broker_comment));
     }

public:
                     CExecutionEngine(void) : m_magic(0), m_log(NULL), m_validator(NULL),
                                              m_max_retries(3), m_retry_delay_ms(500),
                                              m_deviation_points(20), m_dry_run(false) {}

   void              Configure(const string symbol, const long magic, CLogger *log,
                               CBrokerValidator *validator,
                               const int max_retries, const int retry_delay_ms,
                               const int deviation_points, const bool dry_run)
     {
      m_symbol          = symbol;
      m_magic           = magic;
      m_log             = log;
      m_validator       = validator;
      m_max_retries     = MathMax(0, max_retries);
      m_retry_delay_ms  = MathMax(0, retry_delay_ms);
      m_deviation_points= deviation_points;
      m_dry_run         = dry_run;

      m_trade.SetExpertMagicNumber(magic);
      m_trade.SetDeviationInPoints(deviation_points);
      m_trade.SetTypeFilling(validator != NULL ? validator.PickFilling() : ORDER_FILLING_FOK);
      m_trade.SetAsyncMode(false);   // synchronous by design (see docs)
     }

   long              Magic(void) const { return m_magic; }

   // Market order with SL/TP, bounded retry on transient errors only.
   bool              MarketOrder(const bool is_buy, const double volume,
                                 const double sl, const double tp,
                                 const string setup_id, ExecutionResult &res)
     {
      res.Reset();
      if(AlreadySubmitted(setup_id))
        {
         if(m_log != NULL) m_log.Rejection(setup_id, REJ_DUPLICATE_SETUP, "already submitted");
         return false;
        }
      const string comment = StringSubstr("ALCH:" + setup_id, 0, 31);

      if(m_dry_run)
        {
         RememberSetup(setup_id);
         if(m_log != NULL)
            m_log.Info(StringFormat("DRY-RUN market %s vol=%.2f sl=%.5f tp=%.5f setup=%s",
                       is_buy ? "BUY" : "SELL", volume, sl, tp, setup_id));
         res.ok = true;
         return true;
        }

      RememberSetup(setup_id); // remember BEFORE sending: never double-send
      for(int attempt = 0; attempt <= m_max_retries; ++attempt)
        {
         res.attempts = attempt + 1;
         const double px = is_buy ? SymbolInfoDouble(m_symbol, SYMBOL_ASK)
                                  : SymbolInfoDouble(m_symbol, SYMBOL_BID);
         res.requested_price  = px;
         res.requested_volume = volume;
         const bool sent = is_buy
            ? m_trade.Buy(volume, m_symbol, 0.0, sl, tp, comment)
            : m_trade.Sell(volume, m_symbol, 0.0, sl, tp, comment);
         res.retcode        = m_trade.ResultRetcode();
         res.order_ticket   = m_trade.ResultOrder();
         res.deal_ticket    = m_trade.ResultDeal();
         res.executed_price = m_trade.ResultPrice();
         res.executed_volume= m_trade.ResultVolume();
         res.broker_comment = m_trade.ResultRetcodeDescription();
         res.ok = (sent && (res.retcode == TRADE_RETCODE_DONE ||
                            res.retcode == TRADE_RETCODE_DONE_PARTIAL ||
                            res.retcode == TRADE_RETCODE_PLACED));
         LogResult("MARKET", setup_id, res);
         if(res.ok) return true;
         if(!IsRetryable(res.retcode)) return false;
         if(attempt < m_max_retries) Sleep(m_retry_delay_ms);
        }
      return false;
     }

   // Pending limit order.
   bool              LimitOrder(const bool is_buy, const double volume, const double price,
                                const double sl, const double tp, const datetime expiry,
                                const string setup_id, ExecutionResult &res)
     {
      res.Reset();
      if(AlreadySubmitted(setup_id))
        {
         if(m_log != NULL) m_log.Rejection(setup_id, REJ_DUPLICATE_SETUP, "already submitted");
         return false;
        }
      const string comment = StringSubstr("ALCH:" + setup_id, 0, 31);
      if(m_dry_run)
        {
         RememberSetup(setup_id);
         if(m_log != NULL)
            m_log.Info(StringFormat("DRY-RUN limit %s vol=%.2f px=%.5f sl=%.5f tp=%.5f setup=%s",
                       is_buy ? "BUY" : "SELL", volume, price, sl, tp, setup_id));
         res.ok = true;
         return true;
        }
      RememberSetup(setup_id);
      const ENUM_ORDER_TYPE_TIME time_type = (expiry > 0 ? ORDER_TIME_SPECIFIED : ORDER_TIME_GTC);
      const bool sent = is_buy
         ? m_trade.BuyLimit(volume, price, m_symbol, sl, tp, time_type, expiry, comment)
         : m_trade.SellLimit(volume, price, m_symbol, sl, tp, time_type, expiry, comment);
      res.attempts       = 1;
      res.requested_price  = price;
      res.requested_volume = volume;
      res.retcode        = m_trade.ResultRetcode();
      res.order_ticket   = m_trade.ResultOrder();
      res.broker_comment = m_trade.ResultRetcodeDescription();
      res.ok = (sent && (res.retcode == TRADE_RETCODE_DONE ||
                         res.retcode == TRADE_RETCODE_PLACED));
      LogResult("LIMIT", setup_id, res);
      return res.ok;
     }

   bool              ModifyPosition(const ulong ticket, const double sl, const double tp)
     {
      if(!PositionSelectByTicket(ticket)) return false;
      if(PositionGetInteger(POSITION_MAGIC) != m_magic) return false; // never touch foreign
      const bool ok = m_trade.PositionModify(ticket, sl, tp);
      if(!ok && m_log != NULL)
         m_log.Warn(StringFormat("PositionModify %I64u failed: %u %s", ticket,
                    m_trade.ResultRetcode(), m_trade.ResultRetcodeDescription()));
      return ok;
     }

   bool              ClosePosition(const ulong ticket)
     {
      if(!PositionSelectByTicket(ticket)) return false;
      if(PositionGetInteger(POSITION_MAGIC) != m_magic) return false;
      const bool ok = m_trade.PositionClose(ticket, m_deviation_points);
      if(!ok && m_log != NULL)
         m_log.Warn(StringFormat("PositionClose %I64u failed: %u %s", ticket,
                    m_trade.ResultRetcode(), m_trade.ResultRetcodeDescription()));
      return ok;
     }

   bool              ClosePartial(const ulong ticket, const double volume)
     {
      if(!PositionSelectByTicket(ticket)) return false;
      if(PositionGetInteger(POSITION_MAGIC) != m_magic) return false;
      const bool ok = m_trade.PositionClosePartial(ticket, volume, m_deviation_points);
      if(!ok && m_log != NULL)
         m_log.Warn(StringFormat("PositionClosePartial %I64u vol=%.2f failed: %u %s",
                    ticket, volume, m_trade.ResultRetcode(), m_trade.ResultRetcodeDescription()));
      return ok;
     }

   bool              CancelOrder(const ulong ticket)
     {
      if(!OrderSelect(ticket)) return false;
      if(OrderGetInteger(ORDER_MAGIC) != m_magic) return false;
      const bool ok = m_trade.OrderDelete(ticket);
      if(!ok && m_log != NULL)
         m_log.Warn(StringFormat("OrderDelete %I64u failed: %u", ticket, m_trade.ResultRetcode()));
      return ok;
     }

   // Close all positions / cancel all pendings belonging to this EA+symbol.
   void              CloseAllOwn(void)
     {
      for(int i = PositionsTotal() - 1; i >= 0; --i)
        {
         const ulong ticket = PositionGetTicket(i);
         if(ticket == 0) continue;
         if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;
         if(PositionGetString(POSITION_SYMBOL) != m_symbol) continue;
         ClosePosition(ticket);
        }
     }
   void              CancelAllOwn(void)
     {
      for(int i = OrdersTotal() - 1; i >= 0; --i)
        {
         const ulong ticket = OrderGetTicket(i);
         if(ticket == 0) continue;
         if(OrderGetInteger(ORDER_MAGIC) != m_magic) continue;
         if(OrderGetString(ORDER_SYMBOL) != m_symbol) continue;
         CancelOrder(ticket);
        }
     }
  };

#endif // ALCHEMIST_EXECUTION_MQH
