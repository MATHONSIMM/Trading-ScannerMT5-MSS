//+------------------------------------------------------------------+
//|                                          MphikeleliMSSHold.mq5 |
//|   Multi-symbol EMA crossover scanner for MetaTrader 5            |
//|   Board + trade levels on the chart + alerts to your phone       |
//+------------------------------------------------------------------+
#property copyright   "Mphikeleli MSS Hold"
#property version     "2.30"
#property description "Scans many symbols for the EMA 11/34 crossover (closed candle only)."
#property description "Shows Entry, SL and TP1-TP4 on a board, draws the levels on the chart,"
#property description "and sends each new signal to your phone."
#property description "No trend filter. A trade is never closed by the next signal: it runs to its stop or target."
#property description "% risk sizing, no weekends, trading hours, daily loss brake, open-risk cap and account stop."

#include <Trade\Trade.mqh>

//--- side filter
enum ENUM_SIDE
  {
   SIDE_ALL  = 0,   // All
   SIDE_BUY  = 1,   // Buy only
   SIDE_SELL = 2    // Sell only
  };

//--- how the bot sizes a trade
enum ENUM_RISKMODE
  {
   RISK_PCT   = 0,  // % of balance
   RISK_FIXED = 1   // Fixed amount per trade
  };

//+------------------------------------------------------------------+
//| Inputs                                                           |
//+------------------------------------------------------------------+
input group "Strategy (same as the TradingView scanner)"
input int             InpFastEMA    = 11;     // Fast EMA
input int             InpSlowEMA    = 34;     // Slow EMA
input int             InpATRLen     = 14;     // ATR length
input double          InpATRMult    = 2.0;    // ATR multiplier for SL
input double          InpTPFactor   = 1.0;    // TP multiplier relative to SL

input group "Symbols"
input string          InpSymbols1   = "USDCAD,GBPUSD,ETHUSD,UKOIL,XNGUSD,USTEC,US500,JP225,DE30"; // Forex, crypto, energies, indices
input string          InpSymbols2   = "TSLA,AAPL,NVDA,SPCX,GOOGL,AMD,INTC,MSFT,AMZN,NFLX,BMY,META,BABA,NKE,ORCL,NIO"; // Stocks
input string          InpSuffix     = "";     // Broker suffix, e.g. m (empty = detect automatically)
input ENUM_TIMEFRAMES InpTF         = PERIOD_CURRENT; // Timeframe to scan (current = follow this chart)
input int             InpBars       = 600;    // Candles loaded per symbol

input group "Board"
input bool            InpAutoWindow = true;   // Auto time window by timeframe
input int             InpWinLow     = 120;    // Window for M5 - M30 charts (minutes)
input int             InpWinH1      = 240;    // Window for H1 charts (minutes)
input int             InpWinH4      = 1440;   // Window for H4 charts (minutes)
input int             InpWinManual  = 120;    // Manual window (minutes)
input ENUM_SIDE       InpSide       = SIDE_ALL;          // Show
input int             InpMaxRows    = 10;     // Top N rows (newest first)
input ENUM_BASE_CORNER InpCorner    = CORNER_LEFT_LOWER; // Board position
input int             InpFontSize   = 9;      // Text size (the board scales with it)
input int             InpMarginX    = 10;     // Distance from the side of the chart
input int             InpMarginY    = 30;     // Distance from the top / bottom of the chart

input group "Trend filter (higher timeframe direction)"
input bool            InpTrendFilter = false;          // Only take signals in the direction of the higher timeframe trend
input ENUM_TIMEFRAMES InpTrendTF    = PERIOD_H4;      // Trend timeframe (fast EMA above slow EMA = up)

input group "Correlation (overlap between signals)"
input bool            InpShowCorr   = true;   // Show OVERLAP column
input int             InpCorrLen    = 100;    // Candles used for correlation
input int             InpCorrMin    = 30;     // Minimum shared candles needed
input double          InpCorrThr    = 0.70;   // Flag overlap at or above
input bool            InpMarkDup    = true;   // Mark duplicates (dim the later signal)

input group "Chart drawing (the symbol on this chart)"
input bool            InpShowLevels = true;   // Show BUY/SELL, Entry, TP1-4, SL on the chart
input bool            InpShowBoxes  = true;   // Show profit / risk boxes
input int             InpExtendBars = 3;      // Extend the levels this many candles past the last one
input bool            InpChartShift = true;   // Leave space on the right of the chart for the price labels

input group "Auto trading (bot)"
input string          InpBotName    = "MPHIKELELI MSS HOLD"; // Name on the board and in alerts
input string          InpTag        = "MSSH";  // Short tag in order comments (keeps the two bots apart in reports)
input bool            InpAutoTrade  = false;  // Place trades automatically on new signals
input ENUM_RISKMODE   InpRiskMode   = RISK_PCT;   // How to size each trade
input double          InpRiskPct    = 1.5;    // Risk per trade (% of balance)
input double          InpRiskMoney  = 20.0;   // Risk per trade (fixed amount, account currency)
input double          InpMaxMarginPct = 50.0; // Skip if a trade needs more than this % of free margin
input double          InpTargetR    = 1.5;    // Take profit at (times the risk): 1.0 = TP1, 1.5 = halfway to TP2, 2.0 = TP2
input int             InpMaxOpen    = 5;      // Maximum bot trades open at once
input bool            InpTradeSkipCorr = true; // Skip a trade that overlaps one already open
input double          InpMaxMinLotRisk = 2.0; // Skip if the smallest lot would risk more than this %
input double          InpMaxSpreadR = 0.25;   // Skip if the spread is more than this part of the stop distance
input double          InpMaxChaseR  = 0.25;   // Skip if price already moved this far from entry (in R)
input int             InpDeviation  = 30;     // Allowed slippage (points)
input bool            InpCloseOnNewSignal = false; // Close the open trade when a new signal comes (false = hold to stop or target)
input long            InpMagic      = 20261009; // Bot ID (magic number)
input bool            InpAllowReal  = false;  // Allow trading on a REAL account

input group "Risk protection (new in v2.30). Times use this computer's clock (SA time)"
input bool            InpNoWeekend  = true;   // No new trades at the weekend
input int             InpFriStopHour = 22;    // Friday: no new trades from this hour
input bool            InpUseHours   = false;   // Only open new trades between the hours below
input int             InpStartHour  = 6;      // From this hour (0-23)
input int             InpEndHour    = 24;     // Until this hour (1-24, 24 = midnight)
input double          InpDailyLossR = 3.0;    // Stop new trades for the day after losing this many R today (0 = off)
input double          InpMaxOpenRiskR = 4.0;  // Most risk open at once, in R (0 = off)
input double          InpMaxDDPct   = 25.0;   // Account stop: pause the bot if equity falls this % below its peak (0 = off)
input bool            InpResetStop  = false;  // Reset the account stop (set true once to resume after a stop)

input group "Alerts"
input bool            InpPush       = true;   // Phone notification (MetaTrader 5 mobile app)
input bool            InpPopup      = true;   // Pop-up alert with sound on this computer
input ENUM_SIDE       InpAlertSide  = SIDE_ALL; // Alert on
input bool            InpAlertSkipDup = false; // Do not alert duplicates
input bool            InpTelegram   = false;  // Also send to Telegram
input string          InpTgToken    = "";     // Telegram bot token
input string          InpTgChatId   = "";     // Telegram chat id
input int             InpRefreshSec = 5;      // Refresh every (seconds)

//+------------------------------------------------------------------+
//| Constants                                                        |
//+------------------------------------------------------------------+
#define PFX    "MSSH_"
#define MAXCOLS 13

const color CLR_TITLE   = C'27,42,74';
const color CLR_HEAD    = C'45,45,45';
const color CLR_BG      = C'20,20,20';
const color CLR_BUY     = C'0,170,80';
const color CLR_SELL    = C'230,40,70';
const color CLR_BUYROW  = C'20,62,40';
const color CLR_SELLROW = C'74,26,34';
const color CLR_ENTRY   = C'235,222,40';
const color CLR_HIT     = C'30,200,100';
const color CLR_SLHIT   = C'240,60,80';
const color CLR_TPBOX   = C'16,70,60';
const color CLR_SLBOX   = C'90,30,38';
const color CLR_DUPROW  = C'40,40,40';
const color CLR_DUPTXT  = C'150,150,150';
const color CLR_DUPCELL = C'85,85,85';
const color CLR_FLAG    = C'255,179,0';

//+------------------------------------------------------------------+
//| State of one symbol                                              |
//+------------------------------------------------------------------+
struct SigState
  {
   string            sym;
   bool              ok;        // candles loaded and signal computed
   bool              synced;    // first pass done (what was already there is never alerted)
   int               dir;       // 1 buy, -1 sell, 0 none
   double            entry;
   double            sl;
   double            tp[4];
   double            risk;
   datetime          sigBarT;   // open time of the signal candle
   datetime          sigT;      // close time of the signal candle
   datetime          endBarT;   // open time of the candle where the trade ended (0 while running)
   double            sigHigh;
   double            sigLow;
   int               hits;      // highest TP reached (0-4)
   bool              slHit;
   bool              live;
   double            price;
   int               digits;
   datetime          alertedT;  // signal time already alerted
   datetime          rt[];      // open times of the closed candles that have a valid return
   double            rv[];      // log return of each of those candles
  };

SigState        g_sig[];
int             g_n = 0;
SigState        g_chart;          // the symbol on this chart (for the drawing)
ENUM_TIMEFRAMES g_tf = PERIOD_M15;
int             g_windowMin = 120;
int             g_prevRows = 0;
datetime        g_drawnSigT = 0;
bool            g_pushWarned = false;
bool            g_tgWarned = false;

//--- overlap between running signals (filled in BuildOverlap)
double          g_ov[];           // g_n x g_n: correlation x direction A x direction B (EMPTY_VALUE = not available)
double          g_cr[];           // g_n x g_n: raw correlation of returns
int             g_cn[];           // g_n x g_n: shared candles used
int             g_dupOf[];        // per symbol: index of the earlier signal it duplicates, or -1
int             g_act[];          // symbols whose signal is still running and inside the window
int             g_nAct = 0;
int             g_ncols = 12;

//--- bot
CTrade          g_trade;
bool            g_isTester = false;
bool            g_isVisual = false;
datetime        g_lastM1 = 0;
bool            g_botActive = false;   // true when THIS chart is the one allowed to trade
double          g_botToken = 0.0;      // identifies this chart's copy of the program
string          g_gateNote = "";       // why the bot is paused right now ("" = free to trade)
bool            g_stopAlerted = false;

//--- board layout (filled in DrawBoard)
bool            g_right = false;
bool            g_lower = true;
int             g_totalW = 0;
int             g_rowH = 20;
int             g_R = 3;

//+------------------------------------------------------------------+
//| Small helpers                                                    |
//+------------------------------------------------------------------+
void ResetState(SigState &st, const string sym)
  {
   st.sym      = sym;
   st.ok       = false;
   st.synced   = false;
   st.dir      = 0;
   st.entry    = 0.0;
   st.sl       = 0.0;
   for(int k = 0; k < 4; k++)
      st.tp[k] = 0.0;
   st.risk     = 0.0;
   st.sigBarT  = 0;
   st.sigT     = 0;
   st.endBarT  = 0;
   st.sigHigh  = 0.0;
   st.sigLow   = 0.0;
   st.hits     = 0;
   st.slHit    = false;
   st.live     = false;
   st.price    = 0.0;
   st.digits   = 2;
   st.alertedT = 0;
   ArrayResize(st.rt, 0);
   ArrayResize(st.rv, 0);
  }

string TfText()
  {
   string s = EnumToString(g_tf);        // PERIOD_M15
   return StringSubstr(s, 7);            // M15
  }

string WinText()
  {
   if(g_windowMin % 1440 == 0)
      return IntegerToString(g_windowMin / 1440) + (g_windowMin == 1440 ? " day" : " days");
   if(g_windowMin % 60 == 0)
      return IntegerToString(g_windowMin / 60) + (g_windowMin == 60 ? " hour" : " hours");
   return IntegerToString(g_windowMin) + " min";
  }

string SideText(const ENUM_SIDE side)
  {
   if(side == SIDE_BUY)
      return "Buy only";
   if(side == SIDE_SELL)
      return "Sell only";
   return "All";
  }

bool SideOk(const ENUM_SIDE side, const int dir)
  {
   if(side == SIDE_BUY)
      return (dir == 1);
   if(side == SIDE_SELL)
      return (dir == -1);
   return true;
  }

string AgeText(const double minutes)
  {
   int m = (int)MathFloor(minutes);
   if(m < 0)
      m = 0;
   if(m < 60)
      return IntegerToString(m) + "m";
   return IntegerToString(m / 60) + "h " + IntegerToString(m % 60) + "m";
  }

//+------------------------------------------------------------------+
//| Symbols: find the broker's exact name (with suffix if any)       |
//+------------------------------------------------------------------+
string ResolveSymbol(const string baseName)
  {
   string cands[7];
   int    nc = 0;

   if(InpSuffix != "")
      cands[nc++] = baseName + InpSuffix;

   // suffix used by the symbol on this chart, e.g. BTCUSDm -> m
   string chartSym = _Symbol;
   int    len = StringLen(chartSym);
   if(len > 1)
     {
      ushort last = StringGetCharacter(chartSym, len - 1);
      if(last >= 'a' && last <= 'z')
         cands[nc++] = baseName + ShortToString(last);
     }

   cands[nc++] = baseName;
   cands[nc++] = baseName + "m";
   cands[nc++] = baseName + "c";
   cands[nc++] = baseName + "z";
   cands[nc++] = baseName + "r";

   for(int i = 0; i < nc; i++)
     {
      bool custom = false;
      if(SymbolExist(cands[i], custom))
        {
         SymbolSelect(cands[i], true);     // add to Market Watch so prices keep updating
         return cands[i];
        }
     }
   return "";
  }

void BuildSymbolList()
  {
   ArrayResize(g_sig, 0);
   g_n = 0;

   string all = InpSymbols1 + "," + InpSymbols2;
   string parts[];
   int    cnt = StringSplit(all, ',', parts);
   string missing = "";

   for(int i = 0; i < cnt; i++)
     {
      string baseName = parts[i];
      StringTrimLeft(baseName);
      StringTrimRight(baseName);
      if(baseName == "")
         continue;

      string sym = ResolveSymbol(baseName);
      if(sym == "")
        {
         missing += (missing == "" ? "" : ", ") + baseName;
         continue;
        }

      bool dup = false;
      for(int k = 0; k < g_n; k++)
         if(g_sig[k].sym == sym)
           {
            dup = true;
            break;
           }
      if(dup)
         continue;

      ArrayResize(g_sig, g_n + 1);
      ResetState(g_sig[g_n], sym);
      g_n++;
     }

   Print("Mphikeleli MSS Hold: scanning ", g_n, " symbols on ", TfText());
   if(missing != "")
      Print("Mphikeleli MSS Hold: not found at this broker and skipped: ", missing);
  }

//+------------------------------------------------------------------+
//| Higher timeframe trend at the moment a signal fired              |
//|  +1 = fast EMA above slow EMA, -1 = below, 0 = unknown           |
//|  Uses only higher timeframe candles that had CLOSED by then.     |
//+------------------------------------------------------------------+
int TrendBias(const string sym, const datetime atTime)
  {
   MqlRates h[];
   int warm = InpSlowEMA * 4;
   if(warm < 150)
      warm = 150;
   int n = CopyRates(sym, InpTrendTF, 0, warm + 60, h);
   if(n < warm + 2)
      return 0;
   double a2 = 2.0 / (InpFastEMA + 1.0);
   double a8 = 2.0 / (InpSlowEMA + 1.0);
   double e2 = h[0].close;
   double e8 = h[0].close;
   int    ps = PeriodSeconds(InpTrendTF);
   int    bias = 0;
   for(int i = 1; i < n; i++)
     {
      e2 = a2 * h[i].close + (1.0 - a2) * e2;
      e8 = a8 * h[i].close + (1.0 - a8) * e8;
      if(i >= warm && (long)h[i].time + ps <= (long)atTime)
         bias = (e2 > e8) ? 1 : ((e2 < e8) ? -1 : 0);
     }
   return bias;
  }

string TrendTfText()
  {
   return StringSubstr(EnumToString(InpTrendTF), 7);
  }

//+------------------------------------------------------------------+
//| Signal engine - same rules as the TradingView scanner            |
//|  BUY : EMA fast crosses above EMA slow on a CLOSED candle        |
//|  SELL: EMA slow crosses above EMA fast on a CLOSED candle        |
//|  Entry = close of the signal candle, SL = 2 x ATR, TP = 1R..4R   |
//+------------------------------------------------------------------+
bool ComputeSignal(SigState &st)
  {
   MqlRates r[];
   int warm = InpSlowEMA * 4;
   if(warm < 150)
      warm = 150;
   int need = InpBars;
   if(need < warm + 50)
      need = warm + 50;

   int n = CopyRates(st.sym, g_tf, 0, need, r);     // r[0] = oldest, r[n-1] = candle still forming
   if(n < warm + 20)
     {
      st.ok = false;                                  // history still loading - try again next refresh
      return false;
     }

   double e2[], e8[], atr[];
   ArrayResize(e2, n);
   ArrayResize(e8, n);
   ArrayResize(atr, n);

   double a2 = 2.0 / (InpFastEMA + 1.0);
   double a8 = 2.0 / (InpSlowEMA + 1.0);
   double aw = 1.0 / InpATRLen;                       // Wilder smoothing, as TradingView's ATR

   e2[0]  = r[0].close;
   e8[0]  = r[0].close;
   atr[0] = r[0].high - r[0].low;
   for(int i = 1; i < n; i++)
     {
      e2[i] = a2 * r[i].close + (1.0 - a2) * e2[i - 1];
      e8[i] = a8 * r[i].close + (1.0 - a8) * e8[i - 1];
      double tr = MathMax(r[i].high - r[i].low,
                          MathMax(MathAbs(r[i].high - r[i - 1].close), MathAbs(r[i].low - r[i - 1].close)));
      atr[i] = aw * tr + (1.0 - aw) * atr[i - 1];
     }

   st.ok     = true;
   st.digits = (int)SymbolInfoInteger(st.sym, SYMBOL_DIGITS);
   st.price  = r[n - 1].close;

   //--- returns of closed candles, kept for the correlation between symbols
   //    (skipped when the previous candle is not the adjacent one: overnight or weekend gap)
   if(InpShowCorr || InpTradeSkipCorr)
     {
      int ps = PeriodSeconds(g_tf);
      ArrayResize(st.rt, n);
      ArrayResize(st.rv, n);
      int m = 0;
      for(int i = 1; i <= n - 2; i++)
        {
         long gap = (long)(r[i].time - r[i - 1].time);
         if(gap <= (long)(ps * 1.5) && r[i - 1].close > 0.0 && r[i].close > 0.0)
           {
            st.rt[m] = r[i].time;
            st.rv[m] = MathLog(r[i].close / r[i - 1].close);
            m++;
           }
        }
      ArrayResize(st.rt, m);
      ArrayResize(st.rv, m);
     }

   //--- most recent crossover on a closed candle (n-1 is still forming, so start at n-2)
   int sb  = -1;
   int dir = 0;
   for(int i = n - 2; i > warm; i--)
     {
      bool longX  = (e2[i] > e8[i] && e2[i - 1] <= e8[i - 1]);
      bool shortX = (e8[i] > e2[i] && e8[i - 1] <= e2[i - 1]);
      if(longX || shortX)
        {
         sb  = i;
         dir = longX ? 1 : -1;
         break;
        }
     }

   if(sb < 0)
     {
      st.dir     = 0;
      st.sigT    = 0;
      st.sigBarT = 0;
      st.live    = false;
      return true;
     }

   //--- trend filter: a signal against the higher timeframe trend is treated as no signal
   if(InpTrendFilter)
     {
      datetime closeT = (datetime)(r[sb].time + PeriodSeconds(g_tf));
      if(TrendBias(st.sym, closeT) != dir)
        {
         st.dir     = 0;
         st.sigT    = 0;
         st.sigBarT = 0;
         st.live    = false;
         return true;
        }
     }

   st.dir     = dir;
   st.entry   = r[sb].close;
   st.risk    = atr[sb] * InpATRMult;
   double step = st.risk * InpTPFactor;
   st.sl      = st.entry - dir * st.risk;
   for(int k = 0; k < 4; k++)
      st.tp[k] = st.entry + dir * step * (k + 1);
   st.sigBarT = r[sb].time;
   st.sigT    = (datetime)(r[sb].time + PeriodSeconds(g_tf));
   st.sigHigh = r[sb].high;
   st.sigLow  = r[sb].low;

   //--- follow the trade candle by candle after the signal
   st.hits    = 0;
   st.slHit   = false;
   st.live    = true;
   st.endBarT = 0;
   for(int j = sb + 1; j < n && st.live; j++)
     {
      int h = 0;
      for(int k = 3; k >= 0; k--)
        {
         bool reached = (dir == 1) ? (r[j].high >= st.tp[k]) : (r[j].low <= st.tp[k]);
         if(reached)
           {
            h = k + 1;
            break;
           }
        }
      if(h > st.hits)
         st.hits = h;
      st.slHit = (dir == 1) ? (r[j].low <= st.sl) : (r[j].high >= st.sl);
      if(st.slHit || st.hits == 4)
        {
         st.live    = false;
         st.endBarT = r[j].time;
        }
     }
   return true;
  }

//+------------------------------------------------------------------+
//| Correlation between two symbols                                  |
//|  Uses the most recent candles that BOTH symbols have             |
//+------------------------------------------------------------------+
bool CorrOf(const int a, const int b, double &corr, int &used)
  {
   corr = 0.0;
   used = 0;
   int i = ArraySize(g_sig[a].rt) - 1;
   int j = ArraySize(g_sig[b].rt) - 1;
   double sx = 0.0, sy = 0.0, sxx = 0.0, syy = 0.0, sxy = 0.0;

   while(i >= 0 && j >= 0 && used < InpCorrLen)
     {
      datetime ta = g_sig[a].rt[i];
      datetime tb = g_sig[b].rt[j];
      if(ta == tb)
        {
         double x = g_sig[a].rv[i];
         double y = g_sig[b].rv[j];
         sx  += x;
         sy  += y;
         sxx += x * x;
         syy += y * y;
         sxy += x * y;
         used++;
         i--;
         j--;
        }
      else
         if(ta > tb)
            i--;
         else
            j--;
     }

   if(used < InpCorrMin)
      return false;
   double vx = sxx - sx * sx / used;
   double vy = syy - sy * sy / used;
   if(vx <= 0.0 || vy <= 0.0)
      return false;
   corr = (sxy - sx * sy / used) / MathSqrt(vx * vy);
   return true;
  }

//+------------------------------------------------------------------+
//| Overlap between every pair of running signals                    |
//|  overlap = correlation x direction A x direction B               |
//|  +1 = same bet twice, -1 = the two trades cancel out             |
//|  The EARLIEST signal of a group is kept, later ones are DUP      |
//+------------------------------------------------------------------+
void BuildOverlap()
  {
   g_nAct = 0;
   if(g_n == 0)
      return;

   int nn = g_n * g_n;
   ArrayResize(g_ov, nn);
   ArrayResize(g_cr, nn);
   ArrayResize(g_cn, nn);
   ArrayResize(g_dupOf, g_n);
   ArrayResize(g_act, g_n);
   ArrayInitialize(g_ov, EMPTY_VALUE);
   ArrayInitialize(g_cr, EMPTY_VALUE);
   ArrayInitialize(g_cn, 0);
   ArrayInitialize(g_dupOf, -1);

   //--- running signals inside the board's time window (both sides)
   datetime now = TimeTradeServer();
   for(int i = 0; i < g_n; i++)
     {
      if(!g_sig[i].ok || g_sig[i].dir == 0 || !g_sig[i].live)
         continue;
      if((double)(now - g_sig[i].sigT) / 60.0 > g_windowMin)
         continue;
      g_act[g_nAct] = i;
      g_nAct++;
     }
   if(!InpShowCorr || g_nAct < 2)
      return;

   //--- every pair
   for(int p = 0; p < g_nAct - 1; p++)
     {
      for(int q = p + 1; q < g_nAct; q++)
        {
         int    a = g_act[p];
         int    b = g_act[q];
         double c = 0.0;
         int    used = 0;
         bool   okc = CorrOf(a, b, c, used);
         g_cn[a * g_n + b] = used;
         g_cn[b * g_n + a] = used;
         if(okc)
           {
            double ov = c * g_sig[a].dir * g_sig[b].dir;
            g_cr[a * g_n + b] = c;
            g_cr[b * g_n + a] = c;
            g_ov[a * g_n + b] = ov;
            g_ov[b * g_n + a] = ov;
           }
        }
     }
   if(!InpMarkDup)
      return;

   //--- earliest signal first (ties: order in the symbol list)
   int ord[];
   ArrayResize(ord, g_nAct);
   for(int p = 0; p < g_nAct; p++)
      ord[p] = g_act[p];
   for(int p = 1; p < g_nAct; p++)
     {
      int key = ord[p];
      int j   = p - 1;
      while(j >= 0 && (g_sig[ord[j]].sigT > g_sig[key].sigT ||
                       (g_sig[ord[j]].sigT == g_sig[key].sigT && ord[j] > key)))
        {
         ord[j + 1] = ord[j];
         j--;
        }
      ord[j + 1] = key;
     }

   //--- a later signal that overlaps a kept one is its duplicate
   int kept[];
   ArrayResize(kept, g_nAct);
   int nk = 0;
   for(int p = 0; p < g_nAct; p++)
     {
      int    a  = ord[p];
      int    bk = -1;
      double bv = 0.0;
      for(int k = 0; k < nk; k++)
        {
         double v = g_ov[a * g_n + kept[k]];
         if(v == EMPTY_VALUE || v < InpCorrThr)
            continue;
         if(bk < 0 || v > bv)
           {
            bk = kept[k];
            bv = v;
           }
        }
      if(bk >= 0)
         g_dupOf[a] = bk;
      else
        {
         kept[nk] = a;
         nk++;
        }
     }
  }

string FmtOv(const double v)
  {
   return (v >= 0.0 ? "+" : "") + DoubleToString(v, 2);
  }

//+------------------------------------------------------------------+
//| Bot: positions opened by this program                            |
//+------------------------------------------------------------------+
int CountBotPositions()
  {
   int cnt = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0)
         continue;
      if(PositionGetInteger(POSITION_MAGIC) == InpMagic)
         cnt++;
     }
   return cnt;
  }

bool FindBotPosition(const string sym, ulong &ticket, int &dir)
  {
   ticket = 0;
   dir    = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0)
         continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagic)
         continue;
      if(PositionGetString(POSITION_SYMBOL) != sym)
         continue;
      ticket = tk;
      dir    = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? 1 : -1;
      return true;
     }
   return false;
  }

int SymbolIndex(const string sym)
  {
   for(int i = 0; i < g_n; i++)
      if(g_sig[i].sym == sym)
         return i;
   return -1;
  }

bool TradingAllowed()
  {
   return (TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) != 0 && MQLInfoInteger(MQL_TRADE_ALLOWED) != 0);
  }

//+------------------------------------------------------------------+
//| Bot: only ONE chart may trade                                    |
//|  If the program is on two charts, both would act on the same     |
//|  signal. The first chart holds the right to trade; a second one  |
//|  only shows the board and sends alerts.                          |
//+------------------------------------------------------------------+
string LockName(const string part)
  {
   return PFX + IntegerToString(InpMagic) + "_" + part;
  }

void BotLockUpdate()
  {
   g_botActive = false;
   if(!InpAutoTrade)
      return;
   if(g_isTester)
     {
      g_botActive = true;
      return;
     }
   string nOwner = LockName("owner");
   string nBeat  = LockName("beat");
   double now    = (double)TimeLocal();
   double stale  = 30.0;
   if(InpRefreshSec * 3.0 > stale)
      stale = InpRefreshSec * 3.0;

   bool mine   = (GlobalVariableCheck(nOwner) && GlobalVariableGet(nOwner) == g_botToken);
   bool isFree = (!GlobalVariableCheck(nOwner) || !GlobalVariableCheck(nBeat) || (now - GlobalVariableGet(nBeat)) > stale);
   if(mine || isFree)
     {
      GlobalVariableSet(nOwner, g_botToken);
      GlobalVariableSet(nBeat, now);
      g_botActive = true;
     }
  }

void BotLockRelease()
  {
   if(g_isTester || !g_botActive)
      return;
   string nOwner = LockName("owner");
   if(GlobalVariableCheck(nOwner) && GlobalVariableGet(nOwner) == g_botToken)
     {
      GlobalVariableDel(nOwner);
      GlobalVariableDel(LockName("beat"));
     }
   g_botActive = false;
  }

//+------------------------------------------------------------------+
//| Risk protection (v2.30)                                          |
//+------------------------------------------------------------------+
double RiskMoneyNow()
  {
   double balance = AccountInfoDouble(ACCOUNT_BALANCE);
   return (InpRiskMode == RISK_FIXED) ? InpRiskMoney : balance * InpRiskPct / 100.0;
  }

// money made or lost today (computer's calendar day) on trades this bot closed
double TodayClosedPL()
  {
   datetime loc = TimeLocal();
   datetime locMidnight = (datetime)((long)loc - ((long)loc % 86400));
   datetime srvStart = TimeTradeServer() - (loc - locMidnight);
   if(!HistorySelect(srvStart, TimeTradeServer() + 60))
      return 0.0;
   double pl = 0.0;
   int total = HistoryDealsTotal();
   for(int i = 0; i < total; i++)
     {
      ulong dt = HistoryDealGetTicket(i);
      if(dt == 0)
         continue;
      if(HistoryDealGetInteger(dt, DEAL_MAGIC) != InpMagic)
         continue;
      long entry = HistoryDealGetInteger(dt, DEAL_ENTRY);
      if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY)
         continue;
      pl += HistoryDealGetDouble(dt, DEAL_PROFIT) + HistoryDealGetDouble(dt, DEAL_SWAP) + HistoryDealGetDouble(dt, DEAL_COMMISSION);
     }
   return pl;
  }

// money that would be lost if every open trade of this bot hit its stop
double OpenRisk()
  {
   double sum = 0.0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0)
         continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagic)
         continue;
      double slp = PositionGetDouble(POSITION_SL);
      if(slp <= 0.0)
         continue;
      ENUM_ORDER_TYPE ot = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
      double loss = 0.0;
      if(OrderCalcProfit(ot, PositionGetString(POSITION_SYMBOL), PositionGetDouble(POSITION_VOLUME),
                         PositionGetDouble(POSITION_PRICE_OPEN), slp, loss) && loss < 0.0)
         sum += -loss;
     }
   return sum;
  }

// account stop: track the equity peak, pause the bot after a deep fall
void UpdateAccountStop()
  {
   if(InpMaxDDPct <= 0.0 || g_isTester)
      return;
   string nPeak = LockName("peak");
   string nHalt = LockName("halt");
   double eq = AccountInfoDouble(ACCOUNT_EQUITY);
   if(eq <= 0.0)
      return;
   double peak = GlobalVariableCheck(nPeak) ? GlobalVariableGet(nPeak) : 0.0;
   if(eq > peak)
     {
      peak = eq;
      GlobalVariableSet(nPeak, peak);
     }
   if(!GlobalVariableCheck(nHalt) && eq < peak * (1.0 - InpMaxDDPct / 100.0))
     {
      GlobalVariableSet(nHalt, 1.0);
      if(!g_stopAlerted)
        {
         string msg = InpBotName + ": ACCOUNT STOP. Equity " + DoubleToString(eq, 2) + " is " + DoubleToString(InpMaxDDPct, 0) +
                      "% below its peak of " + DoubleToString(peak, 2) + ". No new trades until you reset it.";
         Print(msg);
         if(InpPopup)
            Alert(msg);
         if(InpPush)
            SendNotification(StringSubstr(msg, 0, 250));
         g_stopAlerted = true;
        }
     }
  }

// "" when new trades are allowed, otherwise a short reason
string GateCheck()
  {
   if(InpMaxDDPct > 0.0 && !g_isTester && GlobalVariableCheck(LockName("halt")))
      return "account stop";
   MqlDateTime lt;
   TimeToStruct(TimeLocal(), lt);
   if(InpNoWeekend && (lt.day_of_week == 0 || lt.day_of_week == 6 || (lt.day_of_week == 5 && lt.hour >= InpFriStopHour)))
      return "weekend";
   if(InpUseHours)
     {
      int sh = InpStartHour, eh = InpEndHour;
      bool inside = (sh <= eh) ? (lt.hour >= sh && lt.hour < eh) : (lt.hour >= sh || lt.hour < eh);
      if(!inside)
         return "outside hours " + IntegerToString(sh) + "-" + IntegerToString(eh);
     }
   if(InpDailyLossR > 0.0)
     {
      double rm = RiskMoneyNow();
      if(rm > 0.0 && TodayClosedPL() <= -InpDailyLossR * rm)
         return "daily loss brake";
     }
   return "";
  }

//+------------------------------------------------------------------+
//| Bot: act on a new signal                                         |
//|  Market order with the signal's SL and the chosen TP.            |
//|  Returns a short note: "TRADED ..." or "no trade: reason"        |
//+------------------------------------------------------------------+
string TryTrade(const int idx)
  {
   string sym = g_sig[idx].sym;
   int    dir = g_sig[idx].dir;

   //--- permissions
   if(!g_isTester && !InpAllowReal && AccountInfoInteger(ACCOUNT_TRADE_MODE) != ACCOUNT_TRADE_MODE_DEMO)
      return "no trade: real accounts are blocked in the settings";
   if(!TradingAllowed())
      return "no trade: the Algo Trading button is off";

   //--- only a signal whose candle has just closed
   int ps = PeriodSeconds(g_tf);
   if((long)(TimeTradeServer() - g_sig[idx].sigT) > (long)ps)
      return "no trade: signal is older than one candle";

   //--- a new signal on a symbol: either replace the bot's old trade, or keep holding it
   ulong oldTicket = 0;
   int   oldDir    = 0;
   bool  hasOld    = FindBotPosition(sym, oldTicket, oldDir);
   if(hasOld && !InpCloseOnNewSignal)
      return "no trade: still holding the earlier " + (oldDir == 1 ? "BUY" : "SELL") + " on this symbol (hold to stop or target)";
   if(hasOld)
     {
      g_trade.SetExpertMagicNumber((ulong)InpMagic);
      g_trade.SetDeviationInPoints((ulong)InpDeviation);
      g_trade.SetTypeFillingBySymbol(sym);
      if(!g_trade.PositionClose(oldTicket))
         return "no trade: could not close the old trade (" + g_trade.ResultRetcodeDescription() + ")";
     }

   //--- risk protection (v2.30): only blocks NEW trades
   string gate = GateCheck();
   if(gate != "")
      return "no trade: paused (" + gate + ")";
   if(InpMaxOpenRiskR > 0.0)
     {
      double rm = RiskMoneyNow();
      if(rm > 0.0 && (OpenRisk() + rm) / rm > InpMaxOpenRiskR + 0.05)
         return "no trade: open risk would go above " + DoubleToString(InpMaxOpenRiskR, 1) + "R";
     }

   if(CountBotPositions() >= InpMaxOpen)
      return "no trade: " + IntegerToString(InpMaxOpen) + " trades already open";

   //--- same bet as a trade that is already open?
   if(InpTradeSkipCorr)
     {
      for(int i = PositionsTotal() - 1; i >= 0; i--)
        {
         ulong tk = PositionGetTicket(i);
         if(tk == 0)
            continue;
         if(PositionGetInteger(POSITION_MAGIC) != InpMagic)
            continue;
         string psym = PositionGetString(POSITION_SYMBOL);
         int    pdir = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? 1 : -1;
         int    j    = SymbolIndex(psym);
         if(j < 0 || j == idx)
            continue;
         double c = 0.0;
         int    used = 0;
         if(CorrOf(idx, j, c, used))
           {
            double ov = c * dir * pdir;
            if(ov >= InpCorrThr)
               return "no trade: same bet as open " + psym + " (overlap " + FmtOv(ov) + ")";
           }
        }
     }

   //--- prices
   MqlTick tick;
   if(!SymbolInfoTick(sym, tick) || tick.ask <= 0.0 || tick.bid <= 0.0)
      return "no trade: no price";
   double price = (dir == 1) ? tick.ask : tick.bid;
   double risk  = g_sig[idx].risk;
   if(risk <= 0.0)
      return "no trade: no stop distance";
   if((tick.ask - tick.bid) > InpMaxSpreadR * risk)
      return "no trade: spread too wide";
   double moved = (price - g_sig[idx].entry) * dir / risk;
   if(MathAbs(moved) > InpMaxChaseR)
      return "no trade: price already moved " + DoubleToString(moved, 2) + "R from entry";

   // target: InpTargetR times the stop distance from the signal's entry (losing 1R at the stop, winning InpTargetR R at the target)
   int    dg = g_sig[idx].digits;
   double sl = NormalizeDouble(g_sig[idx].sl, dg);
   double tp = NormalizeDouble(g_sig[idx].entry + dir * risk * InpTargetR, dg);

   if(dir == 1 && !(sl < tick.bid && tp > tick.ask))
      return "no trade: price is already past the stop or target";
   if(dir == -1 && !(sl > tick.ask && tp < tick.bid))
      return "no trade: price is already past the stop or target";

   double minDist = (double)SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL) * SymbolInfoDouble(sym, SYMBOL_POINT);
   if(MathAbs(price - sl) < minDist || MathAbs(tp - price) < minDist)
      return "no trade: stop or target too close for this broker";

   //--- lot size from the money at risk
   ENUM_ORDER_TYPE typ = (dir == 1) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double lossPerLot = 0.0;
   if(!OrderCalcProfit(typ, sym, 1.0, price, sl, lossPerLot) || lossPerLot >= 0.0)
      return "no trade: could not work out the lot size";
   lossPerLot = -lossPerLot;

   double balance   = AccountInfoDouble(ACCOUNT_BALANCE);
   double riskMoney = (InpRiskMode == RISK_FIXED) ? InpRiskMoney : balance * InpRiskPct / 100.0;
   double vmin  = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
   double vmax  = SymbolInfoDouble(sym, SYMBOL_VOLUME_MAX);
   double vstep = SymbolInfoDouble(sym, SYMBOL_VOLUME_STEP);
   if(vstep <= 0.0)
      vstep = vmin;
   if(vmin <= 0.0 || balance <= 0.0)
      return "no trade: could not work out the lot size";

   double lots = MathFloor(riskMoney / lossPerLot / vstep + 1e-9) * vstep;
   if(lots < vmin)
     {
      double minRiskPct = vmin * lossPerLot / balance * 100.0;
      if(minRiskPct > InpMaxMinLotRisk)
         return "no trade: smallest lot would risk " + DoubleToString(minRiskPct, 1) + "% of the account";
      lots = vmin;
     }
   if(lots > vmax)
      lots = vmax;
   int vd = 0;
   double stepTmp = vstep;
   while(vd < 8 && MathAbs(stepTmp - MathRound(stepTmp)) > 1e-9)
     {
      stepTmp *= 10.0;
      vd++;
     }
   lots = NormalizeDouble(lots, vd);

   double margin = 0.0;
   double freeM  = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   if(OrderCalcMargin(typ, sym, lots, price, margin) && margin > freeM * InpMaxMarginPct / 100.0)
      return "no trade: needs " + DoubleToString(margin, 0) + " margin, over " + DoubleToString(InpMaxMarginPct, 0) + "% of free margin";

   //--- send
   g_trade.SetExpertMagicNumber((ulong)InpMagic);
   g_trade.SetDeviationInPoints((ulong)InpDeviation);
   g_trade.SetTypeFillingBySymbol(sym);
   string cm = StringSubstr(InpTag, 0, 10) + " " + TfText() + (InpTrendFilter ? " " + TrendTfText() + "F" : "") + " " + DoubleToString(InpTargetR, 1) + "R";
   bool sent = (dir == 1) ? g_trade.Buy(lots, sym, 0.0, sl, tp, cm) : g_trade.Sell(lots, sym, 0.0, sl, tp, cm);
   uint rc = g_trade.ResultRetcode();
   if(!sent || (rc != TRADE_RETCODE_DONE && rc != TRADE_RETCODE_PLACED && rc != TRADE_RETCODE_DONE_PARTIAL))
      return "no trade: broker refused (" + g_trade.ResultRetcodeDescription() + ")";

   return "TRADED " + DoubleToString(lots, vd) + " lots, target " + DoubleToString(InpTargetR, 1) + "R, risk " +
          DoubleToString(lots * lossPerLot, 2) + " " + AccountInfoString(ACCOUNT_CURRENCY);
  }

//+------------------------------------------------------------------+
//| Alerts                                                           |
//+------------------------------------------------------------------+
string UrlEncode(const string s)
  {
   string out = "";
   int len = StringLen(s);
   for(int i = 0; i < len; i++)
     {
      ushort ch = StringGetCharacter(s, i);
      if((ch >= 'A' && ch <= 'Z') || (ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9') ||
         ch == '-' || ch == '_' || ch == '.' || ch == '~')
         out += ShortToString(ch);
      else
         if(ch < 128)
            out += StringFormat("%%%02X", (int)ch);
         else
            out += "%3F";
     }
   return out;
  }

void SendTelegram(const string text)
  {
   if(InpTgToken == "" || InpTgChatId == "")
     {
      if(!g_tgWarned)
         Print("Mphikeleli MSS Hold: Telegram is on but the bot token or chat id is empty.");
      g_tgWarned = true;
      return;
     }

   string url  = "https://api.telegram.org/bot" + InpTgToken + "/sendMessage";
   string body = "chat_id=" + UrlEncode(InpTgChatId) + "&text=" + UrlEncode(text);

   char   post[];
   char   result[];
   string resHeaders = "";
   int copied = StringToCharArray(body, post, 0, WHOLE_ARRAY, CP_UTF8);
   if(copied <= 1)
      return;
   ArrayResize(post, copied - 1);                     // drop the terminating zero

   ResetLastError();
   int code = WebRequest("POST", url, "Content-Type: application/x-www-form-urlencoded\r\n", 5000, post, result, resHeaders);
   if(code == -1 && !g_tgWarned)
     {
      Print("Mphikeleli MSS Hold: Telegram failed (error ", GetLastError(),
            "). In MT5 open Tools > Options > Expert Advisors, tick 'Allow WebRequest for listed URL' and add https://api.telegram.org");
      g_tgWarned = true;
     }
  }

void CheckAlert(const int idx)
  {
   if(!g_sig[idx].ok)
      return;

   // First successful pass only records what is already there, so old signals never alert
   if(!g_sig[idx].synced)
     {
      g_sig[idx].alertedT = g_sig[idx].sigT;
      g_sig[idx].synced   = true;
      return;
     }
   if(g_sig[idx].sigT == g_sig[idx].alertedT)
      return;
   g_sig[idx].alertedT = g_sig[idx].sigT;
   if(g_sig[idx].dir == 0)
      return;

   // the bot acts first, so the alert can say what it did
   string note   = "";
   bool   traded = false;
   if(g_botActive)
     {
      note   = TryTrade(idx);
      traded = (StringFind(note, "TRADED") == 0);
      Print("BOT ", g_sig[idx].sym, " ", (g_sig[idx].dir == 1 ? "BUY" : "SELL"), ": ", note);
     }

   // duplicate of an earlier running signal?
   int dk = (ArraySize(g_dupOf) > idx) ? g_dupOf[idx] : -1;

   // alert filters (a signal the bot traded is always sent)
   if(!traded)
     {
      // same time window as the board, so a stale signal seen at a market open is not sent
      double ageMin = (double)(TimeTradeServer() - g_sig[idx].sigT) / 60.0;
      if(ageMin > g_windowMin)
         return;
      if(!SideOk(InpAlertSide, g_sig[idx].dir))
         return;
      if(dk >= 0 && InpAlertSkipDup)
        {
         Print("SIGNAL not sent (duplicate of ", g_sig[dk].sym, "): ", g_sig[idx].sym);
         return;
        }
     }

   int    dg   = g_sig[idx].digits;
   string side = (g_sig[idx].dir == 1) ? "BUY" : "SELL";
   string e    = DoubleToString(g_sig[idx].entry, dg);
   string sl   = DoubleToString(g_sig[idx].sl, dg);
   string t1   = DoubleToString(g_sig[idx].tp[0], dg);
   string t2   = DoubleToString(g_sig[idx].tp[1], dg);
   string t3   = DoubleToString(g_sig[idx].tp[2], dg);
   string t4   = DoubleToString(g_sig[idx].tp[3], dg);

   string oneLine = "[" + InpBotName + "] " + side + " " + g_sig[idx].sym + " " + TfText() + " | Entry " + e + " | SL " + sl +
                    " | TP1 " + t1 + " | TP2 " + t2 + " | TP3 " + t3 + " | TP4 " + t4;
   string multi   = InpBotName + "\n" + side + " " + g_sig[idx].sym + " " + TfText() + "\nEntry " + e + " | SL " + sl +
                    "\nTP1 " + t1 + " | TP2 " + t2 + "\nTP3 " + t3 + " | TP4 " + t4;
   if(dk >= 0)
     {
      string dupTx = "DUPLICATE of " + g_sig[dk].sym + " (overlap " + FmtOv(g_ov[idx * g_n + dk]) + ")";
      oneLine += " | " + dupTx;
      multi   += "\n" + dupTx;
     }
   if(note != "")
     {
      oneLine += " | BOT " + note;
      multi   += "\nBOT " + note;
     }
   if(StringLen(oneLine) > 250)
      oneLine = StringSubstr(oneLine, 0, 250);      // phone notifications hold 255 characters

   Print("SIGNAL: ", oneLine);
   if(g_isTester)
      return;                                       // no pop-ups or phone messages during a backtest

   if(InpPopup)
      Alert(oneLine);

   if(InpPush)
     {
      ResetLastError();
      if(!SendNotification(oneLine) && !g_pushWarned)
        {
         Print("Mphikeleli MSS Hold: phone notification failed (error ", GetLastError(),
               "). In MT5 open Tools > Options > Notifications, tick 'Enable Push Notifications' and enter your MetaQuotes ID from the mobile app.");
         g_pushWarned = true;
        }
     }

   if(InpTelegram)
      SendTelegram(multi);
  }

//+------------------------------------------------------------------+
//| Board                                                            |
//+------------------------------------------------------------------+
string CellName(const int row, const int col)
  {
   return PFX + "C_" + IntegerToString(row) + "_" + IntegerToString(col);
  }

int PX(const int leftOffset)
  {
   return g_right ? (InpMarginX + g_totalW - leftOffset) : (InpMarginX + leftOffset);
  }

int PY(const int row)
  {
   return g_lower ? (InpMarginY + (g_R - row) * g_rowH) : (InpMarginY + row * g_rowH);
  }

void Cell(const string name, const int x, const int y, const int w, const int h,
          const string text, const color bg, const color fg)
  {
   if(ObjectFind(0, name) < 0)
     {
      ObjectCreate(0, name, OBJ_EDIT, 0, 0, 0);
      ObjectSetInteger(0, name, OBJPROP_READONLY, true);
      ObjectSetInteger(0, name, OBJPROP_ALIGN, ALIGN_CENTER);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, name, OBJPROP_BACK, false);
      ObjectSetInteger(0, name, OBJPROP_BORDER_COLOR, clrBlack);
      ObjectSetString(0, name, OBJPROP_FONT, "Arial");
      ObjectSetString(0, name, OBJPROP_TOOLTIP, "\n");   // no pop-up text unless one is set
     }
   ObjectSetInteger(0, name, OBJPROP_CORNER, InpCorner);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, name, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, name, OBJPROP_YSIZE, h);
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, InpFontSize);
   ObjectSetInteger(0, name, OBJPROP_BGCOLOR, bg);
   ObjectSetInteger(0, name, OBJPROP_COLOR, fg);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
  }

void DrawRow(const int row, const int si, const double ageMin, const int &colX[], const int &colW[])
  {
   bool  isBuy = (g_sig[si].dir == 1);
   int   dk    = (ArraySize(g_dupOf) > si) ? g_dupOf[si] : -1;
   bool  isDup = (dk >= 0);                       // same bet as an earlier running signal: dimmed
   int   dg    = g_sig[si].digits;
   int   hits  = g_sig[si].hits;
   bool  slHit = g_sig[si].slHit;

   color tint    = isDup ? CLR_DUPROW : (isBuy ? CLR_BUYROW : CLR_SELLROW);
   color fg      = isDup ? CLR_DUPTXT : clrWhite;
   color sideClr = isDup ? (isBuy ? CLR_BUYROW : CLR_SELLROW) : (isBuy ? CLR_BUY : CLR_SELL);
   color hitBg   = isDup ? CLR_DUPCELL : CLR_HIT;
   color hitFg   = isDup ? CLR_DUPTXT : clrBlack;

   double pl = 0.0;
   if(slHit)
      pl = -1.0;
   else
      if(hits == 4)
         pl = 4.0 * InpTPFactor;
      else
         if(g_sig[si].risk > 0.0)
            pl = (g_sig[si].price - g_sig[si].entry) * g_sig[si].dir / g_sig[si].risk;
   string plTx = (pl >= 0.0 ? "+" : "") + DoubleToString(pl, 1) + "R";

   string status = "ACTIVE";
   if(slHit)
      status = (hits > 0) ? ("SL HIT (after TP" + IntegerToString(hits) + ")") : "SL HIT";
   else
      if(hits == 4)
         status = "TP4 DONE";
      else
         if(hits > 0)
            status = "TP" + IntegerToString(hits) + " hit, running";

   color stBg = slHit ? CLR_SLHIT : (hits > 0 ? hitBg : tint);
   color stFg = slHit ? clrBlack : (hits > 0 ? hitFg : fg);

   int y = PY(row);
   Cell(CellName(row, 0), PX(colX[0]), y, colW[0], g_rowH, g_sig[si].sym, tint, fg);
   Cell(CellName(row, 1), PX(colX[1]), y, colW[1], g_rowH, isBuy ? "BUY" : "SELL", sideClr, fg);
   Cell(CellName(row, 2), PX(colX[2]), y, colW[2], g_rowH, AgeText(ageMin), tint, fg);
   Cell(CellName(row, 3), PX(colX[3]), y, colW[3], g_rowH, DoubleToString(g_sig[si].entry, dg),
        isDup ? CLR_DUPCELL : CLR_ENTRY, isDup ? CLR_DUPTXT : clrBlack);
   Cell(CellName(row, 4), PX(colX[4]), y, colW[4], g_rowH, DoubleToString(g_sig[si].sl, dg),
        slHit ? CLR_SLHIT : tint, slHit ? clrBlack : fg);
   for(int t = 0; t < 4; t++)
     {
      bool hit = (hits >= t + 1);
      Cell(CellName(row, 5 + t), PX(colX[5 + t]), y, colW[5 + t], g_rowH, DoubleToString(g_sig[si].tp[t], dg),
           hit ? hitBg : tint, hit ? hitFg : fg);
     }
   Cell(CellName(row, 9), PX(colX[9]), y, colW[9], g_rowH, DoubleToString(g_sig[si].price, dg), tint, fg);
   Cell(CellName(row, 10), PX(colX[10]), y, colW[10], g_rowH, plTx, tint,
        isDup ? CLR_DUPTXT : (pl >= 0.0 ? C'105,240,174' : C'255,138,128'));
   Cell(CellName(row, 11), PX(colX[11]), y, colW[11], g_rowH, status, stBg, stFg);

   //--- OVERLAP: the other running signal this one doubles up with the most
   if(!InpShowCorr)
      return;

   string ovTx  = "-";
   string ovTip = "No other running signal to compare with.";
   color  ovBg  = tint;
   color  ovFg  = clrGray;

   int    bi = -1;
   double bv = 0.0;
   if(g_sig[si].live)
     {
      for(int p = 0; p < g_nAct; p++)
        {
         int oi = g_act[p];
         if(oi == si)
            continue;
         double v = g_ov[si * g_n + oi];
         if(v == EMPTY_VALUE)
            continue;
         if(bi < 0 || v > bv)
           {
            bi = oi;
            bv = v;
           }
        }
     }

   if(!g_sig[si].live)
      ovTip = "This trade has finished, so it no longer overlaps with anything.";
   else
      if(isDup)
        {
         double dOv = g_ov[si * g_n + dk];
         ovBg  = CLR_DUPCELL;
         ovFg  = clrWhite;
         ovTx  = "DUP of " + g_sig[dk].sym + " " + FmtOv(dOv);
         ovTip = "Duplicate. " + g_sig[dk].sym + " fired first and is the same bet (overlap " + FmtOv(dOv) + ").\n" +
                 "Raw correlation of returns: " + DoubleToString(g_cr[si * g_n + dk], 2) + " over " +
                 IntegerToString(g_cn[si * g_n + dk]) + " shared candles.\nTaking both doubles the risk.";
        }
      else
         if(bi >= 0)
           {
            bool   flag  = (bv >= InpCorrThr);
            string oName = g_sig[bi].sym;
            ovBg  = flag ? CLR_FLAG : tint;
            ovFg  = flag ? clrBlack : clrWhite;
            ovTx  = (flag ? (InpMarkDup ? "KEEP | " : "! ") : "") + oName + " " + FmtOv(bv);
            ovTip = oName + " is " + (g_sig[bi].dir == 1 ? "BUY" : "SELL") + ", this is " + (isBuy ? "BUY" : "SELL") + ".\n" +
                    "Raw correlation of returns: " + DoubleToString(g_cr[si * g_n + bi], 2) + " over " +
                    IntegerToString(g_cn[si * g_n + bi]) + " shared candles.\n";
            if(flag)
               ovTip += InpMarkDup ? ("Same bet. This one fired first, so take this one and skip " + oName + ".")
                                   : "Same bet: taking both doubles the risk.";
            else
               if(bv <= -InpCorrThr)
                  ovTip += "Opposite bets: the two trades largely cancel out.";
               else
                  ovTip += "Below the flag level of " + DoubleToString(InpCorrThr, 2) + ".";
           }
         else
            if(g_nAct > 1)
              {
               ovTx  = "n/a";
               ovTip = "Not enough shared candles yet with the other running signals (need " + IntegerToString(InpCorrMin) + ").";
              }

   string ovName = CellName(row, 12);
   Cell(ovName, PX(colX[12]), y, colW[12], g_rowH, ovTx, ovBg, ovFg);
   ObjectSetString(0, ovName, OBJPROP_TOOLTIP, ovTip);
  }

void DrawBoard()
  {
   //--- layout
   g_ncols = InpShowCorr ? 13 : 12;
   double sc = InpFontSize / 9.0;
   if(sc < 0.5)
      sc = 0.5;
   int baseW[MAXCOLS] = {96, 52, 64, 80, 80, 80, 80, 80, 80, 80, 58, 132, 170};
   int colW[MAXCOLS];
   int colX[MAXCOLS];
   g_totalW = 0;
   for(int c = 0; c < MAXCOLS; c++)
     {
      colW[c] = (int)MathRound(baseW[c] * sc);
      colX[c] = g_totalW;
      if(c < g_ncols)
         g_totalW += colW[c];
     }
   g_rowH  = (int)MathRound(20.0 * sc);
   g_right = (InpCorner == CORNER_RIGHT_UPPER || InpCorner == CORNER_RIGHT_LOWER);
   g_lower = (InpCorner == CORNER_LEFT_LOWER  || InpCorner == CORNER_RIGHT_LOWER);

   //--- signals inside the time window that pass the Buy/Sell filter
   int      idx[];
   double   age[];
   int      n = 0;
   int      loading = 0;
   int      nDup = 0;
   datetime now = TimeTradeServer();
   ArrayResize(idx, g_n);
   ArrayResize(age, g_n);
   for(int i = 0; i < g_n; i++)
     {
      if(!g_sig[i].ok)
        {
         loading++;
         continue;
        }
      if(g_sig[i].dir == 0)
         continue;
      double a = (double)(now - g_sig[i].sigT) / 60.0;
      if(a > g_windowMin || !SideOk(InpSide, g_sig[i].dir))
         continue;
      idx[n] = i;
      age[n] = a;
      n++;
      if(ArraySize(g_dupOf) > i && g_dupOf[i] >= 0)
         nDup++;
     }

   //--- newest first
   for(int i = 1; i < n; i++)
     {
      int    ki = idx[i];
      double ka = age[i];
      int    j  = i - 1;
      while(j >= 0 && age[j] > ka)
        {
         idx[j + 1] = idx[j];
         age[j + 1] = age[j];
         j--;
        }
      idx[j + 1] = ki;
      age[j + 1] = ka;
     }

   int rows = (n < InpMaxRows) ? n : InpMaxRows;
   if(rows < 0)
      rows = 0;
   int bodyRows = (rows > 0) ? rows : 1;
   g_R = 2 + bodyRows;

   //--- title
   //    (one text box holds at most 63 characters, so the title bar is three boxes side by side)
   string tMid   = TfText() + "  |  last " + WinText() + "  |  " + SideText(InpSide);
   if(InpAutoTrade)
     {
      if(!g_botActive)
         tMid += "  |  BOT OFF (other chart)";
      else
         tMid += !TradingAllowed() ? "  |  BOT BLOCKED" : (g_gateNote != "" ? "  |  PAUSED: " + g_gateNote : "  |  BOT ON");
     }
   string tRight = IntegerToString(n) + " of " + IntegerToString(g_n) + " with signal";
   if(nDup > 0)
      tRight += "  |  " + IntegerToString(nDup) + (nDup == 1 ? " duplicate" : " duplicates");
   if(loading > 0)
      tRight += "  |  loading " + IntegerToString(loading);
   int w0 = colX[4];                       // SYMBOL..ENTRY
   int w1 = colX[9] - colX[4];             // SL..TP4
   int w2 = g_totalW - colX[9];            // PRICE..end
   string tLeft = InpBotName + (InpTrendFilter ? "  |  " + TrendTfText() + " TREND" : "");
   Cell(PFX + "T0", PX(0),       PY(0), w0, g_rowH, StringSubstr(tLeft, 0, 60), CLR_TITLE, clrWhite);
   Cell(PFX + "T1", PX(colX[4]), PY(0), w1, g_rowH, tMid,   CLR_TITLE, clrWhite);
   Cell(PFX + "T2", PX(colX[9]), PY(0), w2, g_rowH, tRight, CLR_TITLE, clrWhite);
   for(int t = 0; t < 3; t++)
      ObjectSetInteger(0, PFX + "T" + IntegerToString(t), OBJPROP_BORDER_COLOR, CLR_TITLE);

   //--- column headers
   string heads[MAXCOLS] = {"SYMBOL", "SIDE", "AGE", "ENTRY", "SL", "TP1", "TP2", "TP3", "TP4", "PRICE", "P/L", "STATUS", "OVERLAP"};
   for(int c = 0; c < g_ncols; c++)
      Cell(PFX + "H_" + IntegerToString(c), PX(colX[c]), PY(1), colW[c], g_rowH, heads[c], CLR_HEAD, clrWhite);

   //--- rows
   if(rows == 0)
     {
      Cell(CellName(2, 0), PX(0), PY(2), g_totalW, g_rowH, "No signals in the last " + WinText(), CLR_BG, clrSilver);
      for(int c = 1; c < MAXCOLS; c++)
         ObjectDelete(0, CellName(2, c));
     }
   else
     {
      for(int k = 0; k < rows; k++)
         DrawRow(2 + k, idx[k], age[k], colX, colW);
     }

   //--- remove rows left over from the previous refresh
   for(int rr = bodyRows; rr < g_prevRows; rr++)
      for(int c = 0; c < MAXCOLS; c++)
         ObjectDelete(0, CellName(2 + rr, c));
   g_prevRows = bodyRows;
  }

//+------------------------------------------------------------------+
//| Trade levels on the chart (same look as the TradingView version) |
//+------------------------------------------------------------------+
void Seg(const string name, const datetime t1, const datetime t2, const double price, const color clr)
  {
   if(ObjectFind(0, name) < 0)
     {
      ObjectCreate(0, name, OBJ_TREND, 0, t1, price, t2, price);
      ObjectSetInteger(0, name, OBJPROP_RAY_LEFT, false);
      ObjectSetInteger(0, name, OBJPROP_RAY_RIGHT, false);
      ObjectSetInteger(0, name, OBJPROP_BACK, true);          // behind the board, never across it
      ObjectSetInteger(0, name, OBJPROP_WIDTH, 2);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
     }
   ObjectMove(0, name, 0, t1, price);
   ObjectMove(0, name, 1, t2, price);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
  }

void Txt(const string name, const datetime t, const double price, const string text,
         const color clr, const ENUM_ANCHOR_POINT anchor)
  {
   if(ObjectFind(0, name) < 0)
     {
      ObjectCreate(0, name, OBJ_TEXT, 0, t, price);
      ObjectSetString(0, name, OBJPROP_FONT, "Arial Bold");
      ObjectSetInteger(0, name, OBJPROP_BACK, true);          // behind the board, never across it
      ObjectSetInteger(0, name, OBJPROP_FONTSIZE, 9);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
     }
   ObjectMove(0, name, 0, t, price);
   ObjectSetInteger(0, name, OBJPROP_ANCHOR, anchor);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
  }

void Box(const string name, const datetime t1, const double p1, const datetime t2, const double p2, const color clr)
  {
   if(ObjectFind(0, name) < 0)
     {
      ObjectCreate(0, name, OBJ_RECTANGLE, 0, t1, p1, t2, p2);
      ObjectSetInteger(0, name, OBJPROP_FILL, true);
      ObjectSetInteger(0, name, OBJPROP_BACK, true);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
     }
   ObjectMove(0, name, 0, t1, p1);
   ObjectMove(0, name, 1, t2, p2);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
  }

void DrawLevels()
  {
   string lp = PFX + "L_";
   if(!InpShowLevels || !g_chart.ok || g_chart.dir == 0)
     {
      ObjectsDeleteAll(0, lp);
      g_drawnSigT = 0;
      return;
     }

   // a new signal replaces the old drawing
   if(g_chart.sigT != g_drawnSigT)
     {
      ObjectsDeleteAll(0, lp);
      g_drawnSigT = g_chart.sigT;
     }

   int      ps    = PeriodSeconds(g_tf);
   datetime t1    = g_chart.sigBarT;
   datetime tLast = iTime(_Symbol, g_tf, 0);
   if(tLast == 0)
      tLast = TimeTradeServer();
   datetime tEnd  = g_chart.live ? tLast : g_chart.endBarT;
   int      ext   = (InpExtendBars < 1) ? 1 : InpExtendBars;
   datetime t2    = (datetime)(tEnd + ext * ps);         // lines stop a few candles past now, or past the exit
   int      dg    = g_chart.digits;
   bool     isBuy = (g_chart.dir == 1);

   if(InpShowBoxes)
     {
      Box(lp + "tpbox", t1, g_chart.entry, t2, g_chart.tp[3], CLR_TPBOX);
      Box(lp + "slbox", t1, g_chart.entry, t2, g_chart.sl, CLR_SLBOX);
     }
   else
     {
      ObjectDelete(0, lp + "tpbox");
      ObjectDelete(0, lp + "slbox");
     }

   Txt(lp + "sig", t1, isBuy ? g_chart.sigLow : g_chart.sigHigh, isBuy ? "BUY" : "SELL",
       isBuy ? clrLime : clrRed, isBuy ? ANCHOR_UPPER : ANCHOR_LOWER);

   Seg(lp + "entry", t1, t2, g_chart.entry, clrYellow);
   Txt(lp + "entryT", t2, g_chart.entry, " ENTRY " + DoubleToString(g_chart.entry, dg), clrYellow, ANCHOR_LEFT);

   for(int k = 0; k < 4; k++)
     {
      string id  = IntegerToString(k + 1);
      bool   hit = (g_chart.hits >= k + 1);
      Seg(lp + "tp" + id, t1, t2, g_chart.tp[k], clrLime);
      Txt(lp + "tpT" + id, t2, g_chart.tp[k], " TP " + id + (hit ? " HIT : " : " : ") + DoubleToString(g_chart.tp[k], dg),
          clrLime, ANCHOR_LEFT);
     }

   Seg(lp + "sl", t1, t2, g_chart.sl, clrRed);
   Txt(lp + "slT", t2, g_chart.sl, (g_chart.slHit ? " SL HIT : " : " SL : ") + DoubleToString(g_chart.sl, dg), clrRed, ANCHOR_LEFT);

   // the bot's own take profit (InpTargetR x the stop distance)
   if(InpAutoTrade)
     {
      double tgt = g_chart.entry + g_chart.dir * g_chart.risk * InpTargetR;
      Seg(lp + "tgt", t1, t2, tgt, clrAqua);
      ObjectSetInteger(0, lp + "tgt", OBJPROP_STYLE, STYLE_DASH);
      ObjectSetInteger(0, lp + "tgt", OBJPROP_WIDTH, 1);
      Txt(lp + "tgtT", t1, tgt, " BOT TARGET " + DoubleToString(InpTargetR, 1) + "R : " + DoubleToString(tgt, dg), clrAqua, ANCHOR_LEFT_LOWER);
     }
  }

//+------------------------------------------------------------------+
//| Main refresh                                                     |
//+------------------------------------------------------------------+
void Refresh()
  {
   BotLockUpdate();                      // keeps (or takes) this chart's right to trade
   if(g_botActive)
     {
      UpdateAccountStop();
      g_gateNote = GateCheck();
     }
   for(int i = 0; i < g_n; i++)
      ComputeSignal(g_sig[i]);
   BuildOverlap();                       // needs every symbol's candles, so it runs after the loop
   for(int i = 0; i < g_n; i++)
      CheckAlert(i);
   if(g_isTester && !g_isVisual)
      return;                            // nothing to draw in a non-visual backtest
   ComputeSignal(g_chart);
   DrawBoard();
   DrawLevels();
   ChartRedraw(0);
  }

//+------------------------------------------------------------------+
//| Program events                                                   |
//+------------------------------------------------------------------+
int OnInit()
  {
   if(InpAutoTrade && (InpTargetR < 0.2 || InpTargetR > 10.0))
     {
      Alert("Mphikeleli MSS Hold: the take profit must be between 0.2 and 10 times the risk.");
      return(INIT_PARAMETERS_INCORRECT);
     }
   if(InpAutoTrade && InpRiskMode == RISK_FIXED && InpRiskMoney <= 0.0)
     {
      Alert("Mphikeleli MSS Hold: the fixed risk amount must be above 0.");
      return(INIT_PARAMETERS_INCORRECT);
     }
   if(InpAutoTrade && InpRiskMode == RISK_PCT && (InpRiskPct <= 0.0 || InpRiskPct > 25.0))
     {
      Alert("Mphikeleli MSS Hold: risk per trade must be above 0 and at most 25%.");
      return(INIT_PARAMETERS_INCORRECT);
     }
   if(InpFastEMA < 1 || InpSlowEMA <= InpFastEMA || InpATRLen < 1 || InpATRMult <= 0.0 || InpTPFactor <= 0.0)
     {
      Alert("Mphikeleli MSS Hold: check the strategy settings (slow EMA must be larger than fast EMA).");
      return(INIT_PARAMETERS_INCORRECT);
     }

   if(InpUseHours && (InpStartHour < 0 || InpStartHour > 23 || InpEndHour < 1 || InpEndHour > 24 || InpStartHour == InpEndHour))
     {
      Alert("Mphikeleli MSS Hold: trading hours must be From 0-23 and Until 1-24, and not the same.");
      return(INIT_PARAMETERS_INCORRECT);
     }

   g_tf = (InpTF == PERIOD_CURRENT) ? (ENUM_TIMEFRAMES)Period() : InpTF;
   int tfMin = PeriodSeconds(g_tf) / 60;
   if(!InpAutoWindow)
      g_windowMin = InpWinManual;
   else
      g_windowMin = (tfMin <= 30) ? InpWinLow : ((tfMin <= 60) ? InpWinH1 : InpWinH4);

   ObjectsDeleteAll(0, PFX);
   g_prevRows   = 0;
   g_drawnSigT  = 0;
   g_pushWarned = false;
   g_tgWarned   = false;

   BuildSymbolList();
   ResetState(g_chart, _Symbol);

   // the price labels sit to the right of the last candle, so the chart needs empty space there
   if(InpShowLevels && InpChartShift)
     {
      ChartSetInteger(0, CHART_SHIFT, true);
      ChartSetDouble(0, CHART_SHIFT_SIZE, 25.0);
     }

   g_isTester = (MQLInfoInteger(MQL_TESTER) != 0);
   g_isVisual = (MQLInfoInteger(MQL_VISUAL_MODE) != 0);
   g_lastM1   = 0;
   if(g_botToken == 0.0)
     {
      MathSrand(GetTickCount());
      g_botToken = (double)(1 + MathRand()) * 100000.0 + (double)(GetTickCount() % 100000);
     }
   g_trade.SetExpertMagicNumber((ulong)InpMagic);
   g_trade.SetDeviationInPoints((ulong)InpDeviation);
   g_stopAlerted = false;
   if(InpResetStop)
     {
      GlobalVariableDel(LockName("halt"));
      GlobalVariableDel(LockName("peak"));
      Print(InpBotName, ": account stop reset. Set 'Reset the account stop' back to false.");
     }

   if(InpAutoTrade)
      Print(InpBotName, ": protection - weekend ", (InpNoWeekend ? "off from Friday " + IntegerToString(InpFriStopHour) + ":00" : "allowed"),
            ", hours ", (InpUseHours ? IntegerToString(InpStartHour) + ":00-" + IntegerToString(InpEndHour) + ":00" : "any"),
            ", daily brake ", (InpDailyLossR > 0.0 ? DoubleToString(InpDailyLossR, 1) + "R" : "off"),
            ", max open risk ", (InpMaxOpenRiskR > 0.0 ? DoubleToString(InpMaxOpenRiskR, 1) + "R" : "off"),
            ", account stop ", (InpMaxDDPct > 0.0 ? DoubleToString(InpMaxDDPct, 0) + "% below peak" : "off"), ".");
   if(InpAutoTrade)
      Print(InpBotName, ": AUTO TRADING IS ON. Risk ",
            (InpRiskMode == RISK_FIXED ? DoubleToString(InpRiskMoney, 2) + " " + AccountInfoString(ACCOUNT_CURRENCY) : DoubleToString(InpRiskPct, 2) + "%"),
            " per trade, target ", DoubleToString(InpTargetR, 1), "R, max ", InpMaxOpen, " trades open, magic ", InpMagic,
            (InpTrendFilter ? ", " + TrendTfText() + " trend filter ON" : ""), ".");

   // live: refresh on a timer. Backtest: refresh once per minute of test time (see OnTick)
   if(!g_isTester)
     {
      int sec = (InpRefreshSec < 1) ? 1 : InpRefreshSec;
      EventSetTimer(sec);
     }
   Refresh();
   return(INIT_SUCCEEDED);
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();
   BotLockRelease();
   ObjectsDeleteAll(0, PFX);
   ChartRedraw(0);
  }

void OnTimer()
  {
   Refresh();
  }

void OnTick()
  {
   // Live, everything runs on the timer, so it keeps working when this chart's own market is closed.
   // In the Strategy Tester there is no need for that, so it refreshes once per minute of test time.
   if(!g_isTester)
      return;
   datetime m1 = iTime(_Symbol, PERIOD_M1, 0);
   if(m1 != g_lastM1)
     {
      g_lastM1 = m1;
      Refresh();
     }
  }
//+------------------------------------------------------------------+
