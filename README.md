# AlchemistEA v2 — MetaTrader 5 Expert Advisor

Systematic implementation of the trading methodology in
`reference/Alchemist-concepts-in-forex-trading.pdf`. **v2** adds an intraday
opportunity engine (RBS/SBR, OCL, EOB, sweep-reversal, deterministic S/R and
supplementary QM families on M5/M15/M30, touch-based execution, setup routing
and trade-intelligence logging) alongside the original v1 "Sniper" sequence,
which is preserved unchanged (`EnableIntradayEngine=false` = legacy
behaviour). See `docs/V2_INTRADAY_ARCHITECTURE.md`. This directory is a
self-contained MQL5 project, unrelated to the hotspot system in the rest of
the repository.

**No profitability claim is made.** The EA's contract is: execute the
documented deterministic rules faithfully and safely. It uses no martingale,
no grid, no averaging down, no DLLs, no network calls, no account locks.

## Layout

```
trading/
  MQL5/Experts/AlchemistEA/AlchemistEA.mq5   the EA
  MQL5/Include/Alchemist/*.mqh               30 modules (23 v1 + 7 v2)
  MQL5/Scripts/AlchemistTests/*.mq5          15 deterministic test scripts
  docs/                                      spec, ambiguities, assumptions,
                                             architecture, inputs, test plan
  presets/                                   8 .set presets (v2: Legacy_Sniper,
                                             XAUUSD_Intraday, ..._SignalOnly)
```

## Install & compile

1. Open your MT5 data folder (`File → Open Data Folder`).
2. Copy `MQL5/Experts/AlchemistEA` → `MQL5/Experts/`,
   `MQL5/Include/Alchemist` → `MQL5/Include/`,
   `MQL5/Scripts/AlchemistTests` → `MQL5/Scripts/`.
3. MetaEditor → `Experts/AlchemistEA/AlchemistEA.mq5` → Compile (F7).
   Target: 0 errors, 0 warnings. (This repo was authored without a Windows/MT5
   toolchain, so compile locally before first use — see docs/TEST_PLAN.md §0.)
4. Compile and run each script in `Scripts/AlchemistTests` on a demo terminal.

## First run — in this order

1. Attach with `presets/Alchemist_Dry_Run.set` (full logic, sizing and broker
   validation; **no orders sent**). Watch the panel + journal for a few days /
   a tester run.
2. Move to `Alchemist_Signal_Only.set` if you want alerts without execution.
3. Only then `Alchemist_Conservative_Forex.set` (autotrade) on a **demo**.
4. Strategy Tester: "Every tick based on real ticks", real commission,
   `SessionClockMode=SERVER_TIME`. Full matrix in docs/TEST_PLAN.md.

## Small accounts (~$10)

Sizing is computed from the actual entry→stop monetary loss
(`OrderCalcProfit`), rounded **down** to the broker volume step. If even the
minimum lot risks more than your configured percentage, the EA **skips the
trade** and logs `MINIMUM_LOT_EXCEEDS_RISK` — it will never force 0.01 lots to
"just get in". Cent accounts work naturally (account-currency maths).

## Honest limitations (v1)

- "TS" from the PDF's final setups is undefined there → placeholder only.
- Fibo Circle / Fibo Storyline: analysis concepts only, excluded from entries.
- QML / Classic A/V are covered by the sweep+CHOCH sequence, not separate modules.
- QT/SMT/Asia/Trendline are optional filters, **off by default** (PDF ambiguity
  documented in docs/AMBIGUITIES_AND_DECISIONS.md).
- Compilation not run in this Linux repo — compile before use.
