//+------------------------------------------------------------------+
//| StateStore.mqh - versioned key=value state file for restart      |
//| recovery. File: MQL5/Files/AlchemistEA_state_<sym>_<magic>.txt   |
//| (terminal-local Files folder; tester agents get their own        |
//| isolated sandbox, so backtests never read live state).           |
//+------------------------------------------------------------------+
#ifndef ALCHEMIST_STATESTORE_MQH
#define ALCHEMIST_STATESTORE_MQH

#include <Alchemist/Logger.mqh>

class CStateStore
  {
private:
   string            m_filename;
   CLogger          *m_log;
   string            m_keys[];
   string            m_values[];

   int               Find(const string key) const
     {
      for(int i = 0; i < ArraySize(m_keys); ++i)
         if(m_keys[i] == key) return i;
      return -1;
     }

public:
                     CStateStore(void) : m_log(NULL) {}

   void              Init(const string symbol, const long magic, CLogger *log)
     {
      m_filename = string(ALCH_EA_NAME) + "_state_" + symbol + "_" + (string)magic + ".txt";
      m_log = log;
     }

   void              Set(const string key, const string value)
     {
      const int idx = Find(key);
      if(idx >= 0) { m_values[idx] = value; return; }
      const int n = ArraySize(m_keys);
      ArrayResize(m_keys, n + 1);
      ArrayResize(m_values, n + 1);
      m_keys[n] = key;
      m_values[n] = value;
     }
   void              SetD(const string key, const double v)   { Set(key, DoubleToString(v, 8)); }
   void              SetI(const string key, const long v)     { Set(key, (string)v); }
   void              SetT(const string key, const datetime v) { Set(key, (string)(long)v); }

   string            Get(const string key, const string def = "") const
     {
      const int idx = Find(key);
      return (idx >= 0 ? m_values[idx] : def);
     }
   double            GetD(const string key, const double def = 0.0) const
     {
      const int idx = Find(key);
      return (idx >= 0 ? StringToDouble(m_values[idx]) : def);
     }
   long              GetI(const string key, const long def = 0) const
     {
      const int idx = Find(key);
      return (idx >= 0 ? StringToInteger(m_values[idx]) : def);
     }
   datetime          GetT(const string key, const datetime def = 0) const
     {
      return (datetime)GetI(key, (long)def);
     }

   bool              Save(void)
     {
      SetI("schema_version", ALCH_STATE_SCHEMA_VERSION);
      SetT("saved_at", TimeCurrent());
      const int h = FileOpen(m_filename, FILE_WRITE | FILE_TXT | FILE_ANSI);
      if(h == INVALID_HANDLE)
        {
         if(m_log != NULL) m_log.Warn("StateStore save failed: " + (string)GetLastError());
         return false;
        }
      for(int i = 0; i < ArraySize(m_keys); ++i)
         FileWriteString(h, m_keys[i] + "=" + m_values[i] + "\n");
      FileClose(h);
      return true;
     }

   // Returns false when no valid state exists (fresh start).
   bool              Load(void)
     {
      ArrayResize(m_keys, 0);
      ArrayResize(m_values, 0);
      if(!FileIsExist(m_filename)) return false;
      const int h = FileOpen(m_filename, FILE_READ | FILE_TXT | FILE_ANSI);
      if(h == INVALID_HANDLE) return false;
      while(!FileIsEnding(h))
        {
         const string line = FileReadString(h);
         const int eq = StringFind(line, "=");
         if(eq <= 0) continue;
         Set(StringSubstr(line, 0, eq), StringSubstr(line, eq + 1));
        }
      FileClose(h);
      const long schema = GetI("schema_version", -1);
      if(schema != ALCH_STATE_SCHEMA_VERSION)
        {
         if(m_log != NULL)
            m_log.Warn(StringFormat("State schema %d != %d - discarding state",
                       (int)schema, ALCH_STATE_SCHEMA_VERSION));
         ArrayResize(m_keys, 0);
         ArrayResize(m_values, 0);
         return false;
        }
      return true;
     }

   void              Clear(void)
     {
      ArrayResize(m_keys, 0);
      ArrayResize(m_values, 0);
      FileDelete(m_filename);
     }
  };

#endif // ALCHEMIST_STATESTORE_MQH
