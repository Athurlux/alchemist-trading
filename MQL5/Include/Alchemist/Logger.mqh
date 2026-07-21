//+------------------------------------------------------------------+
//| Logger.mqh - structured logging, deduped alerts, CSV decision log|
//+------------------------------------------------------------------+
#ifndef ALCHEMIST_LOGGER_MQH
#define ALCHEMIST_LOGGER_MQH

#include <Alchemist/AlchemistTypes.mqh>

class CLogger
  {
private:
   ENUM_LOG_LEVEL    m_level;
   bool              m_write_csv;
   bool              m_write_transitions;
   bool              m_write_rejections;
   long              m_max_file_size;
   string            m_symbol;
   long              m_magic;
   int               m_csv_handle;
   int               m_txt_handle;
   //--- dedup memory for LogOnce / alerts
   string            m_seen_keys[];
   //--- alert channels
   bool              m_alert_terminal;
   bool              m_alert_push;
   bool              m_alert_email;

   bool              Seen(const string key)
     {
      for(int i = ArraySize(m_seen_keys) - 1; i >= 0; --i)
         if(m_seen_keys[i] == key) return true;
      const int n = ArraySize(m_seen_keys);
      // bounded memory: keep last 512 keys
      if(n >= 512)
        {
         for(int i = 0; i < n - 1; ++i) m_seen_keys[i] = m_seen_keys[i + 1];
         m_seen_keys[n - 1] = key;
        }
      else
        {
         ArrayResize(m_seen_keys, n + 1);
         m_seen_keys[n] = key;
        }
      return false;
     }

   void              RotateIfNeeded(int &handle, const string name)
     {
      if(handle == INVALID_HANDLE) return;
      if(m_max_file_size <= 0) return;
      if(FileSize(handle) < (ulong)m_max_file_size) return;
      FileClose(handle);
      FileDelete(name); // simple rotation: truncate
      handle = FileOpen(name, FILE_WRITE | FILE_READ | FILE_TXT | FILE_ANSI | FILE_SHARE_READ);
     }

   string            LevelTag(const ENUM_LOG_LEVEL l)
     {
      switch(l)
        {
         case LOG_ERROR:   return "ERROR";
         case LOG_WARNING: return "WARN ";
         case LOG_INFO:    return "INFO ";
         case LOG_DEBUG:   return "DEBUG";
         default:          return "TRACE";
        }
     }

public:
                     CLogger(void) : m_level(LOG_INFO), m_write_csv(false),
                                     m_write_transitions(true), m_write_rejections(true),
                                     m_max_file_size(5 * 1024 * 1024),
                                     m_csv_handle(INVALID_HANDLE), m_txt_handle(INVALID_HANDLE),
                                     m_alert_terminal(false), m_alert_push(false), m_alert_email(false)
     {
     }
                    ~CLogger(void) { Shutdown(); }

   void              Init(const string symbol, const long magic, const ENUM_LOG_LEVEL level,
                          const bool write_csv, const bool write_transitions,
                          const bool write_rejections, const long max_file_size,
                          const bool alert_terminal, const bool alert_push, const bool alert_email)
     {
      m_symbol            = symbol;
      m_magic             = magic;
      m_level             = level;
      m_write_csv         = write_csv;
      m_write_transitions = write_transitions;
      m_write_rejections  = write_rejections;
      m_max_file_size     = max_file_size;
      m_alert_terminal    = alert_terminal;
      m_alert_push        = alert_push;
      m_alert_email       = alert_email;
      if(m_write_csv)
        {
         const string name = string(ALCH_EA_NAME) + "_" + m_symbol + "_" + (string)m_magic + "_decisions.csv";
         m_csv_handle = FileOpen(name, FILE_WRITE | FILE_READ | FILE_CSV | FILE_ANSI | FILE_SHARE_READ, ';');
         if(m_csv_handle != INVALID_HANDLE)
           {
            FileSeek(m_csv_handle, 0, SEEK_END);
            if(FileTell(m_csv_handle) == 0)
               FileWrite(m_csv_handle, "time", "symbol", "setup_id", "state", "direction",
                         "price", "sl", "tp", "risk_money", "lot", "expected_loss",
                         "spread_pts", "decision", "reject_code", "detail");
           }
        }
     }

   void              Shutdown(void)
     {
      if(m_csv_handle != INVALID_HANDLE) { FileClose(m_csv_handle); m_csv_handle = INVALID_HANDLE; }
      if(m_txt_handle != INVALID_HANDLE) { FileClose(m_txt_handle); m_txt_handle = INVALID_HANDLE; }
     }

   void              Log(const ENUM_LOG_LEVEL level, const string msg)
     {
      if(level > m_level) return;
      PrintFormat("[%s] %s %s: %s", ALCH_EA_NAME, LevelTag(level), m_symbol, msg);
     }
   void              Error(const string msg)   { Log(LOG_ERROR,   msg); }
   void              Warn(const string msg)    { Log(LOG_WARNING, msg); }
   void              Info(const string msg)    { Log(LOG_INFO,    msg); }
   void              Debug(const string msg)   { Log(LOG_DEBUG,   msg); }
   void              Trace(const string msg)   { Log(LOG_TRACE,   msg); }

   // Log a message exactly once per unique key (state transitions etc.)
   void              LogOnce(const ENUM_LOG_LEVEL level, const string key, const string msg)
     {
      if(Seen(key)) return;
      Log(level, msg);
     }

   void              Transition(const string setup_id, const ENUM_SETUP_STATE from,
                                const ENUM_SETUP_STATE to, const string reason)
     {
      if(!m_write_transitions) return;
      const string key = "TR|" + setup_id + "|" + (string)from + ">" + (string)to;
      LogOnce(LOG_INFO, key, StringFormat("setup=%s %s -> %s (%s)",
              setup_id, SetupStateToString(from), SetupStateToString(to), reason));
     }

   void              Rejection(const string setup_id, const ENUM_REJECT_CODE code, const string detail)
     {
      if(!m_write_rejections) return;
      const string key = "RJ|" + setup_id + "|" + (string)code + "|" + detail;
      LogOnce(LOG_INFO, key, StringFormat("setup=%s REJECTED code=%s %s",
              setup_id, RejectCodeToString(code), detail));
     }

   void              Decision(const string setup_id, const string state, const string direction,
                              const double price, const double sl, const double tp,
                              const double risk_money, const double lot, const double expected_loss,
                              const double spread_pts, const string decision,
                              const ENUM_REJECT_CODE code, const string detail)
     {
      if(m_csv_handle == INVALID_HANDLE) return;
      RotateIfNeeded(m_csv_handle, string(ALCH_EA_NAME) + "_" + m_symbol + "_" + (string)m_magic + "_decisions.csv");
      FileSeek(m_csv_handle, 0, SEEK_END);
      FileWrite(m_csv_handle, TimeToString(TimeCurrent(), TIME_DATE | TIME_SECONDS), m_symbol,
                setup_id, state, direction, DoubleToString(price, 8), DoubleToString(sl, 8),
                DoubleToString(tp, 8), DoubleToString(risk_money, 2), DoubleToString(lot, 2),
                DoubleToString(expected_loss, 2), DoubleToString(spread_pts, 1),
                decision, RejectCodeToString(code), detail);
      FileFlush(m_csv_handle);
     }

   // Deduped alert to configured channels.
   void              Alert_(const string key, const string msg)
     {
      if(Seen("AL|" + key)) return;
      const string text = string(ALCH_EA_NAME) + " " + m_symbol + ": " + msg;
      Log(LOG_INFO, "ALERT " + msg);
      if(m_alert_terminal) Alert(text);
      if(m_alert_push)     SendNotification(text);
      if(m_alert_email)    SendMail(string(ALCH_EA_NAME) + " " + m_symbol, text);
     }
  };

#endif // ALCHEMIST_LOGGER_MQH
