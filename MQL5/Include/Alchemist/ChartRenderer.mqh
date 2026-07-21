//+------------------------------------------------------------------+
//| ChartRenderer.mqh - optional strategy drawings                   |
//| All objects carry the ALCH_ prefix; user objects are never       |
//| touched; historical object count is bounded.                     |
//+------------------------------------------------------------------+
#ifndef ALCHEMIST_CHARTRENDERER_MQH
#define ALCHEMIST_CHARTRENDERER_MQH

#include <Alchemist/AlchemistTypes.mqh>

class CChartRenderer
  {
private:
   string            m_symbol;
   bool              m_enabled;
   int               m_max_objects;
   bool              m_keep_history;
   string            m_prefix;

   void              TrimObjects(void)
     {
      const int total = ObjectsTotal(0, -1, -1);
      int own = 0;
      for(int i = total - 1; i >= 0; --i)
        {
         const string name = ObjectName(0, i, -1, -1);
         if(StringFind(name, m_prefix) == 0) ++own;
        }
      if(own <= m_max_objects) return;
      // delete oldest own objects first (by creation order = list order)
      int to_delete = own - m_max_objects;
      for(int i = 0; i < ObjectsTotal(0, -1, -1) && to_delete > 0; )
        {
         const string name = ObjectName(0, i, -1, -1);
         if(StringFind(name, m_prefix) == 0 &&
            StringFind(name, m_prefix + "PANEL") != 0 &&
            StringFind(name, m_prefix + "BTN") != 0)
           {
            ObjectDelete(0, name);
            --to_delete;
           }
         else ++i;
        }
     }

public:
                     CChartRenderer(void) : m_enabled(true), m_max_objects(200),
                                            m_keep_history(false), m_prefix(ALCH_OBJ_PREFIX) {}

   void              Configure(const string symbol, const bool enabled,
                               const int max_objects, const bool keep_history)
     {
      m_symbol      = symbol;
      m_enabled     = enabled;
      m_max_objects = MathMax(20, max_objects);
      m_keep_history= keep_history;
     }

   string            Name(const string kind, const datetime t) const
     {
      return m_prefix + m_symbol + "_" + kind + "_" + (string)(long)t;
     }

   void              DrawZone(const string kind, const datetime t1, const double p1,
                              const datetime t2, const double p2, const color clr)
     {
      if(!m_enabled) return;
      const string name = Name(kind, t1);
      if(ObjectFind(0, name) >= 0) ObjectDelete(0, name);
      ObjectCreate(0, name, OBJ_RECTANGLE, 0, t1, p1, t2, p2);
      ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
      ObjectSetInteger(0, name, OBJPROP_FILL, true);
      ObjectSetInteger(0, name, OBJPROP_BACK, true);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetString(0, name, OBJPROP_TOOLTIP, kind);
      TrimObjects();
     }

   void              DrawLevel(const string kind, const datetime t1, const double price,
                               const datetime t2, const color clr, const ENUM_LINE_STYLE style)
     {
      if(!m_enabled) return;
      const string name = Name(kind, t1);
      if(ObjectFind(0, name) >= 0) ObjectDelete(0, name);
      ObjectCreate(0, name, OBJ_TREND, 0, t1, price, t2, price);
      ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
      ObjectSetInteger(0, name, OBJPROP_STYLE, style);
      ObjectSetInteger(0, name, OBJPROP_RAY_RIGHT, false);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetString(0, name, OBJPROP_TOOLTIP, kind);
      TrimObjects();
     }

   void              DrawTrendline(const string kind, const datetime t1, const double p1,
                                   const datetime t2, const double p2, const color clr)
     {
      if(!m_enabled) return;
      const string name = Name(kind, t1);
      if(ObjectFind(0, name) >= 0) ObjectDelete(0, name);
      ObjectCreate(0, name, OBJ_TREND, 0, t1, p1, t2, p2);
      ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
      ObjectSetInteger(0, name, OBJPROP_RAY_RIGHT, true);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      TrimObjects();
     }

   void              DrawMarker(const string kind, const datetime t, const double price,
                                const color clr, const int arrow_code)
     {
      if(!m_enabled) return;
      const string name = Name(kind, t);
      if(ObjectFind(0, name) >= 0) ObjectDelete(0, name);
      ObjectCreate(0, name, OBJ_ARROW, 0, t, price);
      ObjectSetInteger(0, name, OBJPROP_ARROWCODE, arrow_code);
      ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      TrimObjects();
     }

   // Delete strategy drawings only (panel/buttons excluded via kind names).
   void              ClearDrawings(void)
     {
      for(int i = ObjectsTotal(0, -1, -1) - 1; i >= 0; --i)
        {
         const string name = ObjectName(0, i, -1, -1);
         if(StringFind(name, m_prefix) != 0) continue;
         if(StringFind(name, m_prefix + "PANEL") == 0) continue;
         if(StringFind(name, m_prefix + "BTN") == 0) continue;
         if(StringFind(name, m_prefix + "MANUAL_POI") == 0) continue; // user's manual zones
         ObjectDelete(0, name);
        }
     }

   // Full cleanup on deinit (panel + drawings, never user objects).
   void              ClearAllOwn(const bool keep_history)
     {
      for(int i = ObjectsTotal(0, -1, -1) - 1; i >= 0; --i)
        {
         const string name = ObjectName(0, i, -1, -1);
         if(StringFind(name, m_prefix) != 0) continue;
         if(StringFind(name, m_prefix + "MANUAL_POI") == 0) continue;
         if(keep_history &&
            StringFind(name, m_prefix + "PANEL") != 0 &&
            StringFind(name, m_prefix + "BTN") != 0) continue;
         ObjectDelete(0, name);
        }
     }
  };

#endif // ALCHEMIST_CHARTRENDERER_MQH
