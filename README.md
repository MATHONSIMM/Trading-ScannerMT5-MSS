# Trading Scanner MT5 – Mphikeleli Super Scanner (MSS)

MetaTrader 5 scanner bots built from the TradingView **Super IndiBot EMA Trend System**:

- **Signal:** EMA 11 crosses EMA 34 on a closed candle.
- **Stop loss:** 2 × ATR(14). TP1–TP4 are at 1R to 4R. The bots take profit at 1.5R.
- **On the chart:** each bot scans a list of symbols and shows a board (entry, SL, TP1–4, overlap), draws the levels on the chart, sends phone alerts, and can trade automatically.
- **Demo only by default.**

This repo holds every bot version that ran on the Exness and XM demo accounts from October to November 2026.

## Versions

| Folder | File | Bot name | Tag / magic | Broker / TF | What it is |
|---|---|---|---|---|---|
| `experts/v2.20` | `MphikeleliSuperScanner.mq5` | MPHIKELELI SUPER SCANNER | MSS / 20261006 | Exness M15 | No trend filter. Fixed $20 risk, 1.5R target |
| `experts/v2.20` | `MphikeleliH4Trend.mq5` | MPHIKELELI H4 TREND | MSH4 / 20261008 | Exness M15 | Same as MSS, plus the 4-hour trend filter |
| `experts/v2.21-xm` | `MphikeleliXMFocus.mq5` | MPHIKELELI XM FOCUS | XMF / 20261111 | XM M15 | Shortlisted assets only (XM names), no filter |
| `experts/v2.21-xm` | `MphikeleliXMFocusH4.mq5` | MPHIKELELI XM FOCUS H4 | XMFH4 / 20261112 | XM M15 | Shortlisted assets, 4-hour filter |
| `experts/v2.30` | `MphikeleliH4Trend.mq5` | MPHIKELELI H4 TREND | MSH4 / 20261008 | Exness M15 | MSH4 with risk protection (see below) |
| `experts/v2.30` | `MphikeleliMSSHold.mq5` | MPHIKELELI MSS HOLD | MSSH / 20261009 | Exness M15 | No filter, never closed by the next signal (holds to stop or target), plus the v2.30 risk protection |
| `scripts` | `MphikeleliBacktestReport.mq5` (v2.01) | – | – | any | Backtest script: every broker symbol, 1/1.5/2/3/4R, filter off and on, older vs newer data, CSV per broker and timeframe |

Other files:

- `tradingview/super_indibot_ema_trend_system.pine`: the original TradingView indicator.
- `tradingview/mphikeleli_trade_replay.pine`: the TradingView replay. It keeps every past trade on the chart and adds a results table.
- `dashboard/backtest-explorer.html`: loads the backtest CSVs and compares assets across brokers and timeframes.
- `data/symbol_map.csv`: every Exness and XM symbol with a shared asset key (for example XM "AdvMicroDev" = Exness "AMDm").

### v2.30 risk protection

Every rule below is a setting and can be switched off. The times use the computer's clock (SA time).

| Rule | Default | What it does |
|---|---|---|
| Risk per trade | 1.5% of balance | Replaces the fixed $20 |
| No weekend trading | On | No new trades from Friday 22:00 until Monday |
| Trading hours | 06:00–24:00 (MSH4 only) | No new trades between 00:00 and 06:00 |
| Daily loss brake | 3R | No new trades for the rest of the day after losing 3R |
| Open-risk cap | 4R | Limits the total risk open at once |
| Account stop | 25% below peak | Pauses the bot and sends an alert. To resume, set "Reset the account stop" to true |
| Symbol list | Losers removed | MSH4: no ETHBTC, DXY, US30 or NZDUSD. MSS Hold also drops BTCUSD, AUDUSD and USOIL |

These rules only block **new** trades. Trades already open still close at their stop or target.

## Demo results (Exness, 2–30 Nov 2026, M15)

| Engine | Trades | Net | Avg R |
|---|---|---|---|
| MSH4 v2.20 (4h filter) | 228 | +$260 | +0.06R |
| MSS v2.20 (no filter) | 420 | +$77 | +0.01R |

What the trades showed:

- **4-hour filter:** it is the main edge. MSS trades that went against the 4-hour trend lost money (262 trades, −$95).
- **MSS early closes:** 111 trades were closed early by the next opposite signal, for −$953 in total.
- **MSH4 by time of day:** trades opened between 00:00 and 06:00 SA time lost −0.33R per trade. Trades opened between 12:00 and 24:00 made +0.18R per trade.
- **Assets that lost repeatedly:** ETHBTC, DXY and US30.
- **Weekends:** weekend trades lost.
- **XM 15-minute:** the XM Focus bots lost. XM's spreads are too wide for this strategy on M15, which matches the XM M15 backtest.

## Install (MT5)

1. In MetaEditor, create an Expert Advisor with the same name as the file, paste the code in, and press **F7** (it should report 0 errors).
2. Drag the bot onto any chart (one chart per bot) and turn on **Algo Trading**.
3. In the bot's settings, switch on **Place trades automatically** and check the risk settings. MT5 keeps your old settings when you update a file.
4. Check the **Experts** tab. Each bot prints its symbols and its protection settings.

Run the backtest script by dragging it onto a chart. It saves `MSB_<broker>_<TF>.csv` to `MQL5\Files`.

## Notes

- **The v2.20 MSH4 file was regenerated from the v2.20 MSS source.** It has the same code and the same settings that changed (filter on, name, tag, magic number, prefix).
- **Not in this repo:** earlier versions (v1.00–v2.10, with 15% risk) and the XM Portfolio 1–4 bots (H1). Their source files were not kept outside the trading PC.
