# AlchemistEA — Input Reference

Grouped exactly as in the EA. Types: E=enum, B=bool, I=int, D=double, S=string.

## GENERAL
| Input | Type | Default | Meaning |
|---|---|---|---|
| OperatingMode | E | `MODE_DRY_RUN` | AUTOTRADE / SIGNAL_ONLY / DRY_RUN / VISUAL_ANALYSIS. Ships as DRY_RUN on purpose — flip to AUTOTRADE deliberately. |
| MagicNumber | I | 26071901 | EA identity; only positions/orders with this magic are ever touched |
| LogLevel | E | LOG_INFO | ERROR..TRACE |
| WriteCSVLog / WriteStateTransitionLog / WriteRejectedSetupLog | B | true | structured logs |
| MaximumLogFileSize | I | 5 MB | CSV rotation threshold |

## TIMEFRAMES
| BiasTimeframe | E | H1 | HTF bias structure |
| POITimeframe | E | H1 | POI construction TF |
| ConfirmationTimeframe | E | M15 | liquidity swing pool |
| EntryTimeframe | E | M5 | must be M1/M3/M5 and enabled via AllowM*Entry |
| AllowM1Entry / AllowM3Entry / AllowM5Entry | B | false/true/true | guard rails |

## HIGHER-TIMEFRAME BIAS
| AllowCounterTrendTrading | B | false | permit TRANSITIONAL-bias setups |

## SWINGS
| SwingLeftBars / SwingRightBars | I | 3 / 3 | pivot confirmation wings |
| MinimumSwingDistancePoints / MinimumSwingDistanceATR | D | 0 / 0.5 | external-swing filter |
| SwingLookbackBars | I | 500 | warmup scan |

## MARKET STRUCTURE
| StructureBreakMode | E | CLOSE_ONLY | wick-only never breaks structure |
| StructureBreakBufferPoints / ATR | D | 0 / 0.05 | break buffer |
| RequireDisplacementForBOS | B | true | displacement candle required |
| MinimumDisplacementBodyATR | D | 0.5 | body threshold |

## POI
| POIMode | E | LAST_OPPOSING_CANDLE | + ENGULFING_OB / OCL / RBS_SBR / MANUAL |
| POIZoneMode | E | BODY_ONLY | zone construction (spec §5) |
| POICustomZonePercent | D | 50 | for CUSTOM_PERCENTAGE |
| POIMaxAgeBars | I | 72 | H1-bar expiry (0=off) |
| POIMaxMitigations | I | 2 | touches before stale |
| RequireFreshPOI | B | true | reject over-mitigated POI |
| InvalidatePOIOnCloseThrough | B | true | distal close kills POI |
| POIInvalidationBuffer | D | 20 pts | beyond distal edge |
| OCLBandPoints | D | 30 | OCL half-width |

## LIQUIDITY
| LiquidityUseSwings / EqualLevels / DailyLevels / WeeklyLevels | B | true/true/true/false | source toggles |
| LiquiditySweepMinimumPoints / ATR | D | 5 / 0 | minimum breach |
| LiquiditySweepMaximumDistanceFromPOI | D | 500 pts | 0 = unlimited |
| SweepReclaimRequired / SweepReclaimBars | B/I | true / 3 | reclaim close requirement |
| EqualLevelTolerancePoints | D | 20 | EQL clustering |
| LiquidityLookbackBars | I | 300 | scan depth |

## IDM
| UseIDMConfirmation | B | true | require inducement cleared |
| IDMMinimum/MaximumPullbackBars | I | 1 / 50 | pullback span bounds |
| IDMBreakMode | E | WICK | how IDM clears |
| IDMBufferPoints | D | 0 | clearing buffer |

## ENTRY ZONES
| EntryZoneMode | E | BEST_CONFLUENCE | EOB→OCL→RBS/SBR priority |
| UseOCL / UseRBS / UseSBR / UseEngulfingOrderBlock | B | true | candidate toggles |
| EngulfingMode | E | BODY | engulfment definition |
| MinimumEngulfingBodyRatio | D | 1.0 | shift/opposing body ratio |
| BreakRetestTolerancePoints | D | 20 | RBS/SBR band |
| MaximumRetestBars / EntryZoneExpiryBars | I | 30 / 30 | zone lifetime |

## ENTRY
| EntryMethod | E | MARKET_AFTER_CONFIRMATION | + 4 limit placements |
| EntryZonePercentage | D | 50 | custom limit depth |
| PendingOrderExpiryBars | I | 24 | entry-TF bars |
| CancelPendingOnPOIInvalidation | B | true | |
| MaximumEntryDistancePoints | D | 300 | price-ran-away guard (0=off) |
| POIActiveTimeoutBars | I | 48 | bars allowed after touch |
| SetupExpiryBars | I | 36 | bars from sweep to entry |
| CooldownBars | I | 6 | after completion/invalidation |

## STOP LOSS
| StopLossMode | E | MAX_OF_PROTECTIVE_LEVELS | widest of sweep/zone/POI |
| StopBufferPoints / StopBufferATR | D | 10 / 0.1 | beyond the level |
| SLATRMultiplier | D | 1.5 | SL_ATR mode distance |
| MinimumStopATR / MaximumStopATR | D | 0.3 / 5.0 | acceptance bounds |
| RejectIfStopTooNarrow / TooWide | B | true | |

## TAKE PROFIT
| TakeProfitMode | E | FIXED_RR | + liquidity-target modes |
| TargetRiskReward | D | 2.0 | conservative default (NOT the PDF's 35RR examples) |
| MinimumAcceptedRR | D | 1.5 | reject below |
| PartialTakeProfitEnabled / RR / Percent | B/D/D | false / 1.0 / 50 | volume-validated partials |

## RISK
| RiskMode | E | PERCENT_EQUITY | |
| RiskPercent | D | **0.50** | per-trade risk |
| FixedRiskMoney / FixedLot | D | 1.0 / 0.01 | for the respective modes |
| MaximumAllowedRiskPercent | D | 1.0 | absolute ceiling (also guards FIXED_LOT) |
| EstimatedCommissionPerLotRoundTurn | D | 0 | included in expected loss |
| MaximumRiskOvershootPercent | D | 5 | rounding tolerance |
| SkipIfMinimumLotExceedsRisk | B | **true** | the $10-account guarantee |

## BROKER EXECUTION
| MaximumSpreadPoints | D | 0 (off) | fixed cap |
| MaximumSpreadAsFractionOfStop | D | 0.25 | relative cap (recommended) |
| MaximumSlippagePoints | I | 20 | deviation |
| MinimumFreeMarginAfterTradePercent | D | 50 | of equity |
| MaximumMarginUsagePercent | D | 50 | of equity |
| RejectOnMarginCalculationFailure | B | true | |
| MaxOrderRetries / OrderRetryDelayMs | I | 3 / 500 | transient errors only |

## POSITIONS
| AllowMultiplePositions | B | false | one EA position per symbol |
| MaximumPositionsPerSymbol / Overall | I | 1 / 1 | |
| BlockWhenManualPositionExists | B | true | never co-trade a symbol with manual positions |

## TRADE MANAGEMENT
| UseBreakEven / BreakEvenTriggerRR / BreakEvenLockRR | B/D/D | true / 1.0 / 0.1 | |
| TrailingMode | E | NONE | ATR / STRUCTURE optional |
| TrailingStartRR / TrailingATRMultiplier | D | 1.5 / 2.0 | |
| TrailOnlyAfterClosedBar | B | true | |
| MaximumTradeDurationBars | I | 0 (off) | entry-TF bars |
| CloseAtSessionEnd | B | false | |
| CloseOnOppositeStructureShift | B | true | |

## ACCOUNT PROTECTION
| MaximumTradesPerDay / PerSession | I | 2 / 1 | |
| MaximumConsecutiveLosses | I | 3 | |
| CooldownBarsAfterLoss / CooldownMinutesAfterLoss | I | 0 / 30 | |
| DailyLossLimitPercent / Money | D | 2.0 / 0 | |
| WeeklyLossLimitPercent | D | 4.0 | |
| MaximumEquityDrawdownPercent | D | 10 | from equity peak |
| MaximumOpenRiskPercent | D | 1.0 | sum of open entry→SL risk |
| StopAfterDailyProfitPercent | D | 0 (off) | |
| CloseEAPositionsAtEquityStop / DisableNewTradesAtEquityStop | B | false / true | |

## SESSIONS / TIME
| SessionClockMode | E | SERVER_TIME | SERVER / UTC / CUSTOM_OFFSET / NEW_YORK |
| CustomUTCOffsetHours | I | 0 | |
| UseUSDSTAdjustment | B | true | NY clock DST |
| BrokerTimeOffsetOverride | I | 0 (auto) | server-vs-UTC hours |
| UseTradingWindow + start/end h/m | B | false | entry-hours restriction |

## ASIA RANGE (optional, default off)
UseAsiaRange=false; AsiaStart 00:00, AsiaEnd 06:00 (strategy clock).

## QUARTERLY THEORY (optional, default off)
UseQuarterlyTheory=false; QTMode=SESSION; anchor 00:00; AllowedEntryQuarters="3";
RequireManipulationBeforeDistribution=true; QTCycleDurationMinutes=360 (CUSTOM).

## SMT (optional, default off)
UseSMT=false; RequireSMTConfirmation=false; SMTCompanionSymbol="";
CompanionSymbolSuffix=""; SMTRelationship=POSITIVE; SMTTimeframe=M15;
SMTLookbackBars=120; SMTMaximumTimeDifferenceBars=3; SMTSwingTolerancePoints=0.

## TRENDLINE KEY (optional, default off)
UseTrendlineKey=false; tolerance 30 pts / 0.2 ATR; bars-between 5..200;
RequireRejectionAtThirdTouch=true; AllowBrokenTrendline=false.

## EXPERIMENTAL
| UseTSFilter | B | false | **"TS" is undefined in the PDF — OnInit refuses `true`** |
| UseFiboCircle / UseFiboStoryline | B | false | inert placeholders in v1 |

## VISUALS / ALERTS / TESTING
DrawPOI/Structure/Liquidity/EntrySLTP=true; ShowPanel=true;
KeepHistoricalObjects=false; MaximumHistoricalObjects=200.
AlertsTerminal=true; AlertsPush/Email=false.
ATRPeriod=14; StatePersistSeconds=30.


## V2 INTRADAY ENGINE
| Input | Type | Default | Meaning |
|---|---|---|---|
| EnableIntradayEngine | B | false | master switch; false = legacy v1 Sniper-only behaviour |
| EnableRBSSetup / EnableSBRSetup / EnableOCLSetup / EnableEOBSetup / EnableSweepReversalSetup / EnableSupportResistanceSetup | B | true | per-family switches |
| EnableQMSetup | B | false | Quasimodo family ([SUPPLEMENTARY V2 RULE]); enable after tester validation |
| AllowIntradayCounterTrend | B | true | countertrend intraday setups allowed (context, not kill switch) |
| AllowIntradayWhenHTFNeutral | B | true | neutral-HTF intraday setups allowed |
| MaximumArmedIntradaySetups | I | 3 | concurrent armed/pending cap (position limits still apply) |

## V2 INTRADAY TIMEFRAMES
| IntradayContextTimeframe1 | E | M15 | context TF 1 (must be > EntryTimeframe) |
| IntradayContextTimeframe2 | E | M30 | context TF 2 (must be > TF1). Intraday entry TF = EntryTimeframe |

## V2 TOUCH ENTRY
| IntradayTouchMode | E | TOUCH_PENDING_LIMIT | or TOUCH_MARKET_ON_TICK |
| IntradayEntryPlacement | E | MIDPOINT | proximal / midpoint / distal / custom % |
| IntradayCustomZonePercent | D | 50 | for custom placement |
| RequireFreshTouchAfterArming | B | true | consumed entries rejected, never chased |
| TouchTolerancePoints | D | 0 | market-on-tick trigger tolerance |
| IntradayMinimumMoveAwayATR | D | 0.25 | min distance from entry at candidate creation |

## V2 SETUP LIFETIME
| IntradayMaxAgeBarsM5 / M15 / M30 | I | 36 / 24 / 16 | per-source-TF age limits |
| CancelOnOppositeStructure | B | true | opposite same-TF CHOCH/BOS cancels |
| CancelOnNewerStructure | B | true | newer same-TF break supersedes RBS/SBR/OCL/EOB |
| CancelIfTargetReachedBeforeEntry | B | true | move happened without us: cancel |
| CancelIfInvalidationBreachedBeforeEntry | B | true | SL level hit pre-entry: cancel |

## V2 ZONES / S-R / QM
| IntradayBreakRetestTolerancePoints | D | 20 | RBS/SBR zone half-width |
| IntradayOCLBandPoints | D | 30 | intraday OCL half-width |
| SweepReversalMaxBars | I | 20 | swept-swing -> reversal-shift window |
| SRMinimumTouches | I | 2 | pivots per S/R cluster |
| SRZoneTolerancePoints / SRZoneToleranceATR | D | 50 / 0.3 | cluster tolerance |
| SRMaximumAgeBars | I | 200 | newest cluster pivot age limit |
| SRInvalidateOnCloseThrough / SRInvalidationBufferPoints | B/D | true / 10 | close-through kill |
| QMZoneTolerancePoints / QMZoneToleranceATR | D | 30 / 0.2 | shoulder-return zone |
| QMMaximumAgeBars / QMBreakBufferPoints | I/D | 120 / 0 | shoulder age / neckline buffer |

## V2 QUALITY / TARGETS / STOPS / RISK / VISUALS
| UseQualityScoring | B | true | compute normalized score (disabled modules = N/A) |
| UseQualityGate | B | false | OFF for the data-collection phase |
| MinimumQualityPercent | D | 60 | gate threshold when enabled |
| IntradayTakeProfitMode | E | HYBRID | FIXED_RR / NEAREST_STRUCTURE / NEAREST_LIQUIDITY / FIXED_POINTS / HYBRID |
| IntradayTargetRR / IntradayMinimumRR | D | 1.5 / 1.0 | target and floor RR |
| IntradayFixedTargetPoints | D | 300 | SYMBOL_POINT-based fixed target |
| IntradayStopBufferPoints / IntradayStopBufferATR | D | 10 / 0.1 | SL buffer beyond zone/extreme |
| SniperRiskMultiplier | D | 1.0 | transparent family scale; ceiling still MaximumAllowedRiskPercent |
| AlignedIntradayRiskMultiplier / CounterTrendRiskMultiplier / NeutralContextRiskMultiplier | D | 1.0 / 0.5 / 0.75 | context risk policy (static, never adaptive) |
| DrawIntradayZones / KeepHistoricalIntradayObjects | B | true / false | armed-zone drawing / keep dead zones |
