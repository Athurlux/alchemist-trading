# MQL5 → Pine Parity Matrix

`AlchemistIndicator.pine` v1.0.0 vs `trading/MQL5/`. Parity levels:
**FULL** (rule-identical on closed bars), **APPROX** (documented delta, see
`PARITY_AND_LIMITATIONS.md` reference), **N/A** (not portable, not faked).

| MQL5 Component | MQL5 Method/Rule | Pine Function/Section | Parity Level | Limitation/Notes |
|---|---|---|---|---|
| SwingDetector | `IsPivotHigh/IsPivotLow` (left ties allowed, right strict) | `SwingDet.update()` pivot test | FULL | Chronological-array translation of the series-index rules |
| SwingDetector | Right-bar confirmation delay + `confirm_time` | `Swing.confirmT` = confirming bar open time | FULL | Downstream logic only uses swings from `confirmT` onward |
| SwingDetector | External filter `max(pts×point, ATR×mult)` vs last opposite swing | `SwingDet.passesExternal()` | FULL | ATR warmup seed differs on earliest history (B8) |
| SwingDetector | `MarkSwept` / `MarkBroken` persistence | `markSwept()` / `markBroken()` | FULL | |
| SwingDetector | 400-swing bounded storage, 500-bar lookback | 400-element array cap, 600-bar feeds | APPROX | Warmup depth bounded by chart history (B9) |
| StructureEngine | Reference = most recent confirmed unbroken external swing | ref scan in `StructEng.update()` | FULL | |
| StructureEngine | `IsBullishBreak/IsBearishBreak` (close-only / wick-and-close, buffer) | inline break test | FULL | |
| StructureEngine | Displacement body ≥ `MinDispBodyATR × ATR(14)` | `dispFailBull/Bear` guard | FULL | Failed displacement ⇒ no event AND no sweep mark (mirrored) |
| StructureEngine | BOS vs CHOCH via bias machine + `m_transition_bullish` | `bias`/`transitionBullish` | FULL | |
| StructureEngine | Wick-only breach ⇒ swing swept, never a break | `else if not breakOk and wick...` | FULL | |
| StructureEngine | One event slot, `ConsumeEvent`, per-bar dedup | `ev.valid` + `consumeEvent()`, one update per closed bar | FULL | |
| StructureEngine | `confirm_time = SERIES_LASTBAR_DATE` (forming bar open) | `confirmT = closed bar time + tfSec` | FULL | Deliberately mirrors the code's asymmetry vs sweep times |
| IDMEngine | Minor 1/1 pivot on previous closed bar | `IDMEng.update()` step 2 | FULL | |
| IDMEngine | Clears checked before new pivots; wick/close mode ± buffer | `IDMEng.update()` step 1 | FULL | |
| IDMEngine | `ConfirmedFor(dir, since)` = formed AND cleared at/after sweep | `confirmedFor()` | FULL | |
| IDMEngine | `IDMMin/MaxPullbackBars` inputs | not exposed | APPROX | The EA code never applies them (B11 — spec/code conflict, code followed) |
| POIEngine | Last opposing candle before displacement of confirmed HTF event | `POIEng.createFromEvent()` | FULL | Same ≤30-bar walk-back, same fail-and-retry when no displacement bar exists yet |
| POIEngine | 5 zone modes (full/body/open-to-extreme/OCL band/custom %) | zone-mode switch | FULL | |
| POIEngine | Expiry / visit-counted mitigation / distal close-through ± buffer | `POIEng.maintain()` | FULL | Runs once per closed POI-TF bar, as in MQL5 |
| POIEngine | Creation gated on FSM ≤ WAITING_FOR_POI_TOUCH or COOLDOWN | orchestration block | FULL | |
| POIEngine | `POI_MANUAL_CHART_OBJECT` | — | N/A | No chart-object reading API in Pine |
| LiquidityEngine | Pool rebuild (SWING×20, EQL adjacent-pairs, PDH/PDL, PWH/PWL, Asia) | `LiqEng.rebuildLevels()` | FULL | PD/PW from confirmed `"D"`/`"W"` security requests |
| LiquidityEngine | Breach ≥ `max(pts×point, ATR×mult)`, POI-proximity bound | breach scan | FULL | Point = mintick (B6) |
| LiquidityEngine | Reclaim close within `SweepReclaimBars`, deeper-extreme tracking, same-bar reclaim | pending-sweep block | FULL | |
| LiquidityEngine | Swept persistence via `MarkSwept` on source swings | mirrored | FULL | |
| LiquidityEngine | `NearestTarget` (nearest un-swept opposing level) | `nearestTarget()` | FULL | |
| SessionEngine | `InWindow` ([start,end), midnight wrap, start==end ⇒ 24 h) | `f_inWindow()` | FULL | |
| SessionEngine | Strategy clocks (SERVER/UTC/UTC+n/NY-DST) | single IANA timezone input | APPROX | B4 — no broker-server clock on TradingView |
| SessionEngine | Asia range from M5 closed bars, once per strategy day | `AsiaRange.update()` on entry-TF bars | APPROX | B5 — identical for the default M5 entry TF |
| QuarterlyTheoryEngine | `QuarterOf` anchor/cycle arithmetic | `f_qtQuarterOf()` | FULL | Same integer maths on strategy-clock seconds |
| QuarterlyTheoryEngine | Q1 range + Q2 manipulation evidence, cycle reset | `QTEng.update()` | FULL | |
| QuarterlyTheoryEngine | `EntryAllowed` (allowed quarters CSV, manipulation gate), filter-only | `entryAllowed()` | FULL | Same "never creates a trade" role |
| SMTEngine | `FindPivots` wing-2 (strict newer / ties older), ≤4 pivots | `f_smtFindPivots()` | FULL | |
| SMTEngine | Time-based pivot matching ± N bars, positive/inverse relations | `f_smtMatch()` + comparisons | FULL | Companion tolerance uses the companion's own mintick |
| SMTEngine | Missing-companion degradation (`Pass`: fail-open optional / fail-closed required) | `SMTEng.pass()` + dashboard "NO DATA" | FULL | Never fabricates confirmation |
| TrendlineEngine | Anchors = two most recent confirmed pivots, immutable | `TLEng.tryBuild()` | FULL | Drawn line and signal projection are the same values |
| TrendlineEngine | Third touch (tolerance pts/ATR, optional rejection close), break-by-close | `TLEng.update()` | FULL | |
| TrendlineEngine | `Pass(dir, since-sweep)` gate | `TLEng.pass()` | FULL | |
| EntryZoneEngine | EOB (last opposing candle only; engulf or body-ratio) | `f_ezBuildFromShift()` EOB block | FULL | |
| EntryZoneEngine | OCL (first displacement candle open ± band) | OCL block | FULL | |
| EntryZoneEngine | RBS/SBR (broken level ± tolerance) | RBS/SBR block | FULL | |
| EntryZoneEngine | BEST_CONFLUENCE priority, `min(expiry, retest)` lifetime | selection + expiry | FULL | |
| SetupStateMachine | 16-state enum, exact names/order | `ST_*` constants + `fsm.step()` | FULL | Broker states (10–13) exist but are never entered |
| SetupStateMachine | Timestamp ordering (sweep ≥ touch, shift ≥ sweep, IDM clear ≥ sweep) | mirrored comparisons | FULL | Touch time = touch bar open + 1 s to preserve same-bar rejection (B1) |
| SetupStateMachine | POI-loss / sweep-extreme-violation / stage-expiry maintenance | maintenance block in `step()` | FULL | Same state ranges (2–8 / 5–9 / 5–9) |
| SetupStateMachine | POI touch via `OnTick` | closed-bar overlap | APPROX | B1 |
| SetupStateMachine | Retrace touch, max-entry-distance guard | mirrored; live price ≈ entry close | APPROX | B2/B3 |
| SetupStateMachine | Filters order: session → QT → SMT(required) → TL | `filtersPass()` | FULL | |
| SetupStateMachine | Cooldown, bias-flip reset, setup-ID format | mirrored | FULL | |
| SetupStateMachine | SIGNAL_ONLY consumption (signal → invalidate(NONE) → cooldown) | post-`emitSignal` invalidate | FULL | Indicator always behaves as SIGNAL_ONLY (B12) |
| SetupStateMachine | ORDER_SUBMITTED / POSITION_* / pending-cancel notifications | — | N/A | Broker-side only |
| RiskManager (price calcs) | `ComputeSLTP`: 6 SL modes, buffer, ATR min/max bounds, reject-vs-invalidate split, RR floor, liquidity-TP fallback | `computeSLTP()` (FSM section — the EA also hosts this in the FSM) | FULL | Entry reference is the entry-TF close, not ask/bid (B2) |
| RiskManager (sizing) | `OrderCalcProfit` sizing, min-lot skip, overshoot cap | optional hypothetical estimate only | N/A | Labelled "Educational estimate — not broker-validated position sizing" |
| BrokerValidator | Spread/stop-level/freeze/margin checks | — | N/A | |
| ExecutionEngine / PositionManager / AccountProtection | Orders, BE/trailing/partials, loss limits | — | N/A | |
| StateStore | Restart persistence + validation | Pine `var` state, deterministic rebuild from history | APPROX | Equivalent outcome, different mechanism |
| ChartRenderer | Prefixed, bounded chart objects | boxes/lines/labels + history arrays + `max_*_count` | APPROX | Same lifecycle intent; TradingView auto-prunes beyond declared caps |
| DashboardPanel | Panel rows (bias/POI/state/sweep/shift/IDM/zone/session/QT/SMT/protection) | `table.new` dashboard, last-bar updates | APPROX | Broker rows (balance/margin/spread/protection) replaced by indicator-relevant rows incl. repaint status |
| Logger / alerts | Terminal/push/email alerts, CSV decision log, `LogOnce` dedup | 9 `alertcondition()`s + JSON `alert()`, per-setup dedup; debug labels + Data-Window plots as the log surface | APPROX | JSON payload carries the full signal record for comparison with the EA CSV |
| NewBarTracker | Per-TF closed-bar detection, shared flags for equal TFs | `Feed.push()` dedup by bar open time | FULL | |
| MarketDataService | `CopyRates` + cached `iATR` | `Feed` arrays + incremental Wilder ATR | FULL | ATR seed window (B8) |
