//+------------------------------------------------------------------+
//| PositionManager.mqh - break-even, trailing, partials, time exits |
//| Manages ONLY positions with this EA's magic number and symbol.   |
//| Stops are only ever moved toward profit (risk never widened).    |
//+------------------------------------------------------------------+
#ifndef ALCHEMIST_POSITIONMANAGER_MQH
#define ALCHEMIST_POSITIONMANAGER_MQH

#include <Alchemist/ExecutionEngine.mqh>
#include <Alchemist/MarketDataService.mqh>
#include <Alchemist/SwingDetector.mqh>

class CPositionManager
  {
private:
   string            m_symbol;
   long              m_magic;
   CLogger          *m_log;
   CExecutionEngine *m_exec;
   CMarketDataService *m_md;
   CSwingDetector   *m_ltf_swings;    // for structure trailing
   ENUM_TIMEFRAMES   m_entry_tf;

   bool              m_use_breakeven;
   double            m_be_trigger_rr;
   double            m_be_lock_rr;
   ENUM_TRAILING_MODE m_trail_mode;
   double            m_trail_start_rr;
   double            m_trail_atr_mult;
   int               m_atr_period;
   bool              m_trail_on_closed_bar_only;
   bool              m_partial_enabled;
   double            m_partial_rr;
   double            m_partial_close_pct;
   int               m_max_duration_bars;
   bool              m_close_at_session_end;
   bool              m_close_on_opposite_shift;

   //--- per-position bookkeeping (initial risk snapshot)
   ulong             m_tickets[];
   double            m_initial_sl[];
   double            m_initial_risk[];   // |entry - initial_sl|
   bool              m_partial_done[];
   bool              m_be_done[];
   double            m_mfe[];            // V2: max favourable excursion (price)
   double            m_mae[];            // V2: max adverse excursion (price)
   datetime          m_last_managed_bar;

   //--- V2: excursions of recently closed positions (ring buffer) ----
   ulong             m_closed_tickets[16];
   double            m_closed_mfe[16];
   double            m_closed_mae[16];
   int               m_closed_next;

   int               FindTicket(const ulong ticket)
     {
      for(int i = 0; i < ArraySize(m_tickets); ++i)
         if(m_tickets[i] == ticket) return i;
      return -1;
     }

   int               Track(const ulong ticket)
     {
      int idx = FindTicket(ticket);
      if(idx >= 0) return idx;
      if(!PositionSelectByTicket(ticket)) return -1;
      idx = ArraySize(m_tickets);
      ArrayResize(m_tickets, idx + 1);
      ArrayResize(m_initial_sl, idx + 1);
      ArrayResize(m_initial_risk, idx + 1);
      ArrayResize(m_partial_done, idx + 1);
      ArrayResize(m_be_done, idx + 1);
      ArrayResize(m_mfe, idx + 1);
      ArrayResize(m_mae, idx + 1);
      m_tickets[idx]      = ticket;
      m_initial_sl[idx]   = PositionGetDouble(POSITION_SL);
      m_initial_risk[idx] = MathAbs(PositionGetDouble(POSITION_PRICE_OPEN) - m_initial_sl[idx]);
      m_partial_done[idx] = false;
      m_be_done[idx]      = false;
      m_mfe[idx]          = 0.0;
      m_mae[idx]          = 0.0;
      return idx;
     }

   void              Untrack(const int idx)
     {
      // preserve final excursions for post-close journaling
      m_closed_tickets[m_closed_next % 16] = m_tickets[idx];
      m_closed_mfe[m_closed_next % 16]     = m_mfe[idx];
      m_closed_mae[m_closed_next % 16]     = m_mae[idx];
      m_closed_next++;
      const int n = ArraySize(m_tickets);
      for(int i = idx; i < n - 1; ++i)
        {
         m_tickets[i]      = m_tickets[i + 1];
         m_initial_sl[i]   = m_initial_sl[i + 1];
         m_initial_risk[i] = m_initial_risk[i + 1];
         m_partial_done[i] = m_partial_done[i + 1];
         m_be_done[i]      = m_be_done[i + 1];
         m_mfe[i]          = m_mfe[i + 1];
         m_mae[i]          = m_mae[i + 1];
        }
      ArrayResize(m_tickets, n - 1);
      ArrayResize(m_initial_sl, n - 1);
      ArrayResize(m_initial_risk, n - 1);
      ArrayResize(m_partial_done, n - 1);
      ArrayResize(m_be_done, n - 1);
      ArrayResize(m_mfe, n - 1);
      ArrayResize(m_mae, n - 1);
     }

   double            CurrentRR(const bool is_buy, const double open, const double risk)
     {
      if(risk <= 0.0) return 0.0;
      const double px = is_buy ? SymbolInfoDouble(m_symbol, SYMBOL_BID)
                               : SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      return (is_buy ? (px - open) : (open - px)) / risk;
     }

public:
                     CPositionManager(void) : m_magic(0), m_log(NULL), m_exec(NULL),
                                              m_md(NULL), m_ltf_swings(NULL),
                                              m_entry_tf(PERIOD_M5),
                                              m_use_breakeven(true),
                                              m_be_trigger_rr(1.0), m_be_lock_rr(0.1),
                                              m_trail_mode(TRAIL_NONE),
                                              m_trail_start_rr(1.5), m_trail_atr_mult(2.0),
                                              m_atr_period(14),
                                              m_trail_on_closed_bar_only(true),
                                              m_partial_enabled(false),
                                              m_partial_rr(1.0), m_partial_close_pct(50.0),
                                              m_max_duration_bars(0),
                                              m_close_at_session_end(false),
                                              m_close_on_opposite_shift(true),
                                              m_last_managed_bar(0),
                                              m_closed_next(0)
     {
      for(int i = 0; i < 16; ++i)
        {
         m_closed_tickets[i] = 0;
         m_closed_mfe[i] = 0.0;
         m_closed_mae[i] = 0.0;
        }
     }

   // V2: final MFE/MAE (price distance) of a recently closed position.
   bool              GetClosedExcursions(const ulong position_ticket,
                                         double &mfe, double &mae) const
     {
      for(int i = 0; i < 16; ++i)
         if(m_closed_tickets[i] == position_ticket)
           {
            mfe = m_closed_mfe[i];
            mae = m_closed_mae[i];
            return true;
           }
      return false;
     }

   void              Configure(const string symbol, const long magic, CLogger *log,
                               CExecutionEngine *exec, CMarketDataService *md,
                               CSwingDetector *ltf_swings, const ENUM_TIMEFRAMES entry_tf,
                               const bool use_be, const double be_trigger_rr, const double be_lock_rr,
                               const ENUM_TRAILING_MODE trail_mode, const double trail_start_rr,
                               const double trail_atr_mult, const int atr_period,
                               const bool trail_on_closed_bar_only,
                               const bool partial_enabled, const double partial_rr,
                               const double partial_close_pct, const int max_duration_bars,
                               const bool close_at_session_end, const bool close_on_opposite_shift)
     {
      m_symbol = symbol;
      m_magic  = magic;
      m_log    = log;
      m_exec   = exec;
      m_md     = md;
      m_ltf_swings = ltf_swings;
      m_entry_tf   = entry_tf;
      m_use_breakeven = use_be;
      m_be_trigger_rr = be_trigger_rr;
      m_be_lock_rr    = be_lock_rr;
      m_trail_mode    = trail_mode;
      m_trail_start_rr = trail_start_rr;
      m_trail_atr_mult = trail_atr_mult;
      m_atr_period     = atr_period;
      m_trail_on_closed_bar_only = trail_on_closed_bar_only;
      m_partial_enabled  = partial_enabled;
      m_partial_rr       = partial_rr;
      m_partial_close_pct= MathMax(0.0, MathMin(100.0, partial_close_pct));
      m_max_duration_bars = max_duration_bars;
      m_close_at_session_end = close_at_session_end;
      m_close_on_opposite_shift = close_on_opposite_shift;
     }

   int               OwnPositionCount(void)
     {
      int count = 0;
      for(int i = PositionsTotal() - 1; i >= 0; --i)
        {
         const ulong ticket = PositionGetTicket(i);
         if(ticket == 0) continue;
         if(PositionGetInteger(POSITION_MAGIC) == m_magic &&
            PositionGetString(POSITION_SYMBOL) == m_symbol)
            ++count;
        }
      return count;
     }

   // is_new_bar: pass new-bar flag of the entry TF; session_open: from
   // SessionEngine; opposite_shift: set when the LTF printed a confirmed
   // structure shift against the open position's direction.
   void              Manage(const bool is_new_bar, const bool session_open,
                           const bool opposite_shift_bullish_valid,
                           const bool opposite_shift_is_bullish)
     {
      for(int i = PositionsTotal() - 1; i >= 0; --i)
        {
         const ulong ticket = PositionGetTicket(i);
         if(ticket == 0) continue;
         if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;
         if(PositionGetString(POSITION_SYMBOL) != m_symbol) continue;

         const int idx = Track(ticket);
         if(idx < 0) continue;
         const bool is_buy = ((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE)
                              == POSITION_TYPE_BUY);
         const double open = PositionGetDouble(POSITION_PRICE_OPEN);
         const double sl   = PositionGetDouble(POSITION_SL);
         const double tp   = PositionGetDouble(POSITION_TP);
         const double vol  = PositionGetDouble(POSITION_VOLUME);
         const double risk = m_initial_risk[idx];
         const double rr   = CurrentRR(is_buy, open, risk);
         const double pt   = SymbolInfoDouble(m_symbol, SYMBOL_POINT);

         //--- V2: MFE/MAE tracking (analysis data only - never used to
         //    alter the live trade)
           {
            const double px = is_buy ? SymbolInfoDouble(m_symbol, SYMBOL_BID)
                                     : SymbolInfoDouble(m_symbol, SYMBOL_ASK);
            const double fav = is_buy ? (px - open) : (open - px);
            if(fav > m_mfe[idx])  m_mfe[idx] = fav;
            if(-fav > m_mae[idx]) m_mae[idx] = -fav;
           }

         //--- opposite structure shift exit (closed-bar based, urgent)
         if(m_close_on_opposite_shift && opposite_shift_bullish_valid &&
            opposite_shift_is_bullish != is_buy)
           {
            if(m_log != NULL)
               m_log.Info(StringFormat("Closing %I64u: opposite structure shift", ticket));
            m_exec.ClosePosition(ticket);
            continue;
           }

         //--- session-end exit
         if(m_close_at_session_end && !session_open)
           {
            if(m_log != NULL)
               m_log.Info(StringFormat("Closing %I64u: session end", ticket));
            m_exec.ClosePosition(ticket);
            continue;
           }

         //--- max duration
         if(m_max_duration_bars > 0 && is_new_bar)
           {
            const datetime opened = (datetime)PositionGetInteger(POSITION_TIME);
            const long age_bars = (long)(TimeCurrent() - opened) / PeriodSeconds(m_entry_tf);
            if(age_bars >= m_max_duration_bars)
              {
               if(m_log != NULL)
                  m_log.Info(StringFormat("Closing %I64u: max duration %d bars", ticket,
                             m_max_duration_bars));
               m_exec.ClosePosition(ticket);
               continue;
              }
           }

         //--- partial close (once, at configured RR)
         if(m_partial_enabled && !m_partial_done[idx] && rr >= m_partial_rr)
           {
            const double vmin = SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_MIN);
            const double step = SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_STEP);
            double close_vol = AlchNormalizeVolumeDownEx(vol * m_partial_close_pct / 100.0,
                                                         vmin, vol, step);
            const double remaining = vol - close_vol;
            // both legs must remain broker-valid; otherwise skip partial
            if(close_vol >= vmin && (remaining <= 1e-12 || remaining >= vmin - 1e-12))
              {
               if(m_exec.ClosePartial(ticket, close_vol))
                  m_partial_done[idx] = true;
              }
            else
              {
               m_partial_done[idx] = true; // impossible for this size: log once, stop trying
               if(m_log != NULL)
                  m_log.Info(StringFormat(
                     "Partial close impossible on %I64u (vol=%.2f min=%.2f) - using single target",
                     ticket, vol, vmin));
              }
           }

         //--- break-even (once, never widening)
         if(m_use_breakeven && !m_be_done[idx] && rr >= m_be_trigger_rr && risk > 0)
           {
            const double lock = m_be_lock_rr * risk;
            const double new_sl = is_buy ? open + lock : open - lock;
            const bool improves = is_buy ? (new_sl > sl + pt) : (sl == 0.0 || new_sl < sl - pt);
            if(improves && m_exec.ModifyPosition(ticket, AlchNormalizePrice(m_symbol, new_sl), tp))
              {
               m_be_done[idx] = true;
               if(m_log != NULL)
                  m_log.Info(StringFormat("Break-even set on %I64u at %.5f (RR %.2f)",
                             ticket, new_sl, rr));
              }
           }

         //--- trailing
         if(m_trail_mode != TRAIL_NONE && rr >= m_trail_start_rr &&
            (!m_trail_on_closed_bar_only || is_new_bar))
           {
            double new_sl = 0.0;
            if(m_trail_mode == TRAIL_ATR)
              {
               const double atr = m_md.GetATR(m_symbol, m_entry_tf, m_atr_period, 1);
               if(atr > 0)
                 {
                  const double px = is_buy ? SymbolInfoDouble(m_symbol, SYMBOL_BID)
                                           : SymbolInfoDouble(m_symbol, SYMBOL_ASK);
                  new_sl = is_buy ? px - m_trail_atr_mult * atr
                                  : px + m_trail_atr_mult * atr;
                 }
              }
            else if(m_trail_mode == TRAIL_STRUCTURE && m_ltf_swings != NULL)
              {
               SwingPoint sp;
               if(m_ltf_swings.GetByType(!is_buy, 0, sp)) // buy trails under last low
                  new_sl = is_buy ? sp.price - pt : sp.price + pt;
              }
            if(new_sl > 0)
              {
               const bool improves = is_buy ? (new_sl > sl + pt)
                                            : (sl == 0.0 || new_sl < sl - pt);
               if(improves)
                  m_exec.ModifyPosition(ticket, AlchNormalizePrice(m_symbol, new_sl), tp);
              }
           }
        }

      //--- purge closed tickets from bookkeeping
      for(int i = ArraySize(m_tickets) - 1; i >= 0; --i)
         if(!PositionSelectByTicket(m_tickets[i]))
            Untrack(i);
     }
  };

#endif // ALCHEMIST_POSITIONMANAGER_MQH
