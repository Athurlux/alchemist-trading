//+------------------------------------------------------------------+
//| EntryZoneEngine.mqh - LTF entry zone: Engulfing OB / OCL / RBS-SBR|
//|                                                                  |
//| Built from the LTF structure-shift displacement:                 |
//|  EOB - last opposing candle engulfed by the shift displacement   |
//|        (PDF: liquidity sweep makes it a stronger OB)             |
//|  OCL - open of the first displacement candle, +/- band           |
//|  RBS/SBR - the broken LTF structure level retested (breaker)     |
//|  BEST_CONFLUENCE - EOB if present, else OCL, else RBS/SBR        |
//+------------------------------------------------------------------+
#ifndef ALCHEMIST_ENTRYZONE_MQH
#define ALCHEMIST_ENTRYZONE_MQH

#include <Alchemist/StructureEngine.mqh>

class CEntryZoneEngine
  {
private:
   string            m_symbol;
   ENUM_TIMEFRAMES   m_tf;
   CMarketDataService *m_md;
   CLogger          *m_log;

   ENUM_ENTRY_ZONE_MODE m_mode;
   bool              m_use_ocl;
   bool              m_use_rbs_sbr;
   bool              m_use_engulfing;
   ENUM_ENGULFING_MODE m_engulf_mode;
   double            m_min_engulf_body_ratio;   // shift body / opposing body
   double            m_ocl_band_points;
   double            m_retest_tolerance_points;
   int               m_max_retest_bars;
   int               m_zone_expiry_bars;

   EntryZone         m_zone;

public:
   // engulfing check: does candle B engulf candle A? (public static: the
   // V2 intraday engine reuses this exact deterministic definition)
   static bool       Engulfs(const MqlRates &a, const MqlRates &b, const ENUM_ENGULFING_MODE mode)
     {
      if(mode == ENGULF_BODY)
        {
         const double a_hi = MathMax(a.open, a.close), a_lo = MathMin(a.open, a.close);
         const double b_hi = MathMax(b.open, b.close), b_lo = MathMin(b.open, b.close);
         return (b_hi >= a_hi && b_lo <= a_lo);
        }
      return (b.high >= a.high && b.low <= a.low);
     }

                     CEntryZoneEngine(void) : m_md(NULL), m_log(NULL),
                                              m_mode(EZ_BEST_CONFLUENCE),
                                              m_use_ocl(true), m_use_rbs_sbr(true),
                                              m_use_engulfing(true),
                                              m_engulf_mode(ENGULF_BODY),
                                              m_min_engulf_body_ratio(1.0),
                                              m_ocl_band_points(20),
                                              m_retest_tolerance_points(20),
                                              m_max_retest_bars(30),
                                              m_zone_expiry_bars(30)
     {
      m_zone.valid = false;
     }

   void              Configure(const string symbol, const ENUM_TIMEFRAMES tf,
                               CMarketDataService *md, CLogger *log,
                               const ENUM_ENTRY_ZONE_MODE mode,
                               const bool use_ocl, const bool use_rbs_sbr, const bool use_engulfing,
                               const ENUM_ENGULFING_MODE engulf_mode,
                               const double min_engulf_body_ratio,
                               const double ocl_band_points,
                               const double retest_tolerance_points,
                               const int max_retest_bars, const int zone_expiry_bars)
     {
      m_symbol = symbol;
      m_tf = tf;
      m_md = md;
      m_log = log;
      m_mode = mode;
      m_use_ocl = use_ocl;
      m_use_rbs_sbr = use_rbs_sbr;
      m_use_engulfing = use_engulfing;
      m_engulf_mode = engulf_mode;
      m_min_engulf_body_ratio = min_engulf_body_ratio;
      m_ocl_band_points = ocl_band_points;
      m_retest_tolerance_points = retest_tolerance_points;
      m_max_retest_bars = max_retest_bars;
      m_zone_expiry_bars = zone_expiry_bars;
     }

   bool              Get(EntryZone &out) const { out = m_zone; return m_zone.valid; }
   void              Reset(void) { m_zone.valid = false; }

   // Build the entry zone from a confirmed LTF structure shift.
   bool              BuildFromShift(const StructureEvent &ev)
     {
      m_zone.valid = false;
      MqlRates r[];
      const int copied = m_md.GetClosedRates(m_symbol, m_tf, 60, r);
      if(copied < 5) return false;

      int break_idx = -1;
      for(int i = 0; i < copied; ++i)
         if(r[i].time == ev.break_time) { break_idx = i; break; }
      if(break_idx < 0) return false;

      const double pt = SymbolInfoDouble(m_symbol, SYMBOL_POINT);

      //--- candidate: engulfing order block
      EntryZone eob; eob.valid = false;
      if(m_use_engulfing &&
         (m_mode == EZ_ENGULFING_OB || m_mode == EZ_BEST_CONFLUENCE))
        {
         // last opposing candle before the breaking candle
         for(int i = break_idx + 1; i < MathMin(copied - 1, break_idx + 15); ++i)
           {
            const bool opp = ev.bullish ? (r[i].close < r[i].open)
                                        : (r[i].close > r[i].open);
            if(!opp) continue;
            const double opp_body   = MathAbs(r[i].close - r[i].open);
            const double shift_body = MathAbs(r[break_idx].close - r[break_idx].open);
            const bool engulfed = Engulfs(r[i], r[break_idx], m_engulf_mode) ||
                                  (opp_body > 0 && shift_body / opp_body >= m_min_engulf_body_ratio);
            if(engulfed)
              {
               eob.valid = true;
               eob.kind  = "EOB";
               eob.high  = ev.bullish ? MathMax(r[i].open, r[i].close) : r[i].high;
               eob.low   = ev.bullish ? r[i].low : MathMin(r[i].open, r[i].close);
               eob.created = r[0].time;
              }
            break; // only the LAST opposing candle qualifies
           }
        }

      //--- candidate: OCL (open of first displacement candle)
      EntryZone ocl; ocl.valid = false;
      if(m_use_ocl && (m_mode == EZ_OCL || m_mode == EZ_BEST_CONFLUENCE))
        {
         // first displacement candle = candle after the last opposing candle,
         // fall back to the breaking candle itself
         int disp_idx = break_idx;
         for(int i = break_idx + 1; i < MathMin(copied - 1, break_idx + 15); ++i)
           {
            const bool opp = ev.bullish ? (r[i].close < r[i].open)
                                        : (r[i].close > r[i].open);
            if(opp) { disp_idx = i - 1; break; }
           }
         const double lvl = r[disp_idx].open;
         ocl.valid = true;
         ocl.kind  = "OCL";
         ocl.high  = lvl + m_ocl_band_points * pt;
         ocl.low   = lvl - m_ocl_band_points * pt;
         ocl.created = r[0].time;
        }

      //--- candidate: RBS/SBR (broken structure level retest)
      EntryZone brk; brk.valid = false;
      if(m_use_rbs_sbr && (m_mode == EZ_RBS_SBR || m_mode == EZ_BEST_CONFLUENCE))
        {
         brk.valid = true;
         brk.kind  = ev.bullish ? "RBS" : "SBR";
         brk.high  = ev.broken_level + m_retest_tolerance_points * pt;
         brk.low   = ev.broken_level - m_retest_tolerance_points * pt;
         brk.created = r[0].time;
        }

      //--- select
      EntryZone chosen; chosen.valid = false;
      switch(m_mode)
        {
         case EZ_ENGULFING_OB:    chosen = eob; break;
         case EZ_OCL:             chosen = ocl; break;
         case EZ_RBS_SBR:         chosen = brk; break;
         case EZ_BEST_CONFLUENCE:
            if(eob.valid)      chosen = eob;
            else if(ocl.valid) chosen = ocl;
            else               chosen = brk;
            break;
        }
      if(!chosen.valid) return false;
      chosen.expiry = r[0].time + (datetime)(MathMin(m_zone_expiry_bars, m_max_retest_bars)
                                             * PeriodSeconds(m_tf));
      m_zone = chosen;
      if(m_log != NULL)
         m_log.Info(StringFormat("Entry zone %s [%.5f .. %.5f] for %s shift",
                    m_zone.kind, m_zone.low, m_zone.high,
                    ev.bullish ? "bullish" : "bearish"));
      return true;
     }

   bool              Expired(const datetime now) const
     {
      return (m_zone.valid && m_zone.expiry > 0 && now >= m_zone.expiry);
     }
  };

#endif // ALCHEMIST_ENTRYZONE_MQH
