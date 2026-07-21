//+------------------------------------------------------------------+
//| MarketDataService.mqh - cached rates access + ATR handles        |
//+------------------------------------------------------------------+
#ifndef ALCHEMIST_MARKETDATA_MQH
#define ALCHEMIST_MARKETDATA_MQH

#include <Alchemist/Logger.mqh>

class CMarketDataService
  {
private:
   CLogger          *m_log;
   //--- ATR handle cache
   string            m_atr_keys[];
   int               m_atr_handles[];

   int               FindAtr(const string key)
     {
      for(int i = 0; i < ArraySize(m_atr_keys); ++i)
         if(m_atr_keys[i] == key) return i;
      return -1;
     }

public:
                     CMarketDataService(void) : m_log(NULL) {}

   void              Init(CLogger *log) { m_log = log; }

   void              Shutdown(void)
     {
      for(int i = 0; i < ArraySize(m_atr_handles); ++i)
         if(m_atr_handles[i] != INVALID_HANDLE)
            IndicatorRelease(m_atr_handles[i]);
      ArrayResize(m_atr_handles, 0);
      ArrayResize(m_atr_keys, 0);
     }

   // Copy `count` CLOSED bars starting at shift 1 (index 0 of result =
   // most recent closed bar). Returns number copied, -1 on failure.
   int               GetClosedRates(const string symbol, const ENUM_TIMEFRAMES tf,
                                    const int count, MqlRates &rates[])
     {
      ArraySetAsSeries(rates, true);
      const int copied = CopyRates(symbol, tf, 1, count, rates);
      if(copied <= 0 && m_log != NULL)
         m_log.Debug(StringFormat("CopyRates failed %s %s count=%d err=%d",
                     symbol, EnumToString(tf), count, GetLastError()));
      return copied;
     }

   // ATR value of a CLOSED bar (shift >= 1). Returns 0.0 on failure.
   double            GetATR(const string symbol, const ENUM_TIMEFRAMES tf,
                            const int period, const int shift = 1)
     {
      const string key = symbol + "#" + (string)tf + "#" + (string)period;
      int idx = FindAtr(key);
      if(idx < 0)
        {
         const int h = iATR(symbol, tf, period);
         if(h == INVALID_HANDLE)
           {
            if(m_log != NULL) m_log.Warn("iATR handle failed for " + key);
            return 0.0;
           }
         idx = ArraySize(m_atr_keys);
         ArrayResize(m_atr_keys, idx + 1);
         ArrayResize(m_atr_handles, idx + 1);
         m_atr_keys[idx]    = key;
         m_atr_handles[idx] = h;
        }
      double buf[1];
      if(CopyBuffer(m_atr_handles[idx], 0, shift, 1, buf) != 1)
         return 0.0;
      return buf[0];
     }

   bool              HasHistory(const string symbol, const ENUM_TIMEFRAMES tf, const int min_bars)
     {
      return (Bars(symbol, tf) >= min_bars);
     }
  };

#endif // ALCHEMIST_MARKETDATA_MQH
