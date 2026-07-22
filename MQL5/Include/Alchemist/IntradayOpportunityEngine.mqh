//+------------------------------------------------------------------+
//| IntradayOpportunityEngine.mqh - V2 intraday setup families       |
//|                                                                  |
//| Detects deterministic intraday opportunities on the configured   |
//| timeframes (entry TF + up to two context TFs, default M5/M15/M30)|
//| WITHOUT requiring the full Sniper H1-POI sequence:               |
//|   RBS / SBR continuation   (confirmed break -> fresh retest zone)|
//|   OCL retest               (displacement-candle open level)      |
//|   EOB reaction             (fresh engulfing order block)         |
//|   Sweep reversal           (swept swing -> reversal shift)       |
//|   S/R reaction             (via CSupportResistanceEngine)        |
//|   QM return                (via CQMEngine, supplementary rule)   |
//|                                                                  |
//| Each family enforces ONLY its own mandatory rules. H1 bias is    |
//| classified as ALIGNED / COUNTERTREND / NEUTRAL context - it is   |
//| never a universal kill switch here. Candidates are handed to the |
//| SetupRouter; the ArmedSetupManager owns the later lifecycle.     |
//| All detection uses CLOSED candles; live bid/ask is read only for |
//| the entry-consumed pre-check (touch-monitoring exemption).       |
//+------------------------------------------------------------------+
#ifndef ALCHEMIST_INTRADAY_MQH
#define ALCHEMIST_INTRADAY_MQH

#include <Alchemist/StructureEngine.mqh>
#include <Alchemist/LiquidityEngine.mqh>
#include <Alchemist/IDMEngine.mqh>
#include <Alchemist/SMTEngine.mqh>
#include <Alchemist/QuarterlyTheoryEngine.mqh>
#include <Alchemist/EntryZoneEngine.mqh>
#include <Alchemist/SupportResistanceEngine.mqh>
#include <Alchemist/QMEngine.mqh>
#include <Alchemist/QualityScorer.mqh>

//--- configuration knobs (no strings: assignable struct) ------------
struct IntradayEngineConfig
  {
   bool              enable_rbs;
   bool              enable_sbr;
   bool              enable_ocl;
   bool              enable_eob;
   bool              enable_sweep_rev;
   bool              enable_sr;
   bool              enable_qm;
   bool              allow_countertrend;
   bool              allow_neutral;
   double            break_retest_tol_points;
   double            ocl_band_points;
   ENUM_ENGULFING_MODE engulf_mode;
   double            min_engulf_body_ratio;
   ENUM_INTRADAY_ENTRY_PLACEMENT placement;
   double            custom_zone_percent;
   ENUM_TOUCH_ENTRY_MODE touch_mode;
   ENUM_INTRADAY_TP_MODE tp_mode;
   double            target_rr;
   double            min_rr;
   double            fixed_target_points;
   double            sl_buffer_points;
   double            sl_buffer_atr;
   int               atr_period;
   int               max_age_bars_m5;
   int               max_age_bars_m15;
   int               max_age_bars_m30;
   int               sweep_rev_max_bars;    // swept-swing -> shift window (bars)
   double            min_move_away_atr;     // price must be this far from entry
   double            min_disp_body_atr;     // displacement quality-flag threshold
   bool              use_idm;               // module-enable flags for N/A scoring
   bool              use_smt;
   bool              use_qt;
   bool              use_quality_scoring;   // false: score not computed (marked N/A)
  };

class CIntradayOpportunityEngine
  {
private:
   string            m_symbol;
   ENUM_TIMEFRAMES   m_entry_tf;
   CMarketDataService *m_md;
   CLogger          *m_log;
   CStructureEngine *m_htf_structure;     // H1 context provider
   CLiquidityEngine *m_liquidity;         // liquidity TP targets
   CIDMEngine       *m_idm;
   CSMTEngine       *m_smt;
   CQuarterlyTheoryEngine *m_qt;
   IntradayEngineConfig m_cfg;
   bool              m_enabled;

   //--- per-timeframe analysis slots (bounded: entry + 2 context TFs)
   ENUM_TIMEFRAMES   m_slot_tf[3];
   CSwingDetector   *m_slot_swings[3];
   CStructureEngine *m_slot_structure[3];
   datetime          m_slot_last_event[3];  // last processed event confirm_time
   int               m_slot_count;

   //--- optional detectors
   CSupportResistanceEngine *m_sr[2];
   int               m_sr_count;
   CQMEngine        *m_qm[3];
   int               m_qm_count;
   //--- SR candidate dedup: one emission per (timeframe, zone anchor)
   string            m_sr_emitted[64];
   int               m_sr_emitted_count;

   int               SlotIndex(const ENUM_TIMEFRAMES tf) const
     {
      for(int i = 0; i < m_slot_count; ++i)
         if(m_slot_tf[i] == tf) return i;
      return -1;
     }

   int               MaxAgeBars(const ENUM_TIMEFRAMES tf) const
     {
      if(tf == PERIOD_M30) return m_cfg.max_age_bars_m30;
      if(tf == PERIOD_M15) return m_cfg.max_age_bars_m15;
      return m_cfg.max_age_bars_m5;   // entry TF (M1/M3/M5) and fallback
     }

   double            SlBuffer(const ENUM_TIMEFRAMES tf)
     {
      double atr = 0.0;
      if(m_cfg.sl_buffer_atr > 0.0 && m_md != NULL)
         atr = m_md.GetATR(m_symbol, tf, m_cfg.atr_period, 1);
      const double pt = SymbolInfoDouble(m_symbol, SYMBOL_POINT);
      return MathMax(m_cfg.sl_buffer_points * pt, m_cfg.sl_buffer_atr * atr);
     }

   static string     SrKey(const ENUM_TIMEFRAMES tf, const datetime anchor)
     {
      return TimeframeTag(tf) + "#" + (string)(long)anchor;
     }
   bool              SrAlreadyEmitted(const ENUM_TIMEFRAMES tf, const datetime anchor) const
     {
      const string key = SrKey(tf, anchor);
      for(int i = 0; i < m_sr_emitted_count && i < 64; ++i)
         if(m_sr_emitted[i] == key) return true;
      return false;
     }
   void              RememberSrEmission(const ENUM_TIMEFRAMES tf, const datetime anchor)
     {
      m_sr_emitted[m_sr_emitted_count % 64] = SrKey(tf, anchor);
      m_sr_emitted_count++;
     }

public:
                     CIntradayOpportunityEngine(void) : m_md(NULL), m_log(NULL),
                                                        m_htf_structure(NULL),
                                                        m_liquidity(NULL), m_idm(NULL),
                                                        m_smt(NULL), m_qt(NULL),
                                                        m_enabled(false), m_slot_count(0),
                                                        m_sr_count(0), m_qm_count(0),
                                                        m_sr_emitted_count(0)
     {
      for(int i = 0; i < 3; ++i)
        {
         m_slot_tf[i] = PERIOD_CURRENT;
         m_slot_swings[i] = NULL;
         m_slot_structure[i] = NULL;
         m_slot_last_event[i] = 0;
        }
      m_sr[0] = NULL; m_sr[1] = NULL;
      m_qm[0] = NULL; m_qm[1] = NULL; m_qm[2] = NULL;
      for(int i = 0; i < 64; ++i) m_sr_emitted[i] = "";
     }

   void              Configure(const string symbol, const ENUM_TIMEFRAMES entry_tf,
                               CMarketDataService *md, CLogger *log,
                               CStructureEngine *htf_structure, CLiquidityEngine *liquidity,
                               CIDMEngine *idm, CSMTEngine *smt, CQuarterlyTheoryEngine *qt,
                               const bool enabled, const IntradayEngineConfig &cfg)
     {
      m_symbol        = symbol;
      m_entry_tf      = entry_tf;
      m_md            = md;
      m_log           = log;
      m_htf_structure = htf_structure;
      m_liquidity     = liquidity;
      m_idm           = idm;
      m_smt           = smt;
      m_qt            = qt;
      m_enabled       = enabled;
      m_cfg           = cfg;
     }

   bool              Enabled(void) const { return m_enabled; }

   void              AttachTimeframe(const ENUM_TIMEFRAMES tf, CSwingDetector *swings,
                                     CStructureEngine *structure)
     {
      if(m_slot_count >= 3) return;
      if(SlotIndex(tf) >= 0) return;
      m_slot_tf[m_slot_count]        = tf;
      m_slot_swings[m_slot_count]    = swings;
      m_slot_structure[m_slot_count] = structure;
      m_slot_last_event[m_slot_count]= 0;
      m_slot_count++;
     }
   void              AttachSR(CSupportResistanceEngine *sr)
     {
      if(m_sr_count < 2) m_sr[m_sr_count++] = sr;
     }
   void              AttachQM(CQMEngine *qm)
     {
      if(m_qm_count < 3) m_qm[m_qm_count++] = qm;
     }

   //--- HTF context classification (context, never a kill switch) ---
   ENUM_SETUP_CONTEXT ClassifyContext(const bool bullish) const
     {
      if(m_htf_structure == NULL) return CONTEXT_HTF_NEUTRAL;
      const ENUM_HTF_BIAS bias = m_htf_structure.Bias();
      if(bias == BIAS_BULLISH)  return bullish ? CONTEXT_HTF_ALIGNED : CONTEXT_COUNTERTREND;
      if(bias == BIAS_BEARISH)  return bullish ? CONTEXT_COUNTERTREND : CONTEXT_HTF_ALIGNED;
      return CONTEXT_HTF_NEUTRAL;
     }

   bool              ContextAllowed(const ENUM_SETUP_CONTEXT ctx) const
     {
      if(ctx == CONTEXT_COUNTERTREND) return m_cfg.allow_countertrend;
      if(ctx == CONTEXT_HTF_NEUTRAL)  return m_cfg.allow_neutral;
      return true;
     }

   //--- Pure helpers (deterministically testable) --------------------
   // RBS/SBR retest zone around a confirmed broken structure level.
   static void       BuildBreakRetestZone(const double broken_level, const double tol,
                                          double &zone_high, double &zone_low)
     {
      zone_high = broken_level + tol;
      zone_low  = broken_level - tol;
     }

   // Entry price from a zone. Buy retests approach from above, so the
   // proximal edge for a BUY is zone_high; for a SELL it is zone_low.
   static double     EntryFromZone(const bool bullish, const double zone_high,
                                   const double zone_low,
                                   const ENUM_INTRADAY_ENTRY_PLACEMENT placement,
                                   const double custom_pct)
     {
      switch(placement)
        {
         case PLACE_ZONE_PROXIMAL: return bullish ? zone_high : zone_low;
         case PLACE_ZONE_MIDPOINT: return (zone_high + zone_low) / 2.0;
         case PLACE_ZONE_DISTAL:   return bullish ? zone_low : zone_high;
         case PLACE_ZONE_CUSTOM_PERCENT:
            return bullish ? zone_high - (zone_high - zone_low) * custom_pct / 100.0
                           : zone_low  + (zone_high - zone_low) * custom_pct / 100.0;
        }
      return 0.0;
     }

   // OCL level: open of the first displacement candle of the leg that
   // produced the break (same definition as the v1 EntryZoneEngine).
   // r[] is a closed series (index 0 = newest closed bar).
   static bool       FindOCLLevel(const MqlRates &r[], const int copied,
                                  const datetime break_time, const bool bullish,
                                  double &level)
     {
      int break_idx = -1;
      for(int i = 0; i < copied; ++i)
         if(r[i].time == break_time) { break_idx = i; break; }
      if(break_idx < 0) return false;
      int disp_idx = break_idx;
      for(int i = break_idx + 1; i < MathMin(copied - 1, break_idx + 15); ++i)
        {
         const bool opp = bullish ? (r[i].close < r[i].open) : (r[i].close > r[i].open);
         if(opp) { disp_idx = i - 1; break; }
        }
      level = r[disp_idx].open;
      return true;
     }

   // EOB zone: last opposing candle before the breaking candle that the
   // break candle engulfs (or displacement body-ratio criterion).
   static bool       FindEOBZone(const MqlRates &r[], const int copied,
                                 const datetime break_time, const bool bullish,
                                 const ENUM_ENGULFING_MODE engulf_mode,
                                 const double min_body_ratio,
                                 double &zone_high, double &zone_low)
     {
      int break_idx = -1;
      for(int i = 0; i < copied; ++i)
         if(r[i].time == break_time) { break_idx = i; break; }
      if(break_idx < 0) return false;
      for(int i = break_idx + 1; i < MathMin(copied - 1, break_idx + 15); ++i)
        {
         const bool opp = bullish ? (r[i].close < r[i].open) : (r[i].close > r[i].open);
         if(!opp) continue;
         const double opp_body   = MathAbs(r[i].close - r[i].open);
         const double shift_body = MathAbs(r[break_idx].close - r[break_idx].open);
         const bool engulfed = CEntryZoneEngine::Engulfs(r[i], r[break_idx], engulf_mode) ||
                               (opp_body > 0 && shift_body / opp_body >= min_body_ratio);
         if(!engulfed) return false;   // only the LAST opposing candle qualifies
         zone_high = bullish ? MathMax(r[i].open, r[i].close) : r[i].high;
         zone_low  = bullish ? r[i].low : MathMin(r[i].open, r[i].close);
         return true;
        }
      return false;
     }

   //--- target computation -------------------------------------------
   // Nearest unbroken confirmed opposing swing beyond `entry`.
   bool              NearestStructureTarget(const int slot, const bool bullish,
                                            const double entry, double &target)
     {
      if(slot < 0 || m_slot_swings[slot] == NULL) return false;
      SwingPoint sp;
      bool found = false;
      double best = 0.0;
      for(int n = 0; n < 20; ++n)
        {
         if(!m_slot_swings[slot].GetByType(bullish, n, sp)) break; // buy targets highs
         if(sp.broken) continue;
         if(bullish && sp.price > entry)  { if(!found || sp.price < best) { best = sp.price; found = true; } }
         if(!bullish && sp.price < entry) { if(!found || sp.price > best) { best = sp.price; found = true; } }
        }
      if(found) target = best;
      return found;
     }

   // Resolve TP by mode; returns false when no target satisfies min RR.
   bool              ComputeTarget(const int slot, const bool bullish, const double entry,
                                   const double stop_dist, double &tp, double &rr)
     {
      tp = 0.0;
      if(stop_dist <= 0.0) return false;
      const double pt = SymbolInfoDouble(m_symbol, SYMBOL_POINT);
      const bool want_structure = (m_cfg.tp_mode == INTRADAY_TP_NEAREST_STRUCTURE ||
                                   m_cfg.tp_mode == INTRADAY_TP_HYBRID);
      const bool want_liquidity = (m_cfg.tp_mode == INTRADAY_TP_NEAREST_LIQUIDITY ||
                                   m_cfg.tp_mode == INTRADAY_TP_HYBRID);
      double cand = 0.0;
      if(want_structure && NearestStructureTarget(slot, bullish, entry, cand))
        {
         const double c_rr = MathAbs(cand - entry) / stop_dist;
         if(c_rr >= m_cfg.min_rr) tp = cand;
        }
      if(tp == 0.0 && want_liquidity && m_liquidity != NULL &&
         m_liquidity.NearestTarget(bullish, entry, cand))
        {
         const double c_rr = MathAbs(cand - entry) / stop_dist;
         if(c_rr >= m_cfg.min_rr) tp = cand;
        }
      if(tp == 0.0 && m_cfg.tp_mode == INTRADAY_TP_FIXED_POINTS)
         tp = bullish ? entry + m_cfg.fixed_target_points * pt
                      : entry - m_cfg.fixed_target_points * pt;
      if(tp == 0.0)  // FIXED_RR and the fallback for structure/liquidity/hybrid
         tp = bullish ? entry + m_cfg.target_rr * stop_dist
                      : entry - m_cfg.target_rr * stop_dist;
      tp = AlchNormalizePrice(m_symbol, tp);
      rr = MathAbs(tp - entry) / stop_dist;
      return (rr >= m_cfg.min_rr);
     }

   //--- recent-sweep confluence check --------------------------------
   // A swing against the setup direction was swept within `window_bars`
   // before `before` (buy: a swing LOW was swept = sell-side liquidity).
   bool              RecentSweepBefore(const int slot, const bool bullish,
                                       const datetime before, const int window_bars,
                                       datetime &swept_time_out, double &extreme_out)
     {
      if(slot < 0 || m_slot_swings[slot] == NULL) return false;
      const long window = (long)window_bars * PeriodSeconds(m_slot_tf[slot]);
      SwingPoint sp;
      for(int n = 0; n < 20; ++n)
        {
         if(!m_slot_swings[slot].GetByType(!bullish, n, sp)) break; // buy: lows
         if(!sp.swept || sp.swept_time == 0) continue;
         if(sp.swept_time > before) continue;
         if((long)(before - sp.swept_time) > window) continue;
         swept_time_out = sp.swept_time;
         extreme_out    = sp.price;   // refined from rates by the caller
         return true;
        }
      return false;
     }

   //--- candidate assembly --------------------------------------------
   // Fills lifecycle/quality fields shared by every family. Returns false
   // when the candidate is structurally unusable (bad RR, consumed entry,
   // context not allowed, too close to price).
   bool              FinalizeCandidate(IntradaySetup &s, const int slot)
     {
      s.context = ClassifyContext(s.bullish);
      if(!ContextAllowed(s.context))
        {
         if(m_log != NULL)
            m_log.LogOnce(LOG_DEBUG, "IC|CTX|" + s.id,
               s.id + " skipped: context " + SetupContextToString(s.context) + " not allowed");
         return false;
        }
      s.entry_price = AlchNormalizePrice(m_symbol, s.entry_price);
      s.sl          = AlchNormalizePrice(m_symbol, s.sl);
      if(s.entry_price <= 0 || s.sl <= 0) return false;
      if((s.bullish && s.sl >= s.entry_price) || (!s.bullish && s.sl <= s.entry_price))
         return false;
      const double stop_dist = MathAbs(s.entry_price - s.sl);
      double tp = 0, rr = 0;
      if(!ComputeTarget(slot, s.bullish, s.entry_price, stop_dist, tp, rr))
        {
         if(m_log != NULL)
            m_log.LogOnce(LOG_DEBUG, "IC|RR|" + s.id,
               StringFormat("%s skipped: RR %.2f below minimum %.2f", s.id, rr, m_cfg.min_rr));
         return false;
        }
      s.tp = tp;
      s.planned_rr = rr;
      if(s.invalidation_price <= 0) s.invalidation_price = s.sl;

      //--- entry must still be ahead of price (fresh, not consumed) and
      //    far enough away that a meaningful return can occur
      const double ask = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      const double bid = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double min_gap = 0.0;
      if(m_cfg.min_move_away_atr > 0.0 && m_md != NULL)
         min_gap = m_cfg.min_move_away_atr *
                   m_md.GetATR(m_symbol, m_slot_tf[slot], m_cfg.atr_period, 1);
      if(s.bullish)
        {
         if(ask <= s.entry_price + min_gap)
           {
            if(m_log != NULL)
               m_log.LogOnce(LOG_DEBUG, "IC|CONS|" + s.id, s.id + " skipped: entry already consumed/too close");
            return false;
           }
        }
      else
        {
         if(bid >= s.entry_price - min_gap)
           {
            if(m_log != NULL)
               m_log.LogOnce(LOG_DEBUG, "IC|CONS|" + s.id, s.id + " skipped: entry already consumed/too close");
            return false;
           }
        }

      s.entry_tf     = m_entry_tf;
      s.touch_mode   = m_cfg.touch_mode;
      s.state        = INTRADAY_DETECTED;
      s.created_time = TimeCurrent();
      s.expiry_time  = TimeCurrent()
                       + (datetime)((long)MaxAgeBars(s.source_tf) * PeriodSeconds(s.source_tf));

      //--- confluence flags (optional criteria - never validity here)
      datetime st = 0; double ex = 0;
      if(!s.sweep_present)
         s.sweep_present = RecentSweepBefore(slot, s.bullish, s.structure_time,
                                             m_cfg.sweep_rev_max_bars, st, ex);
      s.idm_confirmed = (m_idm != NULL && m_idm.Enabled() &&
                         m_idm.ConfirmedFor(s.bullish, s.structure_time));
      s.smt_confirmed = (m_smt != NULL && m_smt.Enabled() &&
                         m_smt.HasDivergence(s.bullish, s.structure_time));
      string qt_why = "";
      s.qt_confirmed  = (m_qt != NULL && m_qt.Enabled() && m_qt.EntryAllowed(qt_why));
      if(m_cfg.use_quality_scoring)
         CQualityScorer::Apply(s, s.family == SETUP_SWEEP_REVERSAL,
                               m_cfg.use_idm, m_cfg.use_smt, m_cfg.use_qt);
      else
        {
         s.quality_percent = 100.0;   // scoring off: validity alone decides
         s.quality_grade   = "N/A";
        }
      s.state = INTRADAY_VALIDATED;
      return true;
     }

   //--- structure-event families for one timeframe slot ---------------
   // Appends candidates to out[]. Called once per new bar of `tf`,
   // AFTER that TF's swings/structure engines were updated and BEFORE
   // the Sniper FSM may consume the entry-TF event.
   int               CollectFromStructure(const ENUM_TIMEFRAMES tf, IntradaySetup &out[])
     {
      if(!m_enabled) return 0;
      const int slot = SlotIndex(tf);
      if(slot < 0 || m_slot_structure[slot] == NULL) return 0;
      StructureEvent ev;
      if(!m_slot_structure[slot].LastEvent(ev)) return 0;
      if(!ev.valid || ev.confirm_time <= m_slot_last_event[slot]) return 0;
      m_slot_last_event[slot] = ev.confirm_time;

      int added = 0;
      const double pt  = SymbolInfoDouble(m_symbol, SYMBOL_POINT);
      const double tol = m_cfg.break_retest_tol_points * pt;
      const double buf = SlBuffer(tf);
      MqlRates r[];
      const int copied = (m_md != NULL ? m_md.GetClosedRates(m_symbol, tf, 60, r) : 0);

      //--- displacement quality flag (same threshold as the structure
      //    engine's MinimumDisplacementBodyATR input)
      double disp_min = 0.0;
      if(m_md != NULL && m_cfg.min_disp_body_atr > 0.0)
         disp_min = m_cfg.min_disp_body_atr * m_md.GetATR(m_symbol, tf, m_cfg.atr_period, 1);
      const bool displaced = (disp_min > 0.0 && ev.displacement_body >= disp_min);

      //--- 1) sweep reversal (mandatory: swept swing + reversal shift)
      if(m_cfg.enable_sweep_rev && ev.is_choch)
        {
         datetime swept_time = 0;
         double sweep_extreme = 0;
         if(RecentSweepBefore(slot, ev.bullish, ev.confirm_time,
                              m_cfg.sweep_rev_max_bars, swept_time, sweep_extreme))
           {
            // refine the extreme with the actual sweep bar's wick
            for(int i = 0; i < copied; ++i)
               if(r[i].time == swept_time)
                 {
                  sweep_extreme = ev.bullish ? r[i].low : r[i].high;
                  break;
                 }
            IntradaySetup s;
            s.Reset();
            s.family    = SETUP_SWEEP_REVERSAL;
            s.bullish   = ev.bullish;
            s.source_tf = tf;
            s.structure_time = ev.confirm_time;
            s.id        = BuildIntradaySetupId(s.family, tf, s.bullish, ev.confirm_time);
            double zh = 0, zl = 0;
            if(copied > 4 && FindEOBZone(r, copied, ev.break_time, ev.bullish,
                                         m_cfg.engulf_mode, m_cfg.min_engulf_body_ratio, zh, zl))
               s.zone_type = "EOB";
            else
              {
               double lvl = 0;
               if(copied > 4 && FindOCLLevel(r, copied, ev.break_time, ev.bullish, lvl))
                 {
                  zh = lvl + m_cfg.ocl_band_points * pt;
                  zl = lvl - m_cfg.ocl_band_points * pt;
                  s.zone_type = "OCL";
                 }
               else
                 {
                  BuildBreakRetestZone(ev.broken_level, tol, zh, zl);
                  s.zone_type = ev.bullish ? "RBS" : "SBR";
                 }
              }
            s.zone_high = zh;
            s.zone_low  = zl;
            s.entry_price = EntryFromZone(s.bullish, zh, zl, m_cfg.placement,
                                          m_cfg.custom_zone_percent);
            s.sweep_extreme = sweep_extreme;
            s.sweep_present = true;
            s.sl = s.bullish ? MathMin(zl, sweep_extreme) - buf
                             : MathMax(zh, sweep_extreme) + buf;
            s.displacement_confirmed = displaced;
            s.rationale = "sweep@" + TimeToString(swept_time, TIME_MINUTES) +
                          (ev.is_choch ? "+CHOCH" : "+BOS");
            if(FinalizeCandidate(s, slot))
              {
               const int n = ArraySize(out);
               ArrayResize(out, n + 1);
               out[n] = s;
               ++added;
              }
           }
        }

      //--- 2) EOB reaction
      if(m_cfg.enable_eob && copied > 4)
        {
         double zh = 0, zl = 0;
         if(FindEOBZone(r, copied, ev.break_time, ev.bullish,
                        m_cfg.engulf_mode, m_cfg.min_engulf_body_ratio, zh, zl))
           {
            IntradaySetup s;
            s.Reset();
            s.family    = SETUP_EOB_REACTION;
            s.bullish   = ev.bullish;
            s.source_tf = tf;
            s.structure_time = ev.confirm_time;
            s.id        = BuildIntradaySetupId(s.family, tf, s.bullish, ev.confirm_time);
            s.zone_type = "EOB";
            s.zone_high = zh;
            s.zone_low  = zl;
            s.entry_price = EntryFromZone(s.bullish, zh, zl, m_cfg.placement,
                                          m_cfg.custom_zone_percent);
            s.sl = s.bullish ? zl - buf : zh + buf;
            s.displacement_confirmed = displaced;
            s.rationale = (ev.is_choch ? "CHOCH" : "BOS") + string("@") +
                          DoubleToString(ev.broken_level, _Digits);
            if(FinalizeCandidate(s, slot))
              {
               const int n = ArraySize(out);
               ArrayResize(out, n + 1);
               out[n] = s;
               ++added;
              }
           }
        }

      //--- 3) OCL retest
      if(m_cfg.enable_ocl && copied > 4)
        {
         double lvl = 0;
         if(FindOCLLevel(r, copied, ev.break_time, ev.bullish, lvl))
           {
            IntradaySetup s;
            s.Reset();
            s.family    = SETUP_OCL_RETEST;
            s.bullish   = ev.bullish;
            s.source_tf = tf;
            s.structure_time = ev.confirm_time;
            s.id        = BuildIntradaySetupId(s.family, tf, s.bullish, ev.confirm_time);
            s.zone_type = "OCL";
            s.zone_high = lvl + m_cfg.ocl_band_points * pt;
            s.zone_low  = lvl - m_cfg.ocl_band_points * pt;
            s.entry_price = EntryFromZone(s.bullish, s.zone_high, s.zone_low,
                                          m_cfg.placement, m_cfg.custom_zone_percent);
            s.sl = s.bullish ? s.zone_low - buf : s.zone_high + buf;
            s.displacement_confirmed = displaced;
            s.rationale = "OCL " + DoubleToString(lvl, _Digits);
            if(FinalizeCandidate(s, slot))
              {
               const int n = ArraySize(out);
               ArrayResize(out, n + 1);
               out[n] = s;
               ++added;
              }
           }
        }

      //--- 4) RBS / SBR continuation
      if((ev.bullish && m_cfg.enable_rbs) || (!ev.bullish && m_cfg.enable_sbr))
        {
         IntradaySetup s;
         s.Reset();
         s.family    = ev.bullish ? SETUP_RBS_CONTINUATION : SETUP_SBR_CONTINUATION;
         s.bullish   = ev.bullish;
         s.source_tf = tf;
         s.structure_time = ev.confirm_time;
         s.id        = BuildIntradaySetupId(s.family, tf, s.bullish, ev.confirm_time);
         s.zone_type = ev.bullish ? "RBS" : "SBR";
         BuildBreakRetestZone(ev.broken_level, tol, s.zone_high, s.zone_low);
         s.entry_price = EntryFromZone(s.bullish, s.zone_high, s.zone_low,
                                       m_cfg.placement, m_cfg.custom_zone_percent);
         s.sl = s.bullish ? s.zone_low - buf : s.zone_high + buf;
         s.displacement_confirmed = displaced;
         s.rationale = (ev.is_choch ? "CHOCH" : "BOS") + string(" broke ") +
                       DoubleToString(ev.broken_level, _Digits);
         if(FinalizeCandidate(s, slot))
           {
            const int n = ArraySize(out);
            ArrayResize(out, n + 1);
            out[n] = s;
            ++added;
           }
        }
      return added;
     }

   //--- S/R reaction candidates ---------------------------------------
   int               CollectFromSR(IntradaySetup &out[])
     {
      if(!m_enabled || !m_cfg.enable_sr) return 0;
      int added = 0;
      for(int e = 0; e < m_sr_count; ++e)
        {
         if(m_sr[e] == NULL || !m_sr[e].Enabled()) continue;
         const ENUM_TIMEFRAMES tf = m_sr[e].Timeframe();
         const int slot = SlotIndex(tf);
         const double buf = SlBuffer(tf);
         for(int z = 0; z < m_sr[e].Count(); ++z)
           {
            SRZone zone;
            if(!m_sr[e].Get(z, zone) || !zone.valid) continue;
            if(SrAlreadyEmitted(tf, zone.anchor_time)) continue;
            IntradaySetup s;
            s.Reset();
            s.family    = zone.is_support ? SETUP_SR_SUPPORT : SETUP_SR_RESISTANCE;
            s.bullish   = zone.is_support;
            s.source_tf = tf;
            s.structure_time = zone.anchor_time;
            s.id        = BuildIntradaySetupId(s.family, tf, s.bullish, zone.anchor_time);
            s.zone_type = "SR";
            s.zone_high = zone.high;
            s.zone_low  = zone.low;
            s.entry_price = EntryFromZone(s.bullish, zone.high, zone.low,
                                          m_cfg.placement, m_cfg.custom_zone_percent);
            s.sl = s.bullish ? zone.low - buf : zone.high + buf;
            s.displacement_confirmed = false;
            s.rationale = StringFormat("S/R %d touches", zone.touches);
            if(FinalizeCandidate(s, slot >= 0 ? slot : 0))
              {
               RememberSrEmission(tf, zone.anchor_time);
               const int n = ArraySize(out);
               ArrayResize(out, n + 1);
               out[n] = s;
               ++added;
              }
           }
        }
      return added;
     }

   //--- QM candidates ---------------------------------------------------
   int               CollectFromQM(IntradaySetup &out[])
     {
      if(!m_enabled || !m_cfg.enable_qm) return 0;
      int added = 0;
      for(int e = 0; e < m_qm_count; ++e)
        {
         if(m_qm[e] == NULL || !m_qm[e].Enabled()) continue;
         const ENUM_TIMEFRAMES tf = m_qm[e].Timeframe();
         const int slot = SlotIndex(tf);
         const double buf = SlBuffer(tf);
         for(int d = 0; d < 2; ++d)
           {
            const bool bullish = (d == 0);
            QMPattern p;
            if(!m_qm[e].Get(bullish, p) || !p.valid) continue;
            m_qm[e].Consume(bullish);
            IntradaySetup s;
            s.Reset();
            s.family    = bullish ? SETUP_QM_BUY : SETUP_QM_SELL;
            s.bullish   = bullish;
            s.source_tf = tf;
            s.structure_time = p.break_time;
            s.id        = BuildIntradaySetupId(s.family, tf, bullish, p.break_time);
            s.zone_type = "QM";
            s.zone_high = p.zone_high;
            s.zone_low  = p.zone_low;
            s.entry_price = EntryFromZone(bullish, p.zone_high, p.zone_low,
                                          m_cfg.placement, m_cfg.custom_zone_percent);
            s.sl = bullish ? p.extreme_price - buf : p.extreme_price + buf;
            s.displacement_confirmed = false;
            s.rationale = StringFormat("QM shoulder %.5f broke %.5f",
                                       p.shoulder_price, p.broken_level);
            if(FinalizeCandidate(s, slot >= 0 ? slot : 0))
              {
               const int n = ArraySize(out);
               ArrayResize(out, n + 1);
               out[n] = s;
               ++added;
              }
           }
        }
      return added;
     }
  };

#endif // ALCHEMIST_INTRADAY_MQH
