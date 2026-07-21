# AlchemistEA — Assumptions

Operational assumptions beyond the strategy rules themselves (see AMBIGUITIES_AND_DECISIONS.md for strategy-level interpretation decisions).

## Market & data
1. Broker provides M1/M3/M5/M15/H1/D1/W1 history for the chart symbol; the EA waits/retries on incomplete history and skips logic for bars it cannot load.
2. `SERIES_LASTBAR_DATE` is the authoritative new-bar clock per timeframe.
3. In the Strategy Tester, `TimeGMT()` may equal server time; therefore **backtests should use `SessionClockMode=CLOCK_SERVER_TIME` or `CLOCK_CUSTOM_OFFSET`** for reproducible session/QT behaviour.
4. Tick-level POI touch detection in the tester requires "Every tick based on real ticks" for fidelity; on "1 minute OHLC" the touch resolves at M1 granularity (documented tester limitation).

## Account & broker
5. Account currency is arbitrary (incl. cent accounts): all risk maths go through `OrderCalcProfit`/`OrderCalcMargin` in account currency — no pip-value constants anywhere.
6. Netting accounts: the EA blocks entries whenever a foreign (non-magic) position exists on the symbol, because netting would merge positions and ownership could not be established.
7. Hedging accounts: positions are identified by ticket + magic; `BlockWhenManualPositionExists=true` still blocks by default to avoid interacting with manual trading.
8. Commission is not always reported pre-trade; `EstimatedCommissionPerLotRoundTurn` is a user-supplied estimate included in expected-loss maths.
9. One EA instance per (symbol, magic). Running two instances with the same magic on the same symbol is unsupported.

## Sequencing & state
10. One setup at a time per instance (the PDF teaches a single-setup sequence). Parallel setups on one symbol are out of scope for v1.
11. "Session" for `MaximumTradesPerSession` = the configured trading window; v1 supports one window per day.
12. Persisted state is only restored when its schema version matches, its anchors match the current day/week, referenced tickets still exist, and expiries have not passed; otherwise the EA starts fresh (and says so in the log).
13. After a restart with an open EA position, the FSM resumes in POSITION_MANAGEMENT; if the position closed while offline the setup completes through the normal cooldown path.
14. `DRY_RUN` completes the setup cycle immediately after logging the hypothetical order (no fill can ever arrive), so the FSM does not hang in ORDER_SUBMITTED.

## Risk framing
15. The default preset (0.5% equity risk, RR 2.0, 2 trades/day, daily −2%, weekly −4%) is a conservative starting point, not an optimum.
16. The EA never promises profitability; it promises faithful execution of the documented rules.
