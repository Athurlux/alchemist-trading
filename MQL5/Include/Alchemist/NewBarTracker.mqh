//+------------------------------------------------------------------+
//| NewBarTracker.mqh - closed-bar detection per (symbol, timeframe) |
//+------------------------------------------------------------------+
#ifndef ALCHEMIST_NEWBAR_MQH
#define ALCHEMIST_NEWBAR_MQH

class CNewBarTracker
  {
private:
   string            m_keys[];
   datetime          m_last[];

   int               Find(const string key)
     {
      for(int i = 0; i < ArraySize(m_keys); ++i)
         if(m_keys[i] == key) return i;
      return -1;
     }

public:
   // Returns true exactly once per newly opened bar of (symbol, tf).
   // The first call after start returns false (primes the tracker) so
   // that logic never fires on a partially observed bar.
   bool              IsNewBar(const string symbol, const ENUM_TIMEFRAMES tf)
     {
      const datetime t = (datetime)SeriesInfoInteger(symbol, tf, SERIES_LASTBAR_DATE);
      if(t == 0) return false;
      const string key = symbol + "#" + (string)tf;
      const int idx = Find(key);
      if(idx < 0)
        {
         const int n = ArraySize(m_keys);
         ArrayResize(m_keys, n + 1);
         ArrayResize(m_last, n + 1);
         m_keys[n] = key;
         m_last[n] = t;
         return false;
        }
      if(m_last[idx] == t) return false;
      m_last[idx] = t;
      return true;
     }

   datetime          LastBarTime(const string symbol, const ENUM_TIMEFRAMES tf)
     {
      const int idx = Find(symbol + "#" + (string)tf);
      return (idx < 0 ? 0 : m_last[idx]);
     }
  };

#endif // ALCHEMIST_NEWBAR_MQH
