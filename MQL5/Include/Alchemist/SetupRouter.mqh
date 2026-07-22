//+------------------------------------------------------------------+
//| SetupRouter.mqh - central candidate routing / conflict rules (V2)|
//|                                                                  |
//| Receives normalized IntradaySetup candidates (from the intraday  |
//| engine) plus the Sniper FSM's live state, and decides what may   |
//| enter the ArmedSetupManager. Rules:                              |
//|  A. same setup ID (live or dead): never duplicate.               |
//|  B. same direction + materially same zone: keep the incumbent    |
//|     (confluence) unless the newcomer stems from NEWER structure  |
//|     of the same family+TF, which supersedes the old one.         |
//|  C. older candidate superseded by newer structure: cancelled.    |
//|  D. opposite candidates: an already-submitted/live commitment    |
//|     has priority; otherwise the newer structure wins.            |
//|  E. capacity: bounded by the manager's armed cap.                |
//|  F. Sniper vs intraday: an in-flight Sniper setup in the same    |
//|     direction with an overlapping zone blocks the duplicate.     |
//| Every decision is logged.                                        |
//+------------------------------------------------------------------+
#ifndef ALCHEMIST_SETUPROUTER_MQH
#define ALCHEMIST_SETUPROUTER_MQH

#include <Alchemist/ArmedSetupManager.mqh>

enum ENUM_ROUTE_DECISION
  {
   ROUTE_ACCEPT = 0,
   ROUTE_REJECT_DUPLICATE,
   ROUTE_REJECT_DEAD,
   ROUTE_REJECT_CONFLUENCE,     // same idea already live - not an error
   ROUTE_REJECT_OPPOSITE,
   ROUTE_REJECT_SNIPER_CONFLICT,
   ROUTE_REJECT_CAPACITY,
   ROUTE_ACCEPT_SUPERSEDES      // accepted; superseded_id must be cancelled
  };

class CSetupRouter
  {
private:
   CLogger          *m_log;
   CArmedSetupManager *m_manager;

   void              LogDecision(const IntradaySetup &c, const ENUM_ROUTE_DECISION d,
                                 const string extra)
     {
      if(m_log == NULL) return;
      string name = "";
      switch(d)
        {
         case ROUTE_ACCEPT:                name = "ACCEPT"; break;
         case ROUTE_ACCEPT_SUPERSEDES:     name = "ACCEPT_SUPERSEDES"; break;
         case ROUTE_REJECT_DUPLICATE:      name = "REJECT_DUPLICATE"; break;
         case ROUTE_REJECT_DEAD:           name = "REJECT_DEAD_ID"; break;
         case ROUTE_REJECT_CONFLUENCE:     name = "REJECT_CONFLUENCE"; break;
         case ROUTE_REJECT_OPPOSITE:       name = "REJECT_OPPOSITE_CONFLICT"; break;
         case ROUTE_REJECT_SNIPER_CONFLICT:name = "REJECT_SNIPER_CONFLICT"; break;
         case ROUTE_REJECT_CAPACITY:       name = "REJECT_CAPACITY"; break;
        }
      m_log.LogOnce(LOG_INFO, "RT|" + c.id + "|" + name,
                    "Router " + name + " " + c.id + (extra == "" ? "" : " " + extra));
     }

public:
                     CSetupRouter(void) : m_log(NULL), m_manager(NULL) {}

   void              Configure(CLogger *log, CArmedSetupManager *manager)
     {
      m_log     = log;
      m_manager = manager;
     }

   //--- pure overlap test (testable) ----------------------------------
   static bool       ZonesOverlap(const double a_high, const double a_low,
                                  const double b_high, const double b_low)
     {
      return (a_low <= b_high && a_high >= b_low);
     }

   // Pure core decision, independent of manager storage (testable).
   // existing[] = current non-terminal setups; sniper_* describe the FSM.
   static ENUM_ROUTE_DECISION DecideCore(const IntradaySetup &c,
                                         const IntradaySetup &existing[],
                                         const int existing_count,
                                         const bool sniper_active,
                                         const bool sniper_bullish,
                                         const double sniper_zone_high,
                                         const double sniper_zone_low,
                                         const int armed_count,
                                         const int max_armed,
                                         string &superseded_id)
     {
      superseded_id = "";
      //--- A: duplicates
      for(int i = 0; i < existing_count; ++i)
         if(existing[i].id == c.id) return ROUTE_REJECT_DUPLICATE;

      //--- F: sniper conflict (same direction, overlapping zone)
      if(sniper_active && sniper_bullish == c.bullish &&
         ZonesOverlap(c.zone_high, c.zone_low, sniper_zone_high, sniper_zone_low))
         return ROUTE_REJECT_SNIPER_CONFLICT;

      //--- B/C/D against live setups
      bool supersedes = false;
      for(int i = 0; i < existing_count; ++i)
        {
         const ENUM_INTRADAY_SETUP_STATE st = existing[i].state;
         if(IntradayStateIsTerminal(st)) continue;
         if(existing[i].bullish == c.bullish)
           {
            if(!ZonesOverlap(c.zone_high, c.zone_low,
                             existing[i].zone_high, existing[i].zone_low)) continue;
            // same family + same source TF + newer structure -> supersede
            if(existing[i].family == c.family && existing[i].source_tf == c.source_tf &&
               c.structure_time > existing[i].structure_time &&
               st != INTRADAY_POSITION_OPEN)
              {
               superseded_id = existing[i].id;
               supersedes = true;
               continue;
              }
            // otherwise the incumbent represents the same market idea
            return ROUTE_REJECT_CONFLUENCE;
           }
         else
           {
            // opposite direction
            if(st == INTRADAY_ORDER_SUBMITTED || st == INTRADAY_POSITION_OPEN)
               return ROUTE_REJECT_OPPOSITE;         // live commitment priority
            if(c.structure_time > existing[i].structure_time)
              {
               // newer structure wins; the manager's OnStructureEvent has
               // usually cancelled the old one already - flag it here too
               if(superseded_id == "") superseded_id = existing[i].id;
               supersedes = true;
               continue;
              }
            return ROUTE_REJECT_OPPOSITE;
           }
        }
      //--- E: capacity (a superseding candidate frees its own slot)
      if(!supersedes && armed_count >= max_armed) return ROUTE_REJECT_CAPACITY;
      return supersedes ? ROUTE_ACCEPT_SUPERSEDES : ROUTE_ACCEPT;
     }

   // Full routing step: decide, apply supersession, add to the manager.
   // sniper_* mirror the FSM (active = ENTRY_READY..POSITION_MANAGEMENT).
   ENUM_ROUTE_DECISION Route(const IntradaySetup &candidate,
                             const bool sniper_active, const bool sniper_bullish,
                             const double sniper_zone_high, const double sniper_zone_low)
     {
      if(m_manager == NULL) return ROUTE_REJECT_CAPACITY;
      if(m_manager.IsDeadId(candidate.id))
        {
         LogDecision(candidate, ROUTE_REJECT_DEAD, "");
         return ROUTE_REJECT_DEAD;
        }
      //--- snapshot live setups
      IntradaySetup existing[];
      const int n = m_manager.Count();
      ArrayResize(existing, n);
      for(int i = 0; i < n; ++i) m_manager.Get(i, existing[i]);

      string superseded = "";
      const ENUM_ROUTE_DECISION d =
         DecideCore(candidate, existing, n, sniper_active, sniper_bullish,
                    sniper_zone_high, sniper_zone_low,
                    m_manager.ArmedOrPendingCount(), m_manager.MaxArmed(), superseded);
      if(d == ROUTE_ACCEPT || d == ROUTE_ACCEPT_SUPERSEDES)
        {
         if(superseded != "")
            m_manager.CancelById(superseded, CANCEL_SUPERSEDED);
         if(!m_manager.Add(candidate))
           {
            LogDecision(candidate, ROUTE_REJECT_CAPACITY, "manager full");
            return ROUTE_REJECT_CAPACITY;
           }
        }
      LogDecision(candidate, d, superseded == "" ? "" : "supersedes " + superseded);
      return d;
     }
  };

#endif // ALCHEMIST_SETUPROUTER_MQH
