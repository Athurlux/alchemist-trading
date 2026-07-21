//+------------------------------------------------------------------+
//| DashboardPanel.mqh - on-chart diagnostic panel + control buttons |
//+------------------------------------------------------------------+
#ifndef ALCHEMIST_DASHBOARD_MQH
#define ALCHEMIST_DASHBOARD_MQH

#include <Alchemist/AlchemistTypes.mqh>

#define ALCH_BTN_AUTOTRADE  "ALCH_BTN_AUTOTRADE"
#define ALCH_BTN_CLOSEALL   "ALCH_BTN_CLOSEALL"
#define ALCH_BTN_CANCELPEND "ALCH_BTN_CANCELPEND"
#define ALCH_BTN_RESETSETUP "ALCH_BTN_RESETSETUP"
#define ALCH_BTN_CLEARDRAW  "ALCH_BTN_CLEARDRAW"
#define ALCH_BTN_EMERGENCY  "ALCH_BTN_EMERGENCY"

class CDashboardPanel
  {
private:
   bool              m_enabled;
   int               m_x, m_y;
   int               m_row_h;
   int               m_rows_created;

   void              Label(const int row, const string text, const color clr = clrWhiteSmoke)
     {
      const string name = string(ALCH_OBJ_PREFIX) + "PANEL_ROW" + (string)row;
      if(ObjectFind(0, name) < 0)
        {
         ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0);
         ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
         ObjectSetInteger(0, name, OBJPROP_XDISTANCE, m_x);
         ObjectSetInteger(0, name, OBJPROP_YDISTANCE, m_y + row * m_row_h);
         ObjectSetInteger(0, name, OBJPROP_FONTSIZE, 8);
         ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
         ObjectSetString(0, name, OBJPROP_FONT, "Consolas");
        }
      ObjectSetString(0, name, OBJPROP_TEXT, text);
      ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
      if(row + 1 > m_rows_created) m_rows_created = row + 1;
     }

   void              Button(const string name, const string text, const int x, const int y,
                            const int w, const color bg)
     {
      if(ObjectFind(0, name) < 0)
        {
         ObjectCreate(0, name, OBJ_BUTTON, 0, 0, 0);
         ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
         ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
         ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
         ObjectSetInteger(0, name, OBJPROP_XSIZE, w);
         ObjectSetInteger(0, name, OBJPROP_YSIZE, 18);
         ObjectSetInteger(0, name, OBJPROP_FONTSIZE, 7);
         ObjectSetInteger(0, name, OBJPROP_BGCOLOR, bg);
         ObjectSetInteger(0, name, OBJPROP_COLOR, clrWhite);
        }
      ObjectSetString(0, name, OBJPROP_TEXT, text);
     }

public:
                     CDashboardPanel(void) : m_enabled(true), m_x(10), m_y(20),
                                             m_row_h(14), m_rows_created(0) {}

   void              Configure(const bool enabled, const int x = 10, const int y = 20)
     {
      m_enabled = enabled;
      m_x = x;
      m_y = y;
     }

   void              CreateButtons(const bool autotrade_on)
     {
      if(!m_enabled) return;
      const int bx = m_x + 340;
      Button(ALCH_BTN_AUTOTRADE,  autotrade_on ? "Auto: ON" : "Auto: OFF",
             bx, m_y,       90, autotrade_on ? clrSeaGreen : clrFireBrick);
      Button(ALCH_BTN_CLOSEALL,   "Close EA Pos",   bx, m_y + 22,  90, clrDarkSlateGray);
      Button(ALCH_BTN_CANCELPEND, "Cancel Pending", bx, m_y + 44,  90, clrDarkSlateGray);
      Button(ALCH_BTN_RESETSETUP, "Reset Setup",    bx, m_y + 66,  90, clrDarkSlateGray);
      Button(ALCH_BTN_CLEARDRAW,  "Clear Drawings", bx, m_y + 88,  90, clrDarkSlateGray);
      Button(ALCH_BTN_EMERGENCY,  "EMERGENCY OFF",  bx, m_y + 110, 90, clrMaroon);
     }

   void              SetAutotradeButton(const bool on)
     {
      if(!m_enabled) return;
      ObjectSetString(0, ALCH_BTN_AUTOTRADE, OBJPROP_TEXT, on ? "Auto: ON" : "Auto: OFF");
      ObjectSetInteger(0, ALCH_BTN_AUTOTRADE, OBJPROP_BGCOLOR, on ? clrSeaGreen : clrFireBrick);
      ObjectSetInteger(0, ALCH_BTN_AUTOTRADE, OBJPROP_STATE, false);
     }

   void              ResetButtonState(const string name)
     {
      ObjectSetInteger(0, name, OBJPROP_STATE, false);
     }

   // rows[] pre-formatted "key: value" strings
   void              Render(const string &rows[])
     {
      if(!m_enabled) return;
      const int n = ArraySize(rows);
      for(int i = 0; i < n; ++i)
         Label(i, rows[i]);
      // blank surplus rows from a previous render
      for(int i = n; i < m_rows_created; ++i)
         Label(i, "");
     }
  };

#endif // ALCHEMIST_DASHBOARD_MQH
