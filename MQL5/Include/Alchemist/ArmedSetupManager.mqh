//+------------------------------------------------------------------+
//| ArmedSetupManager.mqh - lifecycle of live intraday setups (V2)   |
//|                                                                  |
//| Owns the bounded set of VALIDATED/ARMED/ORDER_SUBMITTED/         |
//| POSITION_OPEN intraday setups. Enforces:                         |
//|  - ANALYSIS FIRST, ARM FIRST, TOUCH EXECUTION SECOND: an armed   |
//|    setup executes on the first tick that touches the entry - no  |
//|    candle-close wait, no extra confirmation;                     |
//|  - fresh-touch-after-arming (entry already consumed = rejected); |
//|  - tick-level pre-entry invalidation: target reached before      |
//|    entry, invalidation/SL level breached before entry;           |
//|  - bar-level invalidation: opposite structure, supersession by   |
//|    newer structure (family/timeframe aware), age expiry;         |
//|  - NO RESURRECTION: terminal setup IDs go to a dead list and can |
//|    never trade again; only new structure creates new IDs;        |
//|  - pending-order ownership: cancels only its own tickets via the |
//|    ExecutionEngine (magic-checked there).                        |
//| The manager never sends orders itself - the EA's shared          |
//| protected execution path does (risk -> broker -> execution).     |
//+------------------------------------------------------------------+
#ifndef ALCHEMIST_ARMEDSETUPMGR_MQH
#define ALCHEMIST_ARMEDSETUPMGR_MQH

#include <Alchemist/ExecutionEngine.mqh>
#include <Alchemist/StateStore.mqh>
#include <Alchemist/StructureEngine.mqh>

#define ALCH_MAX_ACTIVE_SETUPS 12
#define ALCH_MAX_DEAD_IDS      128

class CArmedSetupManager
  {
private:
   string            m_symbol;
   CLogger          *m_log;
   CExecutionEngine *m_exec;       // may be NULL in deterministic tests

   //--- config
   bool              m_require_fresh_touch;
   double            m_touch_tolerance_points;
   bool              m_cancel_on_opposite;
   bool              m_cancel_on_newer;
   bool              m_cancel_on_target_reached;
   bool              m_cancel_on_invalidation_breached;
   int               m_max_armed;              // ARMED+ORDER_SUBMITTED cap

   //--- live slots (bounded)
   IntradaySetup     m_slots[];
   //--- terminal records waiting for the journal (drained by the EA)
   IntradaySetup     m_terminal[];
   //--- dead ids: terminal setup IDs that may never trade again
   string            m_dead_ids[];
   int               m_dead_next;

   void              RememberDead(const string id)
     {
      for(int i = 0; i < ArraySize(m_dead_ids); ++i)
         if(m_dead_ids[i] == id) return;
      const int n = ArraySize(m_dead_ids);
      if(n < ALCH_MAX_DEAD_IDS)
        {
         ArrayResize(m_dead_ids, n + 1);
         m_dead_ids[n] = id;
        }
      else
        {
         m_dead_ids[m_dead_next % ALCH_MAX_DEAD_IDS] = id;
        }
      m_dead_next++;
     }

   void              MoveToTerminal(const int idx)
     {
      const int t = ArraySize(m_terminal);
      if(t < 64)   // journal queue bound; overflow drops oldest
        {
         ArrayResize(m_terminal, t + 1);
         m_terminal[t] = m_slots[idx];
        }
      RememberDead(m_slots[idx].id);
      const int n = ArraySize(m_slots);
      for(int i = idx; i < n - 1; ++i) m_slots[i] = m_slots[i + 1];
      ArrayResize(m_slots, n - 1);
     }

   void              CancelPendingOf(IntradaySetup &s)
     {
      if(s.pending_ticket == 0) return;
      if(m_exec != NULL) m_exec.CancelOrder(s.pending_ticket);
      s.pending_ticket = 0;
     }

public:
                     CArmedSetupManager(void) : m_log(NULL), m_exec(NULL),
                                                m_require_fresh_touch(true),
                                                m_touch_tolerance_points(0),
                                                m_cancel_on_opposite(true),
                                                m_cancel_on_newer(true),
                                                m_cancel_on_target_reached(true),
                                                m_cancel_on_invalidation_breached(true),
                                                m_max_armed(3),
                                                m_dead_next(0) {}

   void              Configure(const string symbol, CLogger *log, CExecutionEngine *exec,
                               const bool require_fresh_touch,
                               const double touch_tolerance_points,
                               const bool cancel_on_opposite, const bool cancel_on_newer,
                               const bool cancel_on_target_reached,
                               const bool cancel_on_invalidation_breached,
                               const int max_armed)
     {
      m_symbol = symbol;
      m_log    = log;
      m_exec   = exec;
      m_require_fresh_touch    = require_fresh_touch;
      m_touch_tolerance_points = touch_tolerance_points;
      m_cancel_on_opposite     = cancel_on_opposite;
      m_cancel_on_newer        = cancel_on_newer;
      m_cancel_on_target_reached        = cancel_on_target_reached;
      m_cancel_on_invalidation_breached = cancel_on_invalidation_breached;
      m_max_armed = MathMax(1, max_armed);
     }

   //--- queries -------------------------------------------------------
   int               Count(void) const { return ArraySize(m_slots); }
   bool              Get(const int i, IntradaySetup &out) const
     {
      if(i < 0 || i >= ArraySize(m_slots)) return false;
      out = m_slots[i];
      return true;
     }
   bool              HasId(const string id) const
     {
      for(int i = 0; i < ArraySize(m_slots); ++i)
         if(m_slots[i].id == id) return true;
      return false;
     }
   int               IndexOfId(const string id) const
     {
      for(int i = 0; i < ArraySize(m_slots); ++i)
         if(m_slots[i].id == id) return i;
      return -1;
     }
   bool              IsDeadId(const string id) const
     {
      for(int i = 0; i < ArraySize(m_dead_ids); ++i)
         if(m_dead_ids[i] == id) return true;
      return false;
     }
   int               ArmedOrPendingCount(void) const
     {
      int c = 0;
      for(int i = 0; i < ArraySize(m_slots); ++i)
         if(m_slots[i].state == INTRADAY_ARMED ||
            m_slots[i].state == INTRADAY_ORDER_SUBMITTED) ++c;
      return c;
     }
   int               OpenPositionCount(void) const
     {
      int c = 0;
      for(int i = 0; i < ArraySize(m_slots); ++i)
         if(m_slots[i].state == INTRADAY_POSITION_OPEN) ++c;
      return c;
     }
   int               MaxArmed(void) const { return m_max_armed; }

   // Best (highest-quality) non-terminal setup, for the dashboard.
   bool              Best(IntradaySetup &out) const
     {
      int best = -1;
      for(int i = 0; i < ArraySize(m_slots); ++i)
        {
         if(IntradayStateIsTerminal(m_slots[i].state)) continue;
         if(best < 0 || m_slots[i].quality_percent > m_slots[best].quality_percent ||
            (m_slots[i].quality_percent == m_slots[best].quality_percent &&
             m_slots[i].state > m_slots[best].state))
            best = i;
        }
      if(best < 0) return false;
      out = m_slots[best];
      return true;
     }

   //--- pure decision helpers (deterministically testable) -------------
   // Touch trigger: BUY executes against ASK, SELL against BID.
   static bool       TouchTriggered(const bool bullish, const double bid, const double ask,
                                    const double entry, const double tolerance)
     {
      if(bullish) return (ask <= entry + tolerance);
      return (bid >= entry - tolerance);
     }
   // Fresh-touch check at arming time: entry must still be AHEAD of price.
   static bool       EntryAlreadyConsumed(const bool bullish, const double bid,
                                          const double ask, const double entry)
     {
      if(bullish) return (ask <= entry);
      return (bid >= entry);
     }
   // Pre-entry price invalidation. Evaluated on the closing side of the
   // hypothetical position (buy closes at bid, sell closes at ask).
   static ENUM_CANCEL_REASON PriceInvalidation(const bool bullish, const double bid,
                                               const double ask, const double tp,
                                               const double invalidation)
     {
      if(bullish)
        {
         if(tp > 0 && bid >= tp)                    return CANCEL_TARGET_REACHED_BEFORE_ENTRY;
         if(invalidation > 0 && bid <= invalidation) return CANCEL_INVALIDATION_BREACHED_BEFORE_ENTRY;
        }
      else
        {
         if(tp > 0 && ask <= tp)                    return CANCEL_TARGET_REACHED_BEFORE_ENTRY;
         if(invalidation > 0 && ask >= invalidation) return CANCEL_INVALIDATION_BREACHED_BEFORE_ENTRY;
        }
      return CANCEL_NONE;
     }

   //--- add / arm ------------------------------------------------------
   // Accepts a VALIDATED candidate (router already approved it).
   bool              Add(const IntradaySetup &candidate)
     {
      if(candidate.id == "" || HasId(candidate.id) || IsDeadId(candidate.id)) return false;
      if(ArraySize(m_slots) >= ALCH_MAX_ACTIVE_SETUPS) return false;
      const int n = ArraySize(m_slots);
      ArrayResize(m_slots, n + 1);
      m_slots[n] = candidate;
      m_slots[n].state = INTRADAY_VALIDATED;
      if(m_log != NULL)
         m_log.Info(StringFormat("Intraday candidate %s %s zone[%.5f..%.5f] entry=%.5f sl=%.5f tp=%.5f q=%.0f%%(%s) %s",
                    candidate.id, SetupContextToString(candidate.context),
                    candidate.zone_low, candidate.zone_high, candidate.entry_price,
                    candidate.sl, candidate.tp, candidate.quality_percent,
                    candidate.quality_grade, candidate.rationale));
      return true;
     }

   // Attempt to arm slot i. The EA calls this when its trade gates allow
   // a new commitment. Applies the fresh-touch rule. Returns true when
   // the setup is now ARMED (pending placement is the EA's next step for
   // TOUCH_PENDING_LIMIT setups).
   bool              Arm(const int i, const double bid, const double ask)
     {
      if(i < 0 || i >= ArraySize(m_slots)) return false;
      if(m_slots[i].state != INTRADAY_VALIDATED) return false;
      if(ArmedOrPendingCount() >= m_max_armed) return false;
      if(m_require_fresh_touch &&
         EntryAlreadyConsumed(m_slots[i].bullish, bid, ask, m_slots[i].entry_price))
        {
         Cancel(i, CANCEL_ENTRY_ALREADY_CONSUMED);
         return false;
        }
      m_slots[i].state      = INTRADAY_ARMED;
      m_slots[i].armed_time = TimeCurrent();
      if(m_log != NULL)
         m_log.Info("Intraday setup ARMED: " + m_slots[i].id);
      return true;
     }

   //--- cancellation ----------------------------------------------------
   void              Cancel(const int i, const ENUM_CANCEL_REASON reason)
     {
      if(i < 0 || i >= ArraySize(m_slots)) return;
      if(IntradayStateIsTerminal(m_slots[i].state)) return;
      CancelPendingOf(m_slots[i]);
      m_slots[i].cancel_reason = reason;
      switch(reason)
        {
         case CANCEL_SUPERSEDED:   m_slots[i].state = INTRADAY_SUPERSEDED; break;
         case CANCEL_ZONE_EXPIRED:
         case CANCEL_PENDING_EXPIRED: m_slots[i].state = INTRADAY_EXPIRED; break;
         default:                  m_slots[i].state = INTRADAY_CANCELLED; break;
        }
      if(m_log != NULL)
         m_log.Info("Intraday setup " + IntradayStateToString(m_slots[i].state) + ": " +
                    m_slots[i].id + " (" + CancelReasonToString(reason) + ")");
      MoveToTerminal(i);
     }

   void              CancelById(const string id, const ENUM_CANCEL_REASON reason)
     {
      for(int i = ArraySize(m_slots) - 1; i >= 0; --i)
         if(m_slots[i].id == id) { Cancel(i, reason); return; }
     }

   // Cancel every pre-position setup (emergency / protection lock).
   void              CancelAllPreEntry(const ENUM_CANCEL_REASON reason)
     {
      for(int i = ArraySize(m_slots) - 1; i >= 0; --i)
         if(m_slots[i].state == INTRADAY_VALIDATED ||
            m_slots[i].state == INTRADAY_ARMED ||
            m_slots[i].state == INTRADAY_ORDER_SUBMITTED)
            Cancel(i, reason);
     }

   //--- structure-driven invalidation (bar-level) -----------------------
   // Called for every NEW confirmed structure event on `tf`.
   void              OnStructureEvent(const ENUM_TIMEFRAMES tf, const StructureEvent &ev)
     {
      if(!ev.valid) return;
      for(int i = ArraySize(m_slots) - 1; i >= 0; --i)
        {
         if(m_slots[i].source_tf != tf) continue;
         if(ev.confirm_time <= m_slots[i].structure_time) continue;
         const ENUM_INTRADAY_SETUP_STATE st = m_slots[i].state;
         if(st != INTRADAY_VALIDATED && st != INTRADAY_ARMED &&
            st != INTRADAY_ORDER_SUBMITTED) continue;   // positions: PositionManager rules
         if(ev.bullish != m_slots[i].bullish)
           {
            if(m_cancel_on_opposite)
               Cancel(i, CANCEL_OPPOSITE_STRUCTURE);
           }
         else
           {
            // a newer same-direction break replaces the retest premise of
            // break-retest families on the SAME timeframe only
            const ENUM_SETUP_FAMILY f = m_slots[i].family;
            if(m_cancel_on_newer &&
               (f == SETUP_RBS_CONTINUATION || f == SETUP_SBR_CONTINUATION ||
                f == SETUP_OCL_RETEST || f == SETUP_EOB_REACTION))
               Cancel(i, CANCEL_SUPERSEDED);
           }
        }
     }

   //--- per-bar maintenance ----------------------------------------------
   void              OnEntryBar(void)
     {
      const datetime now = TimeCurrent();
      for(int i = ArraySize(m_slots) - 1; i >= 0; --i)
        {
         const ENUM_INTRADAY_SETUP_STATE st = m_slots[i].state;
         if(st == INTRADAY_POSITION_OPEN)
           {
            // safety net: if the close event was missed (e.g. netting-account
            // ticket mismatch), reconcile against the actual position book
            if(m_slots[i].position_id > 0 &&
               !PositionSelectByTicket(m_slots[i].position_id))
              {
               m_slots[i].state = INTRADAY_COMPLETED;
               m_slots[i].cancel_reason = CANCEL_NONE;
               if(m_log != NULL)
                  m_log.Info("Intraday setup reconciled COMPLETED (position gone): " +
                             m_slots[i].id);
               MoveToTerminal(i);
              }
            continue;
           }
         if(m_slots[i].expiry_time > 0 && now >= m_slots[i].expiry_time)
            Cancel(i, CANCEL_ZONE_EXPIRED);
        }
     }

   //--- per-tick processing -----------------------------------------------
   // Applies tick-level invalidation; returns (via out_touched_ids[]) the
   // IDs of ARMED market-on-tick setups whose entry was touched this tick
   // (IDs, not indices: cancellations shift slot indices). The EA executes
   // them immediately through the shared protected path.
   int               OnTick(const double bid, const double ask, string &out_touched_ids[])
     {
      ArrayResize(out_touched_ids, 0);
      const double pt  = SymbolInfoDouble(m_symbol, SYMBOL_POINT);
      const double tol = m_touch_tolerance_points * pt;
      for(int i = ArraySize(m_slots) - 1; i >= 0; --i)
        {
         const ENUM_INTRADAY_SETUP_STATE st = m_slots[i].state;

         //--- MFE/MAE tracking for open intraday positions
         if(st == INTRADAY_POSITION_OPEN)
           {
            const double ref = m_slots[i].fill_price > 0 ? m_slots[i].fill_price
                                                         : m_slots[i].entry_price;
            const double px = m_slots[i].bullish ? bid : ask;
            const double fav = m_slots[i].bullish ? (px - ref) : (ref - px);
            if(fav > m_slots[i].mfe_price)  m_slots[i].mfe_price = fav;
            if(-fav > m_slots[i].mae_price) m_slots[i].mae_price = -fav;
            continue;
           }
         if(st != INTRADAY_VALIDATED && st != INTRADAY_ARMED &&
            st != INTRADAY_ORDER_SUBMITTED) continue;

         //--- pre-entry price invalidation (highest priority)
         ENUM_CANCEL_REASON why = PriceInvalidation(m_slots[i].bullish, bid, ask,
                                                    m_slots[i].tp,
                                                    m_slots[i].invalidation_price);
         if(why == CANCEL_TARGET_REACHED_BEFORE_ENTRY && !m_cancel_on_target_reached)
            why = CANCEL_NONE;
         if(why == CANCEL_INVALIDATION_BREACHED_BEFORE_ENTRY && !m_cancel_on_invalidation_breached)
            why = CANCEL_NONE;
         if(why != CANCEL_NONE) { Cancel(i, why); continue; }

         //--- un-armed candidate touched: consumed, never retroactive
         if(st == INTRADAY_VALIDATED)
           {
            if(m_require_fresh_touch &&
               EntryAlreadyConsumed(m_slots[i].bullish, bid, ask, m_slots[i].entry_price))
               Cancel(i, CANCEL_ENTRY_ALREADY_CONSUMED);
            continue;
           }

         //--- armed market-on-tick touch trigger
         if(st == INTRADAY_ARMED && m_slots[i].touch_mode == TOUCH_MARKET_ON_TICK)
           {
            if(TouchTriggered(m_slots[i].bullish, bid, ask, m_slots[i].entry_price, tol))
              {
               const int n = ArraySize(out_touched_ids);
               ArrayResize(out_touched_ids, n + 1);
               out_touched_ids[n] = m_slots[i].id;
              }
           }
        }
      return ArraySize(out_touched_ids);
     }

   // DRY_RUN: the request was fully validated and logged; no real order
   // can ever fill, so complete the setup cleanly (mirrors the v1 FSM).
   void              CompleteDryRun(const int i)
     {
      if(i < 0 || i >= ArraySize(m_slots)) return;
      m_slots[i].state = INTRADAY_COMPLETED;
      m_slots[i].cancel_reason = CANCEL_NONE;
      m_slots[i].rationale += " [DRY_RUN]";
      if(m_log != NULL)
         m_log.Info("Intraday setup DRY_RUN complete: " + m_slots[i].id);
      MoveToTerminal(i);
     }

   //--- execution bookkeeping (EA callbacks) --------------------------------
   void              MarkOrderSubmitted(const int i, const ulong ticket,
                                        const double volume, const double risk_money)
     {
      if(i < 0 || i >= ArraySize(m_slots)) return;
      m_slots[i].pending_ticket = ticket;
      m_slots[i].volume     = volume;
      m_slots[i].risk_money = risk_money;
      m_slots[i].state      = INTRADAY_ORDER_SUBMITTED;
     }
   void              MarkMarketFilled(const int i, const ulong position_id,
                                      const double volume, const double risk_money,
                                      const double fill_price)
     {
      if(i < 0 || i >= ArraySize(m_slots)) return;
      m_slots[i].position_id = position_id;
      m_slots[i].volume      = volume;
      m_slots[i].risk_money  = risk_money;
      m_slots[i].fill_price  = fill_price;
      m_slots[i].state       = INTRADAY_POSITION_OPEN;
     }
   void              MarkExecutionFailed(const int i, const ENUM_CANCEL_REASON reason)
     {
      Cancel(i, reason);
     }

   //--- OnTradeTransaction reconciliation ------------------------------------
   // A deal opened a position from one of our pending tickets.
   bool              NotifyOrderFilled(const ulong order_ticket, const ulong position_id,
                                       const double fill_price)
     {
      for(int i = 0; i < ArraySize(m_slots); ++i)
         if(m_slots[i].pending_ticket == order_ticket &&
            m_slots[i].state == INTRADAY_ORDER_SUBMITTED)
           {
            m_slots[i].position_id = position_id;
            m_slots[i].fill_price  = fill_price;
            m_slots[i].state       = INTRADAY_POSITION_OPEN;
            if(m_log != NULL)
               m_log.Info(StringFormat("Intraday pending filled: %s pos=%I64u @%.5f",
                          m_slots[i].id, position_id, fill_price));
            return true;
           }
      return false;
     }
   // A pending order left the book without filling.
   bool              NotifyOrderRemoved(const ulong order_ticket)
     {
      for(int i = 0; i < ArraySize(m_slots); ++i)
         if(m_slots[i].pending_ticket == order_ticket &&
            m_slots[i].state == INTRADAY_ORDER_SUBMITTED)
           {
            m_slots[i].pending_ticket = 0;   // gone at the broker already
            Cancel(i, CANCEL_PENDING_EXPIRED);
            return true;
           }
      return false;
     }
   // One of our intraday positions closed.
   bool              NotifyPositionClosed(const ulong position_id, const double pnl)
     {
      for(int i = 0; i < ArraySize(m_slots); ++i)
         if(m_slots[i].position_id == position_id &&
            m_slots[i].state == INTRADAY_POSITION_OPEN)
           {
            m_slots[i].result_money = pnl;
            m_slots[i].state = INTRADAY_COMPLETED;
            m_slots[i].cancel_reason = CANCEL_NONE;
            if(m_log != NULL)
               m_log.Info(StringFormat("Intraday setup COMPLETED: %s pnl=%.2f", m_slots[i].id, pnl));
            MoveToTerminal(i);
            return true;
           }
      return false;
     }
   bool              OwnsPosition(const ulong position_id) const
     {
      for(int i = 0; i < ArraySize(m_slots); ++i)
         if(m_slots[i].position_id == position_id &&
            m_slots[i].state == INTRADAY_POSITION_OPEN) return true;
      return false;
     }

   //--- journal drain -----------------------------------------------------
   bool              DrainTerminal(IntradaySetup &out)
     {
      const int n = ArraySize(m_terminal);
      if(n == 0) return false;
      out = m_terminal[0];
      for(int i = 0; i < n - 1; ++i) m_terminal[i] = m_terminal[i + 1];
      ArrayResize(m_terminal, n - 1);
      return true;
     }

   //--- persistence ---------------------------------------------------------
   void              SaveTo(CStateStore &store) const
     {
      const int n = ArraySize(m_slots);
      store.SetI("im_count", n);
      for(int i = 0; i < n; ++i)
        {
         const string p = "im_" + (string)i + "_";
         store.Set (p + "id",       m_slots[i].id);
         store.SetI(p + "family",   (long)m_slots[i].family);
         store.SetI(p + "context",  (long)m_slots[i].context);
         store.SetI(p + "state",    (long)m_slots[i].state);
         store.SetI(p + "bullish",  m_slots[i].bullish ? 1 : 0);
         store.SetI(p + "src_tf",   (long)m_slots[i].source_tf);
         store.SetT(p + "struct_t", m_slots[i].structure_time);
         store.SetD(p + "zh",       m_slots[i].zone_high);
         store.SetD(p + "zl",       m_slots[i].zone_low);
         store.Set (p + "ztype",    m_slots[i].zone_type);
         store.SetD(p + "entry",    m_slots[i].entry_price);
         store.SetD(p + "sl",       m_slots[i].sl);
         store.SetD(p + "tp",       m_slots[i].tp);
         store.SetD(p + "rr",       m_slots[i].planned_rr);
         store.SetD(p + "inval",    m_slots[i].invalidation_price);
         store.SetT(p + "created",  m_slots[i].created_time);
         store.SetT(p + "armed",    m_slots[i].armed_time);
         store.SetT(p + "expiry",   m_slots[i].expiry_time);
         store.SetI(p + "touch",    (long)m_slots[i].touch_mode);
         store.SetI(p + "ticket",   (long)m_slots[i].pending_ticket);
         store.SetI(p + "pos",      (long)m_slots[i].position_id);
         store.SetD(p + "quality",  m_slots[i].quality_percent);
         store.Set (p + "grade",    m_slots[i].quality_grade);
         store.SetD(p + "volume",   m_slots[i].volume);
         store.SetD(p + "riskm",    m_slots[i].risk_money);
         store.SetD(p + "fill",     m_slots[i].fill_price);
        }
      //--- dead ids (bounded, comma-free by construction)
      string dead = "";
      for(int i = 0; i < ArraySize(m_dead_ids); ++i)
         dead += (i > 0 ? "," : "") + m_dead_ids[i];
      store.Set("im_dead", dead);
     }

   void              RestoreFrom(CStateStore &store)
     {
      ArrayResize(m_slots, 0);
      const int n = (int)store.GetI("im_count", 0);
      for(int i = 0; i < n && i < ALCH_MAX_ACTIVE_SETUPS; ++i)
        {
         const string p = "im_" + (string)i + "_";
         IntradaySetup s;
         s.Reset();
         s.id             = store.Get(p + "id");
         if(s.id == "") continue;
         s.family         = (ENUM_SETUP_FAMILY)store.GetI(p + "family");
         s.context        = (ENUM_SETUP_CONTEXT)store.GetI(p + "context");
         s.state          = (ENUM_INTRADAY_SETUP_STATE)store.GetI(p + "state");
         s.bullish        = (store.GetI(p + "bullish", 1) == 1);
         s.source_tf      = (ENUM_TIMEFRAMES)store.GetI(p + "src_tf");
         s.structure_time = store.GetT(p + "struct_t");
         s.zone_high      = store.GetD(p + "zh");
         s.zone_low       = store.GetD(p + "zl");
         s.zone_type      = store.Get(p + "ztype");
         s.entry_price    = store.GetD(p + "entry");
         s.sl             = store.GetD(p + "sl");
         s.tp             = store.GetD(p + "tp");
         s.planned_rr     = store.GetD(p + "rr");
         s.invalidation_price = store.GetD(p + "inval");
         s.created_time   = store.GetT(p + "created");
         s.armed_time     = store.GetT(p + "armed");
         s.expiry_time    = store.GetT(p + "expiry");
         s.touch_mode     = (ENUM_TOUCH_ENTRY_MODE)store.GetI(p + "touch");
         s.pending_ticket = (ulong)store.GetI(p + "ticket");
         s.position_id    = (ulong)store.GetI(p + "pos");
         s.quality_percent= store.GetD(p + "quality");
         s.quality_grade  = store.Get(p + "grade");
         s.volume         = store.GetD(p + "volume");
         s.risk_money     = store.GetD(p + "riskm");
         s.fill_price     = store.GetD(p + "fill");
         s.entry_tf       = PERIOD_CURRENT;   // informational; reset on restore

         //--- reconcile against the broker (never duplicate, never guess)
         bool keep = false;
         switch(s.state)
           {
            case INTRADAY_VALIDATED:
            case INTRADAY_ARMED:
               keep = (s.expiry_time == 0 || TimeCurrent() < s.expiry_time);
               if(!keep) { s.state = INTRADAY_EXPIRED; s.cancel_reason = CANCEL_STALE_RESTART; }
               break;
            case INTRADAY_ORDER_SUBMITTED:
               if(s.pending_ticket > 0 && OrderSelect(s.pending_ticket))
                  keep = true;              // pending still resting: adopt it
               else
                 {
                  // the order may have filled while offline
                  if(s.pending_ticket > 0 && PositionSelectByTicket(s.pending_ticket))
                    {
                     s.position_id = s.pending_ticket;
                     s.state = INTRADAY_POSITION_OPEN;
                     keep = true;
                    }
                  else
                    {
                     s.state = INTRADAY_CANCELLED;
                     s.cancel_reason = CANCEL_STALE_RESTART;
                    }
                 }
               break;
            case INTRADAY_POSITION_OPEN:
               keep = (s.position_id > 0 && PositionSelectByTicket(s.position_id));
               if(!keep)
                 {
                  s.state = INTRADAY_COMPLETED;   // closed while offline
                  s.cancel_reason = CANCEL_NONE;
                 }
               break;
            default:
               break;
           }
         if(keep)
           {
            const int k = ArraySize(m_slots);
            ArrayResize(m_slots, k + 1);
            m_slots[k] = s;
           }
         else if(IntradayStateIsTerminal(s.state))
           {
            RememberDead(s.id);
            const int t = ArraySize(m_terminal);
            if(t < 64) { ArrayResize(m_terminal, t + 1); m_terminal[t] = s; }
           }
        }
      //--- dead ids
      ArrayResize(m_dead_ids, 0);
      const string dead = store.Get("im_dead", "");
      if(dead != "")
        {
         string parts[];
         const int c = StringSplit(dead, ',', parts);
         for(int i = 0; i < c; ++i)
            if(parts[i] != "") RememberDead(parts[i]);
        }
      if(m_log != NULL && ArraySize(m_slots) > 0)
         m_log.Info(StringFormat("ArmedSetupManager restored %d live intraday setup(s)",
                    ArraySize(m_slots)));
     }
  };

#endif // ALCHEMIST_ARMEDSETUPMGR_MQH
