//+------------------------------------------------------------------+
//| POIEngine.mqh - higher-timeframe Point Of Interest construction  |
//|                                                                  |
//| Baseline (PDF final setups: "H1 POI"): after a confirmed HTF     |
//| BOS/CHOCH, the POI is built from the LAST OPPOSING CANDLE before |
//| the displacement leg that produced the break (bullish break ->   |
//| last bearish candle; bearish break -> last bullish candle).      |
//| Zone construction is configurable (full candle / body / OCL...). |
//+------------------------------------------------------------------+
#ifndef ALCHEMIST_POI_MQH
#define ALCHEMIST_POI_MQH

#include <Alchemist/StructureEngine.mqh>

class CPOIEngine
  {
private:
   string            m_symbol;
   ENUM_TIMEFRAMES   m_tf;
   CMarketDataService *m_md;
   CLogger          *m_log;

   ENUM_POI_MODE     m_mode;
   ENUM_POI_ZONE_MODE m_zone_mode;
   double            m_zone_pct;          // for ZONE_CUSTOM_PERCENTAGE
   int               m_max_age_bars;
   int               m_max_mitigations;
   bool              m_invalidate_on_close_through;
   double            m_invalidation_buffer_points;
   bool              m_require_fresh;
   double            m_ocl_band_points;   // half-width of the OCL band

   POIZone           m_poi;               // single active POI (one setup at a time)
   datetime          m_last_bar;
   bool              m_was_inside;        // visit tracking: mitigations count
                                          // zone ENTRIES, not bars spent inside

   void              BuildZoneFromCandle(const MqlRates &candle, const MqlRates &disp_candle,
                                         const bool bullish, POIZone &out)
     {
      const double body_hi = MathMax(candle.open, candle.close);
      const double body_lo = MathMin(candle.open, candle.close);
      const double pt      = SymbolInfoDouble(m_symbol, SYMBOL_POINT);
      switch(m_zone_mode)
        {
         case ZONE_FULL_CANDLE:
            out.high = candle.high; out.low = candle.low; break;
         case ZONE_BODY_ONLY:
            out.high = body_hi; out.low = body_lo; break;
         case ZONE_OPEN_TO_EXTREME:
            if(bullish) { out.high = candle.open;  out.low = candle.low;  }
            else        { out.high = candle.high;  out.low = candle.open; }
            break;
         case ZONE_OPEN_CLOSE_LEVEL:
           {
            // OCL: the open of the first displacement candle (== the
            // open/close boundary the PDF draws), extended by a band.
            const double lvl = disp_candle.open;
            out.high = lvl + m_ocl_band_points * pt;
            out.low  = lvl - m_ocl_band_points * pt;
            break;
           }
         case ZONE_CUSTOM_PERCENTAGE:
           {
            const double range = candle.high - candle.low;
            if(bullish) { out.low = candle.low; out.high = candle.low + range * m_zone_pct / 100.0; }
            else        { out.high = candle.high; out.low = candle.high - range * m_zone_pct / 100.0; }
            break;
           }
        }
      if(out.high < out.low) { const double t = out.high; out.high = out.low; out.low = t; }
     }

public:
                     CPOIEngine(void) : m_md(NULL), m_log(NULL),
                                        m_mode(POI_LAST_OPPOSING_CANDLE),
                                        m_zone_mode(ZONE_BODY_ONLY), m_zone_pct(50.0),
                                        m_max_age_bars(72), m_max_mitigations(1),
                                        m_invalidate_on_close_through(true),
                                        m_invalidation_buffer_points(0),
                                        m_require_fresh(true), m_ocl_band_points(30),
                                        m_last_bar(0), m_was_inside(false)
     {
      m_poi.active = false;
     }

   void              Configure(const string symbol, const ENUM_TIMEFRAMES tf,
                               CMarketDataService *md, CLogger *log,
                               const ENUM_POI_MODE mode, const ENUM_POI_ZONE_MODE zone_mode,
                               const double zone_pct, const int max_age_bars,
                               const int max_mitigations, const bool invalidate_on_close,
                               const double invalidation_buffer_points,
                               const bool require_fresh, const double ocl_band_points)
     {
      m_symbol                      = symbol;
      m_tf                          = tf;
      m_md                          = md;
      m_log                         = log;
      m_mode                        = mode;
      m_zone_mode                   = zone_mode;
      m_zone_pct                    = MathMax(1.0, MathMin(100.0, zone_pct));
      m_max_age_bars                = max_age_bars;
      m_max_mitigations             = max_mitigations;
      m_invalidate_on_close_through = invalidate_on_close;
      m_invalidation_buffer_points  = invalidation_buffer_points;
      m_require_fresh               = require_fresh;
      m_ocl_band_points             = ocl_band_points;
     }

   bool              HasActivePOI(void) const { return m_poi.active; }
   bool              Get(POIZone &out) const { out = m_poi; return m_poi.active; }
   void              Invalidate(const string reason)
     {
      if(!m_poi.active) return;
      m_poi.active      = false;
      m_poi.invalidated = true;
      if(m_log != NULL) m_log.Info("POI invalidated: " + reason);
     }

   // Create a POI from a confirmed HTF structure event. Scans back from the
   // breaking candle for the last opposing candle of the displacement leg.
   bool              CreateFromStructureEvent(const StructureEvent &ev)
     {
      if(m_mode == POI_MANUAL_CHART_OBJECT) return RefreshManualPOI(ev.bullish);
      MqlRates r[];
      const int copied = m_md.GetClosedRates(m_symbol, m_tf, 100, r);
      if(copied < 5) return false;

      // find the breaking candle in the closed series
      int break_idx = -1;
      for(int i = 0; i < copied; ++i)
         if(r[i].time == ev.break_time) { break_idx = i; break; }
      if(break_idx < 0) return false;

      // walk back for the last opposing candle before/at the displacement
      int opp_idx = -1;
      for(int i = break_idx; i < MathMin(copied - 1, break_idx + 30); ++i)
        {
         const bool candle_bear = (r[i].close < r[i].open);
         if(ev.bullish && candle_bear)  { opp_idx = i; break; }
         if(!ev.bullish && !candle_bear && r[i].close > r[i].open) { opp_idx = i; break; }
        }
      if(opp_idx < 0) return false;
      // displacement candle = first candle after the opposing candle
      const int disp_idx = opp_idx - 1;
      if(disp_idx < 0) return false;

      POIZone poi;
      poi.active          = true;
      poi.bullish         = ev.bullish;
      poi.created         = TimeCurrent();
      poi.src_candle_time = r[opp_idx].time;
      poi.first_touch     = 0;
      poi.mitigations     = 0;
      poi.touched         = false;
      poi.invalidated     = false;
      poi.source          = (m_zone_mode == ZONE_OPEN_CLOSE_LEVEL ? "OCL" : "OB");
      BuildZoneFromCandle(r[opp_idx], r[disp_idx], ev.bullish, poi);
      const double pt = SymbolInfoDouble(m_symbol, SYMBOL_POINT);
      poi.invalidation_price = ev.bullish
                               ? poi.low  - m_invalidation_buffer_points * pt
                               : poi.high + m_invalidation_buffer_points * pt;
      poi.expiry = (m_max_age_bars > 0
                    ? r[0].time + (datetime)(m_max_age_bars * PeriodSeconds(m_tf))
                    : 0);
      m_poi = poi;
      if(m_log != NULL)
         m_log.Info(StringFormat("New %s H1 POI [%.5f .. %.5f] src=%s from %s %s",
                    ev.bullish ? "bullish" : "bearish", m_poi.low, m_poi.high, m_poi.source,
                    ev.is_choch ? "CHOCH" : "BOS", TimeToString(ev.break_time)));
      return true;
     }

   // Manual POI: user draws a rectangle named ALCH_MANUAL_POI_BUY / _SELL.
   bool              RefreshManualPOI(const bool bullish)
     {
      const string name = ALCH_OBJ_PREFIX + string("MANUAL_POI_") + (bullish ? "BUY" : "SELL");
      if(ObjectFind(0, name) < 0) return false;
      const double p1 = ObjectGetDouble(0, name, OBJPROP_PRICE, 0);
      const double p2 = ObjectGetDouble(0, name, OBJPROP_PRICE, 1);
      POIZone poi;
      poi.active  = true;
      poi.bullish = bullish;
      poi.high    = MathMax(p1, p2);
      poi.low     = MathMin(p1, p2);
      poi.created = TimeCurrent();
      poi.src_candle_time = 0;
      poi.first_touch = 0; poi.mitigations = 0;
      poi.touched = false; poi.invalidated = false;
      poi.source  = "MANUAL";
      poi.invalidation_price = bullish ? poi.low : poi.high;
      poi.expiry  = 0;
      m_poi = poi;
      return true;
     }

   // Per-closed-bar maintenance: expiry, mitigation, invalidation.
   void              Update(void)
     {
      if(!m_poi.active || m_md == NULL) return;
      MqlRates r[];
      if(m_md.GetClosedRates(m_symbol, m_tf, 1, r) < 1) return;
      if(r[0].time == m_last_bar) return;
      m_last_bar = r[0].time;

      if(m_poi.expiry > 0 && r[0].time >= m_poi.expiry)
        {
         Invalidate("expired (age)");
         return;
        }
      // mitigation: count VISITS (outside -> inside transitions), so a
      // retrace resting inside the zone for several bars is one mitigation
      const bool inside = (r[0].low <= m_poi.high && r[0].high >= m_poi.low);
      if(inside && !m_was_inside)
        {
         if(!m_poi.touched) { m_poi.touched = true; m_poi.first_touch = r[0].time; }
         m_poi.mitigations++;
         if(m_require_fresh && m_max_mitigations > 0 && m_poi.mitigations > m_max_mitigations)
           {
            m_was_inside = inside;
            Invalidate("fully mitigated");
            return;
           }
        }
      m_was_inside = inside;
      // invalidation: confirmed close through the distal side
      if(m_invalidate_on_close_through)
        {
         if(m_poi.bullish && r[0].close < m_poi.invalidation_price)
            Invalidate("close below invalidation");
         else if(!m_poi.bullish && r[0].close > m_poi.invalidation_price)
            Invalidate("close above invalidation");
        }
     }

   // Live-tick touch check (allowed use of forming data: touch monitoring only)
   bool              IsPriceInside(const double price) const
     {
      return (m_poi.active && price <= m_poi.high && price >= m_poi.low);
     }

   void              RestoreState(const POIZone &poi) { m_poi = poi; }
  };

#endif // ALCHEMIST_POI_MQH
