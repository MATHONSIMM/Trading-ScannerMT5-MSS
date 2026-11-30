//+------------------------------------------------------------------+
//|                                     MphikeleliBacktestReport.mq5 |
//|   Replays the Super Scanner strategy (EMA 11/34 cross, SL 2xATR) |
//|   over past candles for many symbols and saves one CSV table.    |
//|   v2.00: every broker symbol or chosen groups, runs in batches,  |
//|   targets 1/1.5/2/3/4R, 4-hour filter off AND on, drawdown,      |
//|   candles to stop / target. It is a SCRIPT: it never trades.     |
//+------------------------------------------------------------------+
#property copyright   "Mphikeleli Super Scanner"
#property version     "2.01"
#property description "Backtest for the EMA 11/34 crossover used by the Mphikeleli Super Scanner."
#property description "Tests each symbol at several targets, with and without the 4-hour trend filter,"
#property description "and saves the results to MQL5\\Files\\MSB_<broker>_<timeframe>.csv. It never places trades."
#property script_show_inputs

enum ENUM_SRC
  {
   SRC_ALL   = 0,   // Every tradable symbol the broker offers
   SRC_WATCH = 1,   // Everything in Market Watch
   SRC_LIST  = 2    // The list below
  };

enum ENUM_FMODE
  {
   FM_BOTH = 0,     // Test both: without and with the filter
   FM_OFF  = 1,     // Without the filter only
   FM_ON   = 2      // With the filter only
  };

#define MAXT 8

//+------------------------------------------------------------------+
//| Inputs                                                           |
//+------------------------------------------------------------------+
input group "What to test"
input ENUM_SRC        InpSource     = SRC_ALL;        // Symbols to test
input string          InpGroups     = "";             // Only these groups (words from the symbol folder, e.g. Forex,Crypto,Indices). Empty = all
input string          InpSymbols    = "BTCUSD,USOIL,TSLA,GOOGL,US30"; // Symbol list (used when 'Symbols to test' = the list)
input string          InpSuffix     = "";             // Broker suffix for the list, e.g. m (empty = detect automatically)
input int             InpStartAt    = 1;              // Start at symbol number (1 = new run; higher = continue a stopped run)
input int             InpMaxSymbols = 0;              // How many symbols in this run (0 = all the rest)
input ENUM_TIMEFRAMES InpTF         = PERIOD_M15;     // Timeframe to test
input int             InpBars       = 30000;          // Candles of history per symbol
input double          InpNewerPct   = 30.0;           // Newest % of history kept aside as the check period
input int             InpMinTrades  = 100;            // Fewer trades than this = too few to judge

input group "Targets and trend filter"
input string          InpTargets    = "1,1.5,2,3,4";  // Targets to test (times the stop distance)
input ENUM_FMODE      InpFilterMode = FM_BOTH;        // Higher timeframe trend filter
input ENUM_TIMEFRAMES InpTrendTF    = PERIOD_H4;      // Trend timeframe (fast EMA above slow EMA = up)

input group "Strategy (same as the scanner)"
input int             InpFastEMA    = 11;     // Fast EMA
input int             InpSlowEMA    = 34;     // Slow EMA
input int             InpATRLen     = 14;     // ATR length
input double          InpATRMult    = 2.0;    // ATR multiplier for SL

input group "Trading rules (same as the bot)"
input double          InpMaxSpreadR = 0.25;   // Skip if the spread is more than this part of the stop distance
input double          InpMaxChaseR  = 0.25;   // Skip if price already moved this far from entry (in R)

//+------------------------------------------------------------------+
//| Running totals for one set of trades                             |
//+------------------------------------------------------------------+
struct Stat
  {
   int               n;          // trades
   int               wins;       // trades that made money
   double            sumR;       // total result in R (1R = the amount risked)
   double            pos;        // sum of winning R
   double            neg;        // sum of losing R (positive number)
   int               streak;     // current losing streak
   int               maxStreak;  // longest losing streak
   double            eq;         // running total in R
   double            peak;       // highest running total so far
   double            maxDD;      // deepest fall from a peak, in R
   int               nT;         // trades that reached the target
   double            barsT;      // candles needed to reach the target (sum)
   int               nS;         // trades that hit the stop
   double            barsS;      // candles needed to hit the stop (sum)
  };

void StatAdd(Stat &s, const double r, const int kind, const int held)
  {
   s.n++;
   s.sumR += r;
   if(r > 0.0)
     {
      s.wins++;
      s.pos += r;
      s.streak = 0;
     }
   else
     {
      s.neg += -r;
      s.streak++;
      if(s.streak > s.maxStreak)
         s.maxStreak = s.streak;
     }
   s.eq += r;
   if(s.eq > s.peak)
      s.peak = s.eq;
   if(s.peak - s.eq > s.maxDD)
      s.maxDD = s.peak - s.eq;
   if(kind == 1)
     {
      s.nT++;
      s.barsT += held;
     }
   else
      if(kind == -1)
        {
         s.nS++;
         s.barsS += held;
        }
  }

double WinPct(const Stat &s)       { return (s.n > 0) ? 100.0 * s.wins / s.n : 0.0; }
double AvgR(const Stat &s)         { return (s.n > 0) ? s.sumR / s.n : 0.0; }
double AvgBarsT(const Stat &s)     { return (s.nT > 0) ? s.barsT / s.nT : 0.0; }
double AvgBarsS(const Stat &s)     { return (s.nS > 0) ? s.barsS / s.nS : 0.0; }
double ProfitFactor(const Stat &s)
  {
   if(s.neg > 0.0)
      return s.pos / s.neg;
   return (s.pos > 0.0) ? 99.0 : 0.0;
  }
string R2(const double v)          { return (v >= 0.0 ? "+" : "") + DoubleToString(v, 2); }
string D(const double v, const int dg) { return DoubleToString(v, dg); }

//+------------------------------------------------------------------+
//| Globals for the symbol being tested                              |
//+------------------------------------------------------------------+
double   g_tg[MAXT];       // targets in R
string   g_tgName[MAXT];   // "1R", "1.5R" ...
int      g_nt = 0;

MqlRates g_r[];
double   g_atr[];
int      g_n = 0;
int      g_sigIdx[];
int      g_sigDir[];
int      g_sigBias[];
int      g_ns = 0;

//+------------------------------------------------------------------+
//| Targets                                                          |
//+------------------------------------------------------------------+
bool ParseTargets()
  {
   string parts[];
   int cnt = StringSplit(InpTargets, ',', parts);
   g_nt = 0;
   for(int i = 0; i < cnt && g_nt < MAXT; i++)
     {
      string p = parts[i];
      StringTrimLeft(p);
      StringTrimRight(p);
      double v = StringToDouble(p);
      if(v > 0.0)
         g_tg[g_nt++] = v;
     }
   // sort smallest first
   for(int a = 0; a < g_nt; a++)
      for(int b = a + 1; b < g_nt; b++)
         if(g_tg[b] < g_tg[a])
           {
            double t = g_tg[a];
            g_tg[a] = g_tg[b];
            g_tg[b] = t;
           }
   for(int k = 0; k < g_nt; k++)
      g_tgName[k] = DoubleToString(g_tg[k], (MathAbs(g_tg[k] - MathRound(g_tg[k])) < 1e-9) ? 0 : 1) + "R";
   return (g_nt > 0);
  }

//+------------------------------------------------------------------+
//| Symbols                                                          |
//+------------------------------------------------------------------+
string ResolveSymbol(const string baseName)
  {
   string cands[7];
   int    nc = 0;
   if(InpSuffix != "")
      cands[nc++] = baseName + InpSuffix;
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
         return cands[i];
     }
   return "";
  }

bool GroupOk(const string sym)
  {
   if(InpGroups == "")
      return true;
   string path = SymbolInfoString(sym, SYMBOL_PATH);
   StringToLower(path);
   string parts[];
   int cnt = StringSplit(InpGroups, ',', parts);
   for(int i = 0; i < cnt; i++)
     {
      string g = parts[i];
      StringTrimLeft(g);
      StringTrimRight(g);
      StringToLower(g);
      if(g != "" && StringFind(path, g) >= 0)
         return true;
     }
   return false;
  }

void AddUnique(string &list[], int &count, const string sym)
  {
   for(int k = 0; k < count; k++)
      if(list[k] == sym)
         return;
   ArrayResize(list, count + 1, 256);
   list[count] = sym;
   count++;
  }

int BuildList(string &list[])
  {
   int count = 0;
   ArrayResize(list, 0);

   if(InpSource == SRC_LIST)
     {
      string parts[];
      int    cnt = StringSplit(InpSymbols, ',', parts);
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
         AddUnique(list, count, sym);
        }
      if(missing != "")
         Print("Backtest: not found at this broker and skipped: ", missing);
      return count;
     }

   bool onlyWatch = (InpSource == SRC_WATCH);
   int  total = SymbolsTotal(onlyWatch);
   for(int i = 0; i < total; i++)
     {
      string sym = SymbolName(i, onlyWatch);
      if(sym == "")
         continue;
      if(SymbolInfoInteger(sym, SYMBOL_TRADE_MODE) != SYMBOL_TRADE_MODE_FULL)
         continue;                                   // skip close-only and disabled symbols
      if(!GroupOk(sym))
         continue;
      AddUnique(list, count, sym);
     }
   return count;
  }

//+------------------------------------------------------------------+
//| History: ask for the candles and wait while they download        |
//+------------------------------------------------------------------+
int LoadRates(const string sym, const ENUM_TIMEFRAMES tf, const int want, MqlRates &r[])
  {
   int n    = -1;
   int prev = -2;
   for(int a = 0; a < 40 && !IsStopped(); a++)
     {
      n = CopyRates(sym, tf, 0, want, r);
      if(n >= want)
         break;
      if(n > 0 && n == prev && a >= 6)
         break;                                   // no more history is coming
      prev = n;
      Sleep(250);
     }
   return n;
  }

//+------------------------------------------------------------------+
//| Load one symbol: candles, indicators, every signal and its       |
//| higher timeframe trend at the moment the signal closed           |
//+------------------------------------------------------------------+
bool PrepareSymbol(const string sym, const ENUM_TIMEFRAMES tf, int &bars, datetime &fromTime)
  {
   bars = 0;
   fromTime = 0;
   g_ns = 0;
   int warm = InpSlowEMA * 4;
   if(warm < 150)
      warm = 150;
   g_n = LoadRates(sym, tf, InpBars, g_r);
   if(g_n < warm + 100)
      return false;
   bars     = g_n;
   fromTime = g_r[warm].time;

   double e2[], e8[];
   ArrayResize(e2, g_n);
   ArrayResize(e8, g_n);
   ArrayResize(g_atr, g_n);
   double a2 = 2.0 / (InpFastEMA + 1.0);
   double a8 = 2.0 / (InpSlowEMA + 1.0);
   double aw = 1.0 / InpATRLen;
   e2[0]    = g_r[0].close;
   e8[0]    = g_r[0].close;
   g_atr[0] = g_r[0].high - g_r[0].low;
   for(int i = 1; i < g_n; i++)
     {
      e2[i] = a2 * g_r[i].close + (1.0 - a2) * e2[i - 1];
      e8[i] = a8 * g_r[i].close + (1.0 - a8) * e8[i - 1];
      double tr = MathMax(g_r[i].high - g_r[i].low,
                          MathMax(MathAbs(g_r[i].high - g_r[i - 1].close), MathAbs(g_r[i].low - g_r[i - 1].close)));
      g_atr[i] = aw * tr + (1.0 - aw) * g_atr[i - 1];
     }

   ArrayResize(g_sigIdx, g_n);
   ArrayResize(g_sigDir, g_n);
   ArrayResize(g_sigBias, g_n);
   for(int i = warm + 1; i <= g_n - 2; i++)
     {
      bool longX  = (e2[i] > e8[i] && e2[i - 1] <= e8[i - 1]);
      bool shortX = (e8[i] > e2[i] && e8[i - 1] <= e2[i - 1]);
      if(longX || shortX)
        {
         g_sigIdx[g_ns]  = i;
         g_sigDir[g_ns]  = longX ? 1 : -1;
         g_sigBias[g_ns] = 0;
         g_ns++;
        }
     }

   //--- trend at each signal, from the last higher timeframe candle that had CLOSED
   if(InpFilterMode != FM_OFF && g_ns > 0)
     {
      int psH   = PeriodSeconds(InpTrendTF);
      int psL   = PeriodSeconds(tf);
      int wantH = (int)((long)InpBars * psL / psH) + warm + 50;
      MqlRates h[];
      int nh = LoadRates(sym, InpTrendTF, wantH, h);
      if(nh > warm + 2)
        {
         double b2[], b8[];
         ArrayResize(b2, nh);
         ArrayResize(b8, nh);
         b2[0] = h[0].close;
         b8[0] = h[0].close;
         for(int k = 1; k < nh; k++)
           {
            b2[k] = a2 * h[k].close + (1.0 - a2) * b2[k - 1];
            b8[k] = a8 * h[k].close + (1.0 - a8) * b8[k - 1];
           }
         int kh = -1;
         for(int q = 0; q < g_ns; q++)
           {
            long closeT = (long)g_r[g_sigIdx[q]].time + psL;
            while(kh + 1 < nh && (long)h[kh + 1].time + psH <= closeT)
               kh++;
            if(kh >= warm)
               g_sigBias[q] = (b2[kh] > b8[kh]) ? 1 : ((b2[kh] < b8[kh]) ? -1 : 0);
           }
        }
     }
   return true;
  }

//+------------------------------------------------------------------+
//| Replay the prepared signals                                      |
//|  Entry: open of the candle AFTER the signal, plus spread.        |
//|  A trade ends at the stop, at the target, or when the next       |
//|  (accepted) signal fires. Stop and target in one candle = loss.  |
//+------------------------------------------------------------------+
void Replay(const string sym, const bool useFilter,
            Stat &all[], Stat &older[], Stat &newer[], int &skipped, double &spreadR)
  {
   skipped = 0;
   spreadR = 0.0;

   //--- the signals this mode accepts
   int idx[];
   int dirs[];
   ArrayResize(idx, g_ns);
   ArrayResize(dirs, g_ns);
   int ns = 0;
   for(int q = 0; q < g_ns; q++)
     {
      if(useFilter && g_sigBias[q] != g_sigDir[q])
         continue;
      idx[ns]  = g_sigIdx[q];
      dirs[ns] = g_sigDir[q];
      ns++;
     }
   if(ns == 0)
      return;

   double point     = SymbolInfoDouble(sym, SYMBOL_POINT);
   double curSpread = (double)SymbolInfoInteger(sym, SYMBOL_SPREAD) * point;
   int    newerPct  = (int)MathRound(InpNewerPct);
   if(newerPct < 0)
      newerPct = 0;
   if(newerPct > 90)
      newerPct = 90;
   int    splitIdx  = g_n - (int)((long)g_n * newerPct / 100);
   double spreadSum = 0.0;
   int    spreadCnt = 0;

   for(int s = 0; s < ns; s++)
     {
      int  i   = idx[s];
      int  dir = dirs[s];
      int  eb  = i + 1;
      bool hasNext = (s + 1 < ns);
      int  nextIdx = hasNext ? idx[s + 1] : g_n - 1;

      double risk0 = g_atr[i] * InpATRMult;
      if(risk0 <= 0.0)
         continue;
      double sigClose = g_r[i].close;
      double sl = sigClose - dir * risk0;

      double spr = g_r[eb].spread * point;
      if(spr <= 0.0)
         spr = curSpread;
      double entryPx = (dir == 1) ? g_r[eb].open + spr : g_r[eb].open;
      spreadSum += spr / risk0;
      spreadCnt++;

      //--- the bot's own entry filters (checked against the nearest target)
      double moved = (entryPx - sigClose) * dir / risk0;
      double tpMin = sigClose + dir * risk0 * g_tg[0];
      bool   past  = (dir == 1) ? !(sl < g_r[eb].open && tpMin > entryPx) : !(sl > g_r[eb].open + spr && tpMin < g_r[eb].open);
      if(spr > InpMaxSpreadR * risk0 || MathAbs(moved) > InpMaxChaseR || past)
        {
         skipped++;
         continue;
        }
      double riskA = MathAbs(entryPx - sl);
      if(riskA <= 0.0)
         continue;

      int lastBar = hasNext ? nextIdx : g_n - 2;
      for(int k = 0; k < g_nt; k++)
        {
         double tp = sigClose + dir * risk0 * g_tg[k];
         bool   closed = false;
         double res  = 0.0;
         int    kind = 0;
         int    held = 0;

         for(int j = eb; j <= lastBar; j++)
           {
            double sj = g_r[j].spread * point;
            if(sj <= 0.0)
               sj = curSpread;
            bool slHit, tpHit;
            if(dir == 1)
              {
               slHit = (g_r[j].low <= sl);
               tpHit = (g_r[j].high >= tp);
              }
            else
              {
               slHit = (g_r[j].high + sj >= sl);
               tpHit = (g_r[j].low + sj <= tp);
              }
            if(slHit)
              {
               res = -1.0;
               kind = -1;
               held = j - eb + 1;
               closed = true;
               break;
              }
            if(tpHit)
              {
               res = (tp - entryPx) * dir / riskA;
               kind = 1;
               held = j - eb + 1;
               closed = true;
               break;
              }
           }

         if(!closed)
           {
            if(!hasNext)
               continue;                                // still open at the end of the data
            int xb = nextIdx + 1;
            if(xb > g_n - 1)
               continue;
            double sx = g_r[xb].spread * point;
            if(sx <= 0.0)
               sx = curSpread;
            double exitPx = (dir == 1) ? g_r[xb].open : g_r[xb].open + sx;
            res  = (exitPx - entryPx) * dir / riskA;
            kind = 0;
            held = xb - eb;
           }

         StatAdd(all[k], res, kind, held);
         if(i < splitIdx)
            StatAdd(older[k], res, kind, held);
         else
            StatAdd(newer[k], res, kind, held);
        }
     }
   if(spreadCnt > 0)
      spreadR = spreadSum / spreadCnt;
  }

//+------------------------------------------------------------------+
//| Helpers for the output file                                      |
//+------------------------------------------------------------------+
string CleanText(string s)
  {
   StringReplace(s, ",", " ");
   StringReplace(s, "\"", "");
   StringReplace(s, "\r", " ");
   StringReplace(s, "\n", " ");
   return s;
  }

string BrokerTag()
  {
   string c = AccountInfoString(ACCOUNT_COMPANY);
   string out = "";
   for(int i = 0; i < StringLen(c) && StringLen(out) < 12; i++)
     {
      ushort ch = StringGetCharacter(c, i);
      if((ch >= 'A' && ch <= 'Z') || (ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9'))
         out += ShortToString(ch);
      else
         if(out != "")
            break;                                   // first word only, e.g. "Exness", "XM"
     }
   return (out == "") ? "Broker" : out;
  }

string HeaderLine()
  {
   string h = "Broker,TF,Symbol,Group,Filter,Verdict,BestTarget,Trades,Older_AvgR,Newer_AvgR,Newer_Trades,"
              "Best_Win%,Best_AvgR,Best_TotalR,Best_PF,Best_MaxDrawdownR,Best_LongestLosingRun,Best_AvgCandlesToTarget,AvgCandlesToStop";
   for(int k = 0; k < g_nt; k++)
      h += "," + g_tgName[k] + "_Win%," + g_tgName[k] + "_AvgR," + g_tgName[k] + "_TotalR," + g_tgName[k] + "_PF";
   h += ",Skipped,SpreadCost_%ofStop,Candles,From";
   return h;
  }

//+------------------------------------------------------------------+
//| Script start                                                     |
//+------------------------------------------------------------------+
void OnStart()
  {
   if(InpFastEMA < 1 || InpSlowEMA <= InpFastEMA || InpATRLen < 1 || InpATRMult <= 0.0)
     {
      Alert("Backtest: check the strategy settings (slow EMA must be larger than fast EMA).");
      return;
     }
   if(!ParseTargets())
     {
      Alert("Backtest: no valid targets. Use numbers separated by commas, e.g. 1,1.5,2,3,4");
      return;
     }

   ENUM_TIMEFRAMES tf = (InpTF == PERIOD_CURRENT) ? (ENUM_TIMEFRAMES)Period() : InpTF;
   string tfTx   = StringSubstr(EnumToString(tf), 7);
   string trTx   = StringSubstr(EnumToString(InpTrendTF), 7);
   string broker = BrokerTag();

   string list[];
   int    count = BuildList(list);
   if(count == 0)
     {
      Alert("Backtest: no symbols to test. Check 'Only these groups' or the symbol list.");
      return;
     }
   int startAt = MathMax(1, InpStartAt);
   if(startAt > count)
     {
      Alert("Backtest: start number ", startAt, " is past the last symbol (", count, ").");
      return;
     }
   int endAt = (InpMaxSymbols > 0) ? MathMin(count, startAt + InpMaxSymbols - 1) : count;

   //--- a new run starts a fresh file; a continued run adds to it
   string fileName = "MSB_" + broker + "_" + tfTx + ".csv";
   int fh;
   int flags = (startAt == 1) ? (FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_SHARE_READ)
                              : (FILE_READ | FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_SHARE_READ);
   fh = FileOpen(fileName, flags);
   if(fh == INVALID_HANDLE && startAt == 1)
     {
      // the file is locked (usually open in Excel): save under a new name instead of stopping
      int err = GetLastError();
      MqlDateTime dt;
      TimeToStruct(TimeLocal(), dt);
      string alt = "MSB_" + broker + "_" + tfTx + "_" + StringFormat("%02d%02d%02d", dt.hour, dt.min, dt.sec) + ".csv";
      fh = FileOpen(alt, flags);
      if(fh != INVALID_HANDLE)
        {
         Print("Backtest: ", fileName, " is in use (error ", err, "), so the results go to ", alt, " instead.");
         fileName = alt;
        }
     }
   if(fh == INVALID_HANDLE)
     {
      Alert("Backtest: could not open the file ", fileName, " (error ", GetLastError(), "). Close it in Excel, then run the script again.");
      return;
     }
   if(FileSize(fh) == 0)
      FileWriteString(fh, HeaderLine() + "\r\n");
   else
      FileSeek(fh, 0, SEEK_END);

   Print("Backtest v2.01: ", broker, " ", tfTx, " | symbols ", startAt, " to ", endAt, " of ", count,
         " | up to ", InpBars, " candles each | targets ", InpTargets,
         " | ", (InpFilterMode == FM_BOTH ? "filter off AND " + trTx + " filter on" : (InpFilterMode == FM_ON ? trTx + " filter on" : "no filter")),
         ". Results in R: 1R = the amount risked on a trade.");

   int tested = 0;
   int keep   = 0;
   int lastDone = startAt - 1;

   for(int si = startAt - 1; si < endAt && !IsStopped(); si++)
     {
      string sym = list[si];
      Comment("Mphikeleli backtest: ", si + 1, " of ", count, "  ", sym, "   (stop: right-click the chart > Remove script)");

      bool wasSelected = (SymbolInfoInteger(sym, SYMBOL_SELECT) != 0);
      SymbolSelect(sym, true);

      int      bars = 0;
      datetime fromTime = 0;
      bool ok = PrepareSymbol(sym, tf, bars, fromTime);
      string grp = CleanText(SymbolInfoString(sym, SYMBOL_PATH));
      int cut = StringFind(grp, "\\" + sym);
      if(cut > 0)
         grp = StringSubstr(grp, 0, cut);

      if(!ok)
        {
         FileWriteString(fh, broker + "," + tfTx + "," + CleanText(sym) + "," + grp + ",-,NO DATA\r\n");
         Print("Backtest: ", sym, " - not enough history, skipped.");
         if(!wasSelected)
            SymbolSelect(sym, false);
         lastDone = si + 1;
         continue;
        }

      for(int pass = 0; pass < 2; pass++)
        {
         bool useFilter = (pass == 1);
         if(useFilter && InpFilterMode == FM_OFF)
            continue;
         if(!useFilter && InpFilterMode == FM_ON)
            continue;

         Stat all[MAXT];
         Stat older[MAXT];
         Stat newer[MAXT];
         ZeroMemory(all);
         ZeroMemory(older);
         ZeroMemory(newer);
         int    skipped = 0;
         double spreadR = 0.0;
         Replay(sym, useFilter, all, older, newer, skipped, spreadR);

         //--- the target is chosen on the OLDER part, then judged on the NEWER part it has never seen
         int best = 0;
         for(int k = 1; k < g_nt; k++)
            if(AvgR(older[k]) > AvgR(older[best]))
               best = k;

         string verdict = "DROP";
         if(all[best].n < InpMinTrades)
            verdict = "TOO FEW";
         else
            if(AvgR(older[best]) > 0.0 && AvgR(newer[best]) > 0.0 && newer[best].n >= 20)
              {
               verdict = "KEEP";
               keep++;
              }

         // average candles to the stop does not depend on the target much: use the nearest target's trades
         string line = broker + "," + tfTx + "," + CleanText(sym) + "," + grp + "," + (useFilter ? trTx : "OFF") + "," + verdict + "," +
                       g_tgName[best] + "," + IntegerToString(all[best].n) + "," +
                       D(AvgR(older[best]), 3) + "," + D(AvgR(newer[best]), 3) + "," + IntegerToString(newer[best].n) + "," +
                       D(WinPct(all[best]), 1) + "," + D(AvgR(all[best]), 3) + "," + D(all[best].sumR, 1) + "," + D(ProfitFactor(all[best]), 2) + "," +
                       D(all[best].maxDD, 1) + "," + IntegerToString(all[best].maxStreak) + "," +
                       D(AvgBarsT(all[best]), 1) + "," + D(AvgBarsS(all[0]), 1);
         for(int k = 0; k < g_nt; k++)
            line += "," + D(WinPct(all[k]), 1) + "," + D(AvgR(all[k]), 3) + "," + D(all[k].sumR, 1) + "," + D(ProfitFactor(all[k]), 2);
         line += "," + IntegerToString(skipped) + "," + D(spreadR * 100.0, 1) + "," + IntegerToString(bars) + "," + TimeToString(fromTime, TIME_DATE);
         FileWriteString(fh, line + "\r\n");

         Print(sym, " | ", (useFilter ? trTx + " filter" : "no filter"), " | ", verdict, " | trades ", all[best].n,
               " | best ", g_tgName[best], ": win ", D(WinPct(all[best]), 0), "%, avg ", R2(AvgR(all[best])), "R",
               " (older ", R2(AvgR(older[best])), "R, newer ", R2(AvgR(newer[best])), "R), worst drawdown ", D(all[best].maxDD, 1), "R");
        }
      FileFlush(fh);
      tested++;
      lastDone = si + 1;
      if(!wasSelected)
         SymbolSelect(sym, false);                   // leave Market Watch as it was
     }

   FileClose(fh);
   Comment("");

   string nextTxt = (lastDone < count) ? " To continue, run it again with 'Start at symbol number' = " + IntegerToString(lastDone + 1) + "." : " All symbols done.";
   Print("Backtest finished: ", tested, " symbols tested (", startAt, " to ", lastDone, " of ", count, "), ", keep, " results marked KEEP. Saved in ",
         fileName, " (File > Open Data Folder > MQL5 > Files).", nextTxt);
   Alert("Backtest finished: symbols ", startAt, " to ", lastDone, " of ", count, ", ", keep, " KEEP. File: ", fileName, ".", nextTxt);
  }
//+------------------------------------------------------------------+
