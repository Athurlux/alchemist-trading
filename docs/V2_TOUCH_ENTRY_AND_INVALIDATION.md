# AlchemistEA v2 — Touch Entry & Structural Invalidation

## Philosophy

```
ANALYSIS FIRST  ->  ARM FIRST  ->  TOUCH EXECUTION SECOND
```

Setup **confirmation** (closed-bar structure, confirmed pivots, confirmed
sweep reclaim) happens BEFORE arming. Once armed, the entry level is known and
the first touch executes immediately — no candle-close wait, no rejection
candle, no second engulfing, no extra CHOCH after the touch.

## Touch modes (`IntradayTouchMode`)

**TOUCH_PENDING_LIMIT (default).** At arming: entry/SL/TP computed, volume
sized by the v1 RiskManager (with the context multiplier), broker-validated,
then one Buy/Sell Limit with attached SL/TP and server-side expiry
(= setup expiry) is placed through the v1 ExecutionEngine. Ticket + setup ID
recorded; cancellation conditions monitored continuously. Placement options:
proximal / midpoint (default) / distal / custom percentage.

**TOUCH_MARKET_ON_TICK.** The manager watches live bid/ask every tick:
- BUY triggers when `ask <= entry + TouchTolerancePoints`;
- SELL triggers when `bid >= entry − TouchTolerancePoints`;
then live gates re-check (protection, capacity, sizing, broker) and a market
order goes out on that same tick. Prices are tick-size-normalized. Transient
broker rejections (spread) leave the setup armed for the next touching tick;
structural failures cancel it.

## Fresh touch only (`RequireFreshTouchAfterArming`, default true)

At arming, the entry must still be AHEAD of price (buy: `ask > entry`; sell:
`bid < entry`) and at least `IntradayMinimumMoveAwayATR × ATR` away at
creation. If price consumed the entry before arming: `ENTRY_ALREADY_CONSUMED`
→ rejected, never chased, never retroactively executed. An un-armed VALIDATED
candidate whose entry gets touched is cancelled the same way.

## Pre-entry invalidation (armed setups are ephemeral)

Continuously monitored; any hit cancels the setup AND its resting pending
order (own magic only):

1. **OPPOSITE_STRUCTURE_INVALIDATION** — a newer confirmed opposite CHOCH/BOS
   on the setup's OWN source timeframe (`CancelOnOppositeStructure`).
2. **SUPERSEDED_BY_NEW_STRUCTURE** — a newer same-direction break on the same
   TF replaces the retest premise of RBS/SBR/OCL/EOB setups
   (`CancelOnNewerStructure`); the router also supersedes an older setup when
   a same-family/same-TF candidate from newer structure arrives. Family- and
   timeframe-aware: an M5 micro-BOS never cancels an M15/M30 setup.
3. **TARGET_REACHED_BEFORE_ENTRY** — evaluated on the closing side of the
   hypothetical position (buy: `bid ≥ TP`; sell: `ask ≤ TP`). Example: SELL
   entry 3350 / TP 3345, price falls through 3345 without touching 3350 → the
   move happened without us → cancel; a later return to 3350 can never fire it.
4. **INVALIDATION_BREACHED_BEFORE_ENTRY** — SL/invalidation level violated
   before entry (buy: `bid ≤ level`; sell: `ask ≥ level`) → cancelled
   permanently, never entered "on the way back".
5. **ZONE_EXPIRED** — per-source-TF age (`IntradayMaxAgeBarsM5/M15/M30`).
6. **ZONE_CONSUMED / ENTRY_ALREADY_CONSUMED** — freshness violated pre-arming.
7. **SESSION** — arming requires the trading window when enabled.
8. **ACCOUNT_PROTECTION_LOCK** — equity stop / emergency off cancels every
   pre-entry setup and its pendings (own orders only).
9. **MANUAL / EMERGENCY OFF** — panel controls respected.

## No resurrection

Terminal states (`COMPLETED`, `CANCELLED`, `EXPIRED`, `SUPERSEDED`) are final.
The setup ID enters a bounded dead list (persisted); the same ID can never be
re-added or re-armed — only a NEW qualifying structure event creates a new ID.
Old zones may remain drawn for history (`KeepHistoricalIntradayObjects`), but
they cannot trade.

## Pending-order ownership & reconciliation

Every pending belongs to symbol + magic + setup ID. `OnTradeTransaction`
reconciles: pending filled → `POSITION_OPEN` (by deal's order ticket);
pending cancelled/expired/rejected at the broker → terminal; position closed →
`COMPLETED` with realised PnL (+swap/commission) and MFE/MAE journaled.
Restart behaviour is described in V2_INTRADAY_ARCHITECTURE.md — a restart can
never duplicate an order.
