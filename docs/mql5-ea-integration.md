# Quantum Sage MT5 EA integration

## What is included

`mql5/QuantumSageEA.mq5` is an MT5 Expert Advisor that evaluates three distinct signal sources:

- **ML Core** calls an external inference service. The application does not host or train this model.
- **Royal Structure** looks for a close beyond a recent swing and a retest of the last opposing candle's range.
- **Kyenkyenhene Hybrid** looks for a sweep and reclaim of a recent swing, a later close through the opposite swing, an FVG, and a retest of that gap.

The structure interpretations are explicit, configurable approximations of the strategy names, not claims that they reproduce a proprietary model or guarantee profitability. Validate them in the Strategy Tester and on a demo account for each symbol and timeframe.

## Safe setup

1. Compile the EA in MetaEditor and attach it to the intended symbol/timeframe chart.
2. Leave `InpEnableLiveTrading=false` until every dependency and control has been tested. This is the default.
3. Configure the external inference service and, if enabled, the application URL and API key.
4. In MT5, allowlist the exact HTTPS hostnames used by `InpModelEndpoint` and `InpAppBaseUrl` under **Tools → Options → Expert Advisors → Allow WebRequest for listed URL**. WebRequest is synchronous and unavailable in the Strategy Tester.
5. Test first with the Strategy Tester using representative broker data, then on a demo account. Confirm symbol aliases, contract/profit calculations, volume step/minimum, stops level, spreads, fills, and account mode.
6. Do not put credentials in the source file or share them in logs. Use terminal inputs securely and restrict the API key to the required application account.

Live trading requires `InpEnableLiveTrading=true`. This does not enable `/api/execute-order`: the EA submits orders directly through MT5's `CTrade`. The app endpoint `/api/place-order` only returns a sizing proposal; it is not an execution authorization. If `InpRequireAppSizingProposal=true` and the app cannot return a valid proposal, the EA rejects the entry. Set it false only if independently accepting local sizing.

## External ML contract

`InpModelEndpoint` receives a JSON POST with model ID, symbol, timeframe, a unique request ID, the latest closed-bar timestamp, and closed-bar features:

```json
{
  "requestId": "EURUSD-H1-1795176000",
  "modelId": "quantumsage-model",
  "symbol": "EURUSD",
  "timeframe": "H1",
  "signalTime": "2026-11-20T12:00:00Z",
  "features": {
    "close": 1.08,
    "rsi14": 51.2,
    "atr14Pips": 12.4,
    "tickVolume": 1234,
    "bars": [
      {"time":"2026-11-20T11:00:00Z","open":1.079,"high":1.081,"low":1.078,"close":1.08,"volume":1234}
    ]
  }
}
```

The service must echo the exact `requestId` and `signalTime` and return `signal` (`Buy`, `Sell`, or `Hold`), `confidence` (0-100), `modelId`, `modelVersion`, and `trainingDataThrough` (an ISO-8601 timestamp). The EA rejects a response that does not match the requested closed bar/model or whose signal timestamp is older than `InpMaxModelSignalAgeSeconds`. The timestamp identifies the bar close (the opening time of the next bar), not the HTTP request time. The EA does not silently substitute an EMA strategy when inference fails. It blocks the ML signal, while the separately enabled technical strategies may still produce signals. When multiple strategies signal in the same direction, their confidence is averaged; conflicting directions cancel the combined entry.

The expected feature fields and sampling must match the model's training contract. The example is illustrative: the EA does not normalize or engineer model-specific inputs. A model endpoint must authenticate requests independently if required; `InpModelApiKey` is sent as an `x-api-key` header. Repeated inference or journal failures open a cooldown circuit; this disables ML signals during cooldown, not the independently enabled technical strategies.

## Application endpoints

- `POST /api/place-order`: sends broker-derived equity, entry, stop distance and a broker-calculated effective pip value to obtain `baseLots`. The EA requests `applyVolatilityAdjustment=false` because the stop and size are already based on broker prices; it does not use a fixed ATR placeholder. The response is advisory, uses caller-supplied values, and is independently constrained by local risk checks. The API's volatility adjustment remains enabled by default for other callers.
- `POST /api/ml-signals`: when journaling is enabled, stores the external model prediction for evaluation. It requires the app's `SERVER_SIDE_API_KEY` and configured `TRADING_ACCOUNT_ID`. The app does not infer a signal.

Configure `InpAppBaseUrl` without a trailing slash and `InpAppApiKey` with the server-side API key. The server must have a matching `SERVER_SIDE_API_KEY` (at least 32 characters) and `TRADING_ACCOUNT_ID`. The EA posts an authenticated MT5 heartbeat every `InpStatusHeartbeatSeconds`; the dashboard reports connected only while a true heartbeat is received within 90 seconds. The status endpoint exposes only a connected boolean. Configure `InpApiSymbol` only when the app's symbol identifier differs from the broker symbol. Monthly timeframe `MN1` is supported by the journal.

The dashboard's start/stop controls remain unconnected. The MT5 status indicator reflects the authenticated EA heartbeat and terminal login state; it does not report account balance, positions, or authorize trading. This integration is outbound from the EA to the model/app; it does not create an HTTP server inside MT5.

## Risk and account behavior

The EA sizes from equity and `OrderCalcProfit` at the proposed entry/stop, rounds volume down to the broker step, applies an additional cost buffer, and checks aggregate stop risk, drawdown, consecutive-loss, daily-trade, spread, and open-position limits before entry. The app proposal can only reduce or propose the base size; local limits remain authoritative. Aggregate stop risk and the open-position cap include positions on other symbols using the same account and magic number. Daily/weekly equity drawdown limits are account-wide; daily trade and consecutive-loss limits count this EA's magic number. This limits gross stop risk but does not estimate correlation between symbols.

Initial stops are ATR-based. The first broker take-profit is set from confidence tiers; breakeven is managed locally. Partial exits and pyramiding are enabled only on hedging accounts. On netting accounts, the EA leaves the broker take-profit active and disables those features. Account-level daily/weekly baselines and per-position management markers use MT5 terminal global variables.

News filtering uses the MT5 economic calendar and configured currencies. For non-FX symbols, specify `InpNewsCurrency1` and `InpNewsCurrency2` explicitly. Depending on the broker, calendar data may be unavailable; `InpBlockIfCalendarUnavailable` defaults to blocking entries in that case. News and volume filters block new trades but do not prevent signal journaling. An entry attempt is made at most once per bar, even if the broker rejects it, to avoid repeated submissions on every tick.

## Validation plan

Use the MT5 Strategy Tester or an independent research harness to run these as separate experiments, not just as one combined backtest:

1. Enable only ML Core, then only Royal Structure, then only Hybrid. Include realistic variable spreads, commission, swaps, and slippage.
2. Tune thresholds on an in-sample period, freeze the inputs, and evaluate on an untouched out-of-sample period. Follow with rolling walk-forward windows and multiple market regimes/symbols.
3. Compare each strategy and the consensus mode using net expectancy per trade, profit factor, maximum drawdown, average win/loss, trade count, and longest losing streak. Reject settings whose apparent edge disappears after costs or out of sample.
4. Repeat the test with breakeven, partial exits, and pyramiding individually enabled/disabled. Do not select settings solely because they increase win rate or trade count.
5. Strategy Tester cannot make `WebRequest` calls. Validate ML separately with recorded, strictly time-ordered predictions or a test inference adapter; never treat failed external calls as a successful ML backtest. The proposal API is likewise unavailable there. For a local-sizing tester run, set `InpRequireAppSizingProposal=false` and leave `InpEnableLiveTrading=false` unless running the tester's simulated order execution.
6. After compilation and tester review, perform demo forward testing and verify order retcodes, stop placement, cost assumptions, and risk limits. Keep live trading disabled until these steps are satisfactory.

## Verification limits

The EA source must be compiled and tested with the target MetaTrader 5 terminal/MetaEditor and broker. A successful TypeScript test run does not validate EA compilation, broker behavior, strategy quality, or profitability. Keep live trading disabled until those checks pass.
