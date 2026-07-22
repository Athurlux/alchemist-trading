# AlchemistEA v2 — Intraday Architecture

V2 separates five concerns that v1 fused inside one state machine:

```
MARKET CONTEXT      H1 bias (kept) + M15/M30 structure contexts (new)
SETUP VALIDATION    per-family mandatory rules (IntradayOpportunityEngine)
SETUP QUALITY       normalized optional-confluence score (QualityScorer)
ENTRY EXECUTION     touch-based, via the ONE shared protected path
RISK MANAGEMENT     unchanged v1 RiskManager/BrokerValidator/AccountProtection
```

## Module graph

```
                          MARKET DATA (MarketDataService)
                                     |
        +---------------+------------+-------------+
        |               |            |             |
   H1 CONTEXT      M15 CONTEXT   M30 CONTEXT   ENTRY-TF CONTEXT
   (v1 engines)    (ctx1 swings  (ctx2 swings  (v1 LTF swings/
                    + structure)  + structure)  structure/IDM)
        |               |            |             |
        v               +-----+------+------+------+
  SNIPER FSM                  |
  (SetupStateMachine,   IntradayOpportunityEngine
   UNCHANGED sequence)   | RBS/SBR | OCL | EOB | SweepRev |
        |                | + SupportResistanceEngine (S/R) |
        |                | + QMEngine (QM, supplementary)  |
        |                            |
        |                      SetupRouter  (dedup / conflict /
        |                            |       supersession / sniper-overlap)
        +-------------+--------------+
                      |
              ArmedSetupManager   (lifecycle, fresh-touch, tick
                      |            invalidation, pending ownership,
                      |            persistence, no-resurrection)
                      v
        TOUCH / PENDING EXECUTION (EA: PlaceIntradayPending /
                      |            ExecuteIntradayMarket)
                      v
        RiskManager -> BrokerValidator -> ExecutionEngine
                      |
              PositionManager (+ MFE/MAE tracking)
                      |
              TradeJournal (setup intelligence CSV)
```

RiskManager, BrokerValidator, ExecutionEngine and PositionManager are **not**
duplicated — both the Sniper and every intraday family execute through the
same instances and the same account-protection gates.

## Event responsibilities (OnTick)

| Event | Work |
|---|---|
| every tick | Sniper POI-touch; intraday touch triggers (ARMED market-on-tick); tick-level pre-entry invalidation (target-reached, invalidation-breached, consumed-entry); MFE/MAE tracking; equity-stop flatten |
| new H1 bar | v1: H1 swings/structure → POI |
| new M30 bar (ctx2) | ctx2 swings/structure → manager invalidation → S/R → QM → candidates |
| new M15 bar (ctx1) | same for ctx1 |
| new entry-TF bar | v1 updates; then intraday reads the entry-TF structure event **before** the Sniper FSM may consume it → candidates → routing → aging → arming → pending placement → journal drain; then the Sniper FSM step |
| OnTimer (1 s) | panel, journal drain, state persistence |
| OnTradeTransaction | fills/closes/cancellations reconciled to Sniper (by FSM ticket) or intraday (by pending ticket / position id), never both |

Nothing scans hundreds of bars per tick: all detection is closed-bar gated;
the per-tick loop is O(active setups + open positions) with constant-time
price checks.

## State ownership

- The Sniper FSM owns exactly its v1 state (unchanged persistence keys).
- The ArmedSetupManager owns all intraday setups (new `im_*` keys, schema v2).
- Completing an intraday setup never resets Sniper state; a Sniper trade
  never mutates intraday setups (the router only *reads* FSM state).
- Every broker object is owned by symbol + MagicNumber + setup ID; foreign
  and manual orders are never touched.

## Persistence / restart

`ALCH_STATE_SCHEMA_VERSION = 2`. v1 state files fail the schema check and are
discarded with a log line (documented migration: stale setup state is reset,
risk settings are never altered). On restart the manager reconciles each
persisted setup against the actual broker book:

- `ORDER_SUBMITTED` + ticket still resting → adopted (never re-sent);
- ticket gone but a position with that ticket exists → adopted as open;
- ticket gone entirely → `CANCELLED (STALE_AFTER_RESTART)`, ID goes to the
  dead list — **a restart can never duplicate an order**;
- `POSITION_OPEN` + position gone → completed (closed while offline);
- expired `VALIDATED/ARMED` → expired.
