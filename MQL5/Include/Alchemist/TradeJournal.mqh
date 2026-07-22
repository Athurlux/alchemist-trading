//+------------------------------------------------------------------+
//| TradeJournal.mqh - V2 trade-intelligence CSV                     |
//|                                                                  |
//| One row per TERMINAL setup outcome (completed, cancelled,        |
//| superseded, expired) for every family including unfilled setups. |
//| Foundation for offline analysis of which families perform - the  |
//| EA never reads this data back or alters its own strategy from it.|
//| File: AlchemistEA_<symbol>_<magic>_setups.csv                    |
//+------------------------------------------------------------------+
#ifndef ALCHEMIST_TRADEJOURNAL_MQH
#define ALCHEMIST_TRADEJOURNAL_MQH

#include <Alchemist/Logger.mqh>

class CTradeJournal
  {
private:
   string            m_filename;
   int               m_handle;
   CLogger          *m_log;
   long              m_max_size;

   void              EnsureOpen(void)
     {
      if(m_handle != INVALID_HANDLE) return;
      m_handle = FileOpen(m_filename, FILE_WRITE | FILE_READ | FILE_CSV | FILE_ANSI | FILE_SHARE_READ, ';');
      if(m_handle == INVALID_HANDLE)
        {
         if(m_log != NULL) m_log.Warn("TradeJournal open failed: " + (string)GetLastError());
         return;
        }
      FileSeek(m_handle, 0, SEEK_END);
      if(FileTell(m_handle) == 0)
         FileWrite(m_handle,
            "logged_at", "setup_id", "family", "final_state", "cancel_reason",
            "symbol", "direction", "source_tf", "htf_context",
            "zone_type", "zone_high", "zone_low", "entry", "sl", "tp", "planned_rr",
            "quality_pct", "grade", "sweep", "idm", "displacement", "smt", "qt",
            "created", "armed", "fill_price", "risk_money", "volume",
            "result_money", "result_r", "mfe_price", "mae_price", "mfe_r", "mae_r",
            "rationale");
     }

public:
                     CTradeJournal(void) : m_handle(INVALID_HANDLE), m_log(NULL),
                                           m_max_size(10 * 1024 * 1024) {}
                    ~CTradeJournal(void) { Shutdown(); }

   void              Init(const string symbol, const long magic, CLogger *log,
                          const long max_size)
     {
      m_filename = string(ALCH_EA_NAME) + "_" + symbol + "_" + (string)magic + "_setups.csv";
      m_log      = log;
      if(max_size > 0) m_max_size = max_size;
     }

   void              Shutdown(void)
     {
      if(m_handle != INVALID_HANDLE) { FileClose(m_handle); m_handle = INVALID_HANDLE; }
     }

   void              LogSetup(const string symbol, const IntradaySetup &s)
     {
      EnsureOpen();
      if(m_handle == INVALID_HANDLE) return;
      if(m_max_size > 0 && FileSize(m_handle) >= (ulong)m_max_size)
        {
         FileClose(m_handle);
         FileDelete(m_filename);   // simple rotation: truncate
         m_handle = INVALID_HANDLE;
         EnsureOpen();
         if(m_handle == INVALID_HANDLE) return;
        }
      const double stop_dist = MathAbs(s.entry_price - s.sl);
      const double denom = (s.risk_money != 0.0 ? MathAbs(s.risk_money) : 0.0);
      const double result_r = (denom > 0 ? s.result_money / denom : 0.0);
      const double mfe_r = (stop_dist > 0 ? s.mfe_price / stop_dist : 0.0);
      const double mae_r = (stop_dist > 0 ? s.mae_price / stop_dist : 0.0);
      FileSeek(m_handle, 0, SEEK_END);
      FileWrite(m_handle,
         TimeToString(TimeCurrent(), TIME_DATE | TIME_SECONDS),
         s.id, SetupFamilyToString(s.family), IntradayStateToString(s.state),
         CancelReasonToString(s.cancel_reason),
         symbol, s.bullish ? "BUY" : "SELL", TimeframeTag(s.source_tf),
         SetupContextToString(s.context),
         s.zone_type, DoubleToString(s.zone_high, 8), DoubleToString(s.zone_low, 8),
         DoubleToString(s.entry_price, 8), DoubleToString(s.sl, 8),
         DoubleToString(s.tp, 8), DoubleToString(s.planned_rr, 2),
         DoubleToString(s.quality_percent, 1), s.quality_grade,
         s.sweep_present ? "yes" : "no", s.idm_confirmed ? "yes" : "no",
         s.displacement_confirmed ? "yes" : "no",
         s.smt_confirmed ? "yes" : "no", s.qt_confirmed ? "yes" : "no",
         TimeToString(s.created_time, TIME_DATE | TIME_SECONDS),
         s.armed_time > 0 ? TimeToString(s.armed_time, TIME_DATE | TIME_SECONDS) : "",
         DoubleToString(s.fill_price, 8), DoubleToString(s.risk_money, 2),
         DoubleToString(s.volume, 2),
         DoubleToString(s.result_money, 2), DoubleToString(result_r, 2),
         DoubleToString(s.mfe_price, 8), DoubleToString(s.mae_price, 8),
         DoubleToString(mfe_r, 2), DoubleToString(mae_r, 2),
         s.rationale);
      FileFlush(m_handle);
     }
  };

#endif // ALCHEMIST_TRADEJOURNAL_MQH
