//+------------------------------------------------------------------+
//| AccountProtection.mqh - daily/weekly loss limits, trade counts,  |
//| consecutive losses, drawdown stops. Realised P&L is computed     |
//| from deal history filtered by magic (+symbol), DEAL_ENTRY_OUT    |
//| types only, so deposits/withdrawals/manual trades never count.   |
//+------------------------------------------------------------------+
#ifndef ALCHEMIST_ACCOUNTPROTECTION_MQH
#define ALCHEMIST_ACCOUNTPROTECTION_MQH

#include <Alchemist/SessionEngine.mqh>
#include <Alchemist/RiskManager.mqh>

class CAccountProtection
  {
private:
   string            m_symbol;
   long              m_magic;
   CLogger          *m_log;
   CSessionEngine   *m_session;
   CRiskManager     *m_risk;

   int               m_max_trades_per_day;
   int               m_max_trades_per_session;
   int               m_max_consecutive_losses;
   int               m_cooldown_bars_after_loss;
   int               m_cooldown_minutes_after_loss;
   int               m_entry_tf_seconds;   // for bar-based cooldown
   double            m_daily_loss_limit_pct;
   double            m_daily_loss_limit_money;
   double            m_weekly_loss_limit_pct;
   double            m_max_equity_dd_pct;
   double            m_max_open_risk_pct;
   double            m_stop_after_daily_profit_pct;
   bool              m_close_positions_at_equity_stop;
   bool              m_disable_new_at_equity_stop;
   bool              m_per_symbol_pnl;   // filter history P&L by symbol too

   //--- persisted anchors (via StateStore)
   datetime          m_day_anchor;
   datetime          m_week_anchor;
   double            m_day_start_equity;
   double            m_week_start_equity;
   double            m_equity_peak;
   datetime          m_last_loss_time;
   bool              m_locked_today;
   bool              m_locked_week;
   bool              m_equity_stop_hit;
   string            m_lock_reason;

   void              RollAnchors(void)
     {
      const datetime day  = m_session.StrategyDayStart();
      const datetime week = m_session.StrategyWeekStart();
      if(day != m_day_anchor)
        {
         m_day_anchor       = day;
         m_day_start_equity = AccountInfoDouble(ACCOUNT_EQUITY);
         m_locked_today     = false;
         if(m_lock_reason != "" && !m_locked_week && !m_equity_stop_hit) m_lock_reason = "";
         if(m_log != NULL) m_log.Info("New strategy day: counters reset");
        }
      if(week != m_week_anchor)
        {
         m_week_anchor       = week;
         m_week_start_equity = AccountInfoDouble(ACCOUNT_EQUITY);
         m_locked_week       = false;
        }
      const double eq = AccountInfoDouble(ACCOUNT_EQUITY);
      if(eq > m_equity_peak) m_equity_peak = eq;
     }

   // Sum realised P&L (profit+swap+commission) of this EA's deals since `from`.
   double            RealisedPnLSince(const datetime from_strategy)
     {
      const datetime from_server = m_session.StrategyToServer(from_strategy);
      if(!HistorySelect(from_server, TimeCurrent() + 60)) return 0.0;
      double total = 0.0;
      const int deals = HistoryDealsTotal();
      for(int i = 0; i < deals; ++i)
        {
         const ulong ticket = HistoryDealGetTicket(i);
         if(ticket == 0) continue;
         if(HistoryDealGetInteger(ticket, DEAL_MAGIC) != m_magic) continue;
         if(m_per_symbol_pnl &&
            HistoryDealGetString(ticket, DEAL_SYMBOL) != m_symbol) continue;
         const ENUM_DEAL_ENTRY entry = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(ticket, DEAL_ENTRY);
         if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY && entry != DEAL_ENTRY_INOUT)
            continue;
         total += HistoryDealGetDouble(ticket, DEAL_PROFIT)
                + HistoryDealGetDouble(ticket, DEAL_SWAP)
                + HistoryDealGetDouble(ticket, DEAL_COMMISSION);
        }
      return total;
     }

   int               EntriesSince(const datetime from_strategy)
     {
      const datetime from_server = m_session.StrategyToServer(from_strategy);
      if(!HistorySelect(from_server, TimeCurrent() + 60)) return 0;
      int count = 0;
      const int deals = HistoryDealsTotal();
      for(int i = 0; i < deals; ++i)
        {
         const ulong ticket = HistoryDealGetTicket(i);
         if(ticket == 0) continue;
         if(HistoryDealGetInteger(ticket, DEAL_MAGIC) != m_magic) continue;
         if(HistoryDealGetString(ticket, DEAL_SYMBOL) != m_symbol) continue;
         if((ENUM_DEAL_ENTRY)HistoryDealGetInteger(ticket, DEAL_ENTRY) == DEAL_ENTRY_IN)
            ++count;
        }
      return count;
     }

   int               ConsecutiveLosses(void)
     {
      if(!HistorySelect(0, TimeCurrent() + 60)) return 0;
      int losses = 0;
      const int deals = HistoryDealsTotal();
      for(int i = deals - 1; i >= 0; --i)
        {
         const ulong ticket = HistoryDealGetTicket(i);
         if(ticket == 0) continue;
         if(HistoryDealGetInteger(ticket, DEAL_MAGIC) != m_magic) continue;
         if(HistoryDealGetString(ticket, DEAL_SYMBOL) != m_symbol) continue;
         const ENUM_DEAL_ENTRY entry = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(ticket, DEAL_ENTRY);
         if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY) continue;
         const double pnl = HistoryDealGetDouble(ticket, DEAL_PROFIT)
                          + HistoryDealGetDouble(ticket, DEAL_SWAP)
                          + HistoryDealGetDouble(ticket, DEAL_COMMISSION);
         if(pnl < 0)
           {
            ++losses;
            m_last_loss_time = (datetime)HistoryDealGetInteger(ticket, DEAL_TIME);
           }
         else
            break;
        }
      return losses;
     }

public:
                     CAccountProtection(void) : m_magic(0), m_log(NULL), m_session(NULL),
                                                m_risk(NULL),
                                                m_max_trades_per_day(2),
                                                m_max_trades_per_session(1),
                                                m_max_consecutive_losses(3),
                                                m_cooldown_bars_after_loss(0),
                                                m_cooldown_minutes_after_loss(30),
                                                m_entry_tf_seconds(300),
                                                m_daily_loss_limit_pct(2.0),
                                                m_daily_loss_limit_money(0.0),
                                                m_weekly_loss_limit_pct(4.0),
                                                m_max_equity_dd_pct(10.0),
                                                m_max_open_risk_pct(1.0),
                                                m_stop_after_daily_profit_pct(0.0),
                                                m_close_positions_at_equity_stop(false),
                                                m_disable_new_at_equity_stop(true),
                                                m_per_symbol_pnl(true),
                                                m_day_anchor(0), m_week_anchor(0),
                                                m_day_start_equity(0), m_week_start_equity(0),
                                                m_equity_peak(0), m_last_loss_time(0),
                                                m_locked_today(false), m_locked_week(false),
                                                m_equity_stop_hit(false), m_lock_reason("") {}

   void              Configure(const string symbol, const long magic, CLogger *log,
                               CSessionEngine *session, CRiskManager *risk,
                               const int max_trades_per_day, const int max_trades_per_session,
                               const int max_consecutive_losses,
                               const int cooldown_bars, const int cooldown_minutes,
                               const double daily_loss_pct, const double daily_loss_money,
                               const double weekly_loss_pct, const double max_equity_dd_pct,
                               const double max_open_risk_pct,
                               const double stop_after_daily_profit_pct,
                               const bool close_positions_at_equity_stop,
                               const bool disable_new_at_equity_stop,
                               const bool per_symbol_pnl,
                               const int entry_tf_seconds)
     {
      m_symbol = symbol;
      m_magic  = magic;
      m_log    = log;
      m_session= session;
      m_risk   = risk;
      m_max_trades_per_day     = max_trades_per_day;
      m_max_trades_per_session = max_trades_per_session;
      m_max_consecutive_losses = max_consecutive_losses;
      m_cooldown_bars_after_loss    = cooldown_bars;
      m_cooldown_minutes_after_loss = cooldown_minutes;
      m_daily_loss_limit_pct   = daily_loss_pct;
      m_daily_loss_limit_money = daily_loss_money;
      m_weekly_loss_limit_pct  = weekly_loss_pct;
      m_max_equity_dd_pct      = max_equity_dd_pct;
      m_max_open_risk_pct      = max_open_risk_pct;
      m_stop_after_daily_profit_pct = stop_after_daily_profit_pct;
      m_close_positions_at_equity_stop = close_positions_at_equity_stop;
      m_disable_new_at_equity_stop     = disable_new_at_equity_stop;
      m_per_symbol_pnl = per_symbol_pnl;
      m_entry_tf_seconds = MathMax(60, entry_tf_seconds);
     }

   double            DailyPnL(void)  { return RealisedPnLSince(m_session.StrategyDayStart()); }
   double            WeeklyPnL(void) { return RealisedPnLSince(m_session.StrategyWeekStart()); }
   int               TradesToday(void) { return EntriesSince(m_session.StrategyDayStart()); }
   string            LockReason(void) const { return m_lock_reason; }
   bool              EquityStopHit(void) const { return m_equity_stop_hit; }

   //--- state persistence hooks
   void              SaveTo(double &day_eq, double &week_eq, double &peak,
                            datetime &day_a, datetime &week_a) const
     {
      day_eq = m_day_start_equity; week_eq = m_week_start_equity;
      peak = m_equity_peak; day_a = m_day_anchor; week_a = m_week_anchor;
     }
   void              RestoreFrom(const double day_eq, const double week_eq, const double peak,
                                 const datetime day_a, const datetime week_a)
     {
      // only restore when anchors still match the current day/week
      if(day_a == m_session.StrategyDayStart() && day_eq > 0)
        { m_day_start_equity = day_eq; m_day_anchor = day_a; }
      if(week_a == m_session.StrategyWeekStart() && week_eq > 0)
        { m_week_start_equity = week_eq; m_week_anchor = week_a; }
      if(peak > 0) m_equity_peak = peak;
     }

   // Whether the equity stop demands closing positions right now.
   bool              ShouldFlatten(void)
     {
      return (m_equity_stop_hit && m_close_positions_at_equity_stop);
     }

   // Main gate. Returns REJ_NONE when a new trade may be opened.
   ENUM_REJECT_CODE  CanOpenNewTrade(string &detail)
     {
      detail = "";
      RollAnchors();
      const double equity = AccountInfoDouble(ACCOUNT_EQUITY);

      //--- equity drawdown stop (from peak)
      if(m_max_equity_dd_pct > 0 && m_equity_peak > 0)
        {
         const double dd_pct = (m_equity_peak - equity) / m_equity_peak * 100.0;
         if(dd_pct >= m_max_equity_dd_pct)
           {
            m_equity_stop_hit = true;
            m_lock_reason = StringFormat("equity drawdown %.1f%% >= %.1f%%", dd_pct, m_max_equity_dd_pct);
            if(m_disable_new_at_equity_stop)
              { detail = m_lock_reason; return REJ_EQUITY_PROTECTION; }
           }
        }

      //--- daily loss limits
      const double day_pnl = DailyPnL();
      if(m_daily_loss_limit_pct > 0 && m_day_start_equity > 0 &&
         -day_pnl >= m_day_start_equity * m_daily_loss_limit_pct / 100.0)
        {
         m_locked_today = true;
         m_lock_reason = StringFormat("daily loss %.2f hit %.1f%% limit", -day_pnl, m_daily_loss_limit_pct);
         detail = m_lock_reason;
         return REJ_DAILY_LIMIT_REACHED;
        }
      if(m_daily_loss_limit_money > 0 && -day_pnl >= m_daily_loss_limit_money)
        {
         m_locked_today = true;
         m_lock_reason = StringFormat("daily loss %.2f hit money limit %.2f", -day_pnl, m_daily_loss_limit_money);
         detail = m_lock_reason;
         return REJ_DAILY_LIMIT_REACHED;
        }
      //--- daily profit stop (optional "protect the win")
      if(m_stop_after_daily_profit_pct > 0 && m_day_start_equity > 0 &&
         day_pnl >= m_day_start_equity * m_stop_after_daily_profit_pct / 100.0)
        {
         detail = StringFormat("daily profit target %.1f%% reached", m_stop_after_daily_profit_pct);
         return REJ_DAILY_LIMIT_REACHED;
        }

      //--- weekly loss limit
      const double week_pnl = WeeklyPnL();
      if(m_weekly_loss_limit_pct > 0 && m_week_start_equity > 0 &&
         -week_pnl >= m_week_start_equity * m_weekly_loss_limit_pct / 100.0)
        {
         m_locked_week = true;
         m_lock_reason = StringFormat("weekly loss %.2f hit %.1f%% limit", -week_pnl, m_weekly_loss_limit_pct);
         detail = m_lock_reason;
         return REJ_WEEKLY_LIMIT_REACHED;
        }

      //--- trade count limits
      if(m_max_trades_per_day > 0 && TradesToday() >= m_max_trades_per_day)
        {
         detail = StringFormat("max %d trades/day reached", m_max_trades_per_day);
         return REJ_DAILY_LIMIT_REACHED;
        }
      // session count approximated as trades within the current trading window
      // (one window per day in v1) - documented in STRATEGY_ASSUMPTIONS.md.
      if(m_max_trades_per_session > 0 && TradesToday() >= m_max_trades_per_session &&
         m_max_trades_per_session < m_max_trades_per_day)
        {
         detail = StringFormat("max %d trades/session reached", m_max_trades_per_session);
         return REJ_SESSION_TRADE_LIMIT;
        }

      //--- consecutive losses + cooldown
      const int consec = ConsecutiveLosses();
      if(m_max_consecutive_losses > 0 && consec >= m_max_consecutive_losses)
        {
         detail = StringFormat("%d consecutive losses", consec);
         return REJ_CONSECUTIVE_LOSS_LIMIT;
        }
      if(consec > 0 && m_last_loss_time > 0)
        {
         // cooldown = the longer of the minute-based and bar-based settings
         const long cooldown_sec = MathMax((long)m_cooldown_minutes_after_loss * 60,
                                           (long)m_cooldown_bars_after_loss * m_entry_tf_seconds);
         const long since = (long)(TimeCurrent() - m_last_loss_time);
         if(cooldown_sec > 0 && since < cooldown_sec)
           {
            detail = StringFormat("cooldown: %d s left after loss", (int)(cooldown_sec - since));
            return REJ_COOLDOWN;
           }
        }

      //--- open risk cap
      if(m_max_open_risk_pct > 0 && m_risk != NULL)
        {
         const double open_risk = m_risk.OpenRiskPercent(m_magic);
         if(open_risk >= m_max_open_risk_pct)
           {
            detail = StringFormat("open risk %.2f%% >= %.2f%%", open_risk, m_max_open_risk_pct);
            return REJ_OPEN_RISK_LIMIT;
           }
        }
      return REJ_NONE;
     }
  };

#endif // ALCHEMIST_ACCOUNTPROTECTION_MQH
