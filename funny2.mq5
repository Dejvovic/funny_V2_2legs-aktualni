//+------------------------------------------------------------------+
//|                                         FunnyV2_MultiPair_EA.mq5 |
//|   Multi-Symbol FUNNY V2 (Split-Entry Grid | Shots | CSV Audit)   |
//|   FVG + Fractal + Trend (VYP / 3-EMA / Single EMA / VWAP)        |
//+------------------------------------------------------------------+
#property copyright "FunnyV2 Multi-Pair"
#property version   "6.79"
#property description "FUNNY V2 Multi-Pair (Split-Grid G40/60 + SL40 + FVG Screenshots + CSV Audit Export)"
#property strict

#include <Trade\Trade.mqh>

//--- Zpusob potvrzeni zmeny fraktalni struktury
enum ENUM_BREAKOUT_MODE
{
   BRK_FRACTAL_WICK     = 0, // Agresivni: pruraz high/low knotu fraktalove svicky (limit hned)
   BRK_OPPOSITE_FRACTAL = 1  // Konzervativni: cekani na pruraz nejblizsiho opacneho fraktalu
};

//--- Rezim trendoveho filtru
enum ENUM_EMA_MODE
{
   EMA_OFF          = 0, // Bez trendoveho filtru
   EMA_SEMAFOR_3    = 1, // Trojity EMA semafor (50 / 72 / 100)
   EMA_SINGLE_PRICE = 2, // Jedna EMA: cena nad/pod EMA (napr. EMA 100/200)
   EMA_VWAP         = 3  // VWAP: cena nad/pod VWAP (denni nebo tydenni)
};

//--- Resetovaci perioda VWAP
enum ENUM_VWAP_PERIOD
{
   VWAP_DAILY  = 0, // Denni VWAP (reset 00:00 serveru)
   VWAP_WEEKLY = 1  // Tydenni VWAP (reset pondeli 00:00)
};

//+------------------------------------------------------------------+
//|  1. UZIVATELSKE VSTUPY                                           |
//+------------------------------------------------------------------+
input group "=== SEZNAM PARU A TIMEFRAME (1 OKNO = VSECHNY PARY) ==="
input ENUM_TIMEFRAMES StrategyTF     = PERIOD_CURRENT; // Timeframe strategie (current / M15 / M30 / H1...)
input string PairsList               = "AUDCAD,AUDJPY,AUDUSD,CADJPY,EURAUD,EURCAD,EURJPY,EURUSD,GBPAUD,GBPCAD,GBPJPY,GBPUSD,USDCAD,USDJPY";
input string SymbolSuffix            = "";         // Pripadna pripona brokera (napr. ".r" nebo "m")
input bool   AutoTrade               = true;       // TRUE = obchoduje | FALSE = jen dashboard
input bool   ScanHistoryOnInit       = true;       // Po spusteni naskenovat historii vsech paru
input int    HistoryScanBars         = 2200;       // Svicek zpet (1 mesic M15=2200 | 1 rok M15=24000)

input group "=== RIZIKO, TARGET A BREAK-EVEN ==="
input double InpRiskPercent          = 0.5;        // Celkove riziko v % z uctu (0 = pevne USD nize)
input double InpRiskMoney            = 12.5;       // Pevne celkove riziko v USD (jen pokud InpRiskPercent == 0)
input double InpRewardToRisk         = 2.0;        // Target RRR z 1. vstupu (2.0 nebo 2.1 dle pravidel)
input bool   InpEnableAutoBE         = false;      // Zajisteni pozice na BE
input double InpBETriggerR           = 1.7;        // Kdy posunout SL na BE (+1.7 R)
input int    InpBEOffsetPoints       = 5;          // Pojistka BE do zisku (body)

input group "=== SPLIT-ENTRY GRID UVNITR FG ZONY ==="
input bool   InpEnableSplitGrid      = true;       // TRUE = rozdeli riziko na 2 limitky v zone | FALSE = klasicky 1 vstup
input double InpGrid1RiskSharePct    = 40.0;       // Podil rizika pro 1. limitku na hrane zony (%); zbytek jde do 2. limitky
input double InpGrid2DepthPct        = 50.0;       // Hloubka 2. limitky uvnitr zony (50 = polovina zony)
input bool   InpCancelGrid2OnClose   = true;       // Pokud se 1. pozice uzavre (TP/BE/SL), smazat nevyplnenou 2. limitku

input group "=== FUNNY V2 PRAVIDLA (PLATNOST ZONY DLE TF) ==="
input int    InpMinGapPoints         = 10;         // Min. velikost FVG mezery (body)
input int    InpZoneDurationM15      = 40;         // Platnost FG zony pro M15 (40 svicek = 10 hodin)
input int    InpZoneDurationM30      = 30;         // Platnost FG zony pro M30 (30 svicek = 15 hodin)
input int    InpZoneDurationOther    = 30;         // Platnost FG zony pro ostatni TF (H1 apod.)
input ENUM_BREAKOUT_MODE BreakoutMode = BRK_OPPOSITE_FRACTAL; // Pruraz knotu vs. opacny fraktal
input bool   InpAllowLeftCandle      = true;       // TRUE = 1. i 2. svicka vedle FVG | FALSE = jen 1.
input bool   InpAddSpreadToEntry     = true;       // Pripocist aktualni spread k hrane FG zony
input int    InpEntryOffsetPoints    = 0;          // Extra offset vstupu nad/pod hranou FG (body)
input int    InpSLOffsetPoints       = 40;         // Rezerva SL za fraktal znackou (body)
input bool   InpUseReverseBar        = true;       // TRUE = jen reverzni bar | FALSE = jakakoliv barva
input int    InpMaxDojiBodyPoints    = 10;         // Max. telo Doji (body); mensi -> setup ignorovan

input group "=== TREND FILTR (VYP / 3-EMA / SINGLE EMA / VWAP) ==="
input ENUM_EMA_MODE EmaFilterMode    = EMA_SINGLE_PRICE; // Rezim filtru (VYP / 3-EMA / Single EMA / VWAP)
input ENUM_VWAP_PERIOD VwapPeriod    = VWAP_DAILY; // [EMA_VWAP] Denni vs. Tydenni VWAP
input int    EmaSinglePeriod         = 100;        // [EMA_SINGLE_PRICE] Perioda jedine EMA (napr. 100/200)
input bool   InpRequireFracEMA       = false;      // TRUE = i fraktal musi byt nad/pod EMA nebo VWAP
input int    EmaRed                  = 100;        // [EMA_SEMAFOR_3] Cervena EMA
input int    EmaYellow               = 72;         // [EMA_SEMAFOR_3] Zluta EMA
input int    EmaGreen                = 50;         // [EMA_SEMAFOR_3] Zelena EMA

input group "=== OBCHODNI HODINY (ZONY NONSTOP 24/7 | LIMITKY 08-20h) ==="
input int    OrderStartHour          = 8;          // Od kdy zadavat cekajici limitky (napr. 8 = od 08:00)
input int    CancelHour              = 20;         // Ruseni cekajicich limitek u brokera (ve 20:00)

input group "=== PORTFOLIO, MULTI-TF & PROP FIRM OCHRANY ==="
input bool   AutoMagicByTF           = true;       // TRUE = automaticky jiny Magic pro M15 vs. M30 vs. H1
input bool   ShareRiskAcrossTFs      = true;       // TRUE = limity pozic/korelace/denni ztraty spolecne pro M15+M30
input bool   InpOneTradePerPair      = true;       // Max. 1 aktivni setup na jeden par
input int    MaxSimultaneousTrades   = 4;          // Max. soubeznych aktivnich paru napric portfoliem
input bool   EnableCurrencyCap       = true;       // Ochrana korelace (omezi soubeh stejne meny)
input int    MaxTradesPerCurrency    = 1;          // Max. aktivnich paru obsahujicich stejnou menu
input double MaxSpreadPips           = 3.5;        // Max. povoleny spread pri zadavani limitky (pipy)
input bool   EnableMaxDailyLoss      = true;       // Denni limit ztraty celeho uctu
input double MaxDailyLossPct         = 3.0;        // Max. denni ztrata v %
input bool   CloseAllOnDailyLoss     = true;       // Pri limitu zavrit vsechny pozice a limitky EA
input ulong  BaseMagicNumber         = 12400;      // Zakladni Magic (pri AutoMagicByTF tvori rodinu 12400xxx)
input int    Slippage                = 30;         // Max. skluz v bodech

input group "=== SCREENSHOTY A CSV AUDIT EXPORT ==="
input bool   EnableScreenshots       = true;       // Ulozit PNG grafu pri zadani kazde limitky
input string ScreenshotFolder        = "FunnyV2_Shots"; // Podslozka v MQL5\Files\
input int    ScreenshotWidth         = 1600;       // Sirka obrazku (px)
input int    ScreenshotHeight        = 900;        // Vyska obrazku (px)
input int    ScreenshotDelayMs       = 400;        // Cekani na vykresleni docasneho grafu (ms)
input bool   ExportTradeCSV          = true;       // Exportovat CSV ze skeneru i zivych vstupu do MQL5\Files\

input group "=== VYKRESLOVANI V REZIMU GRAF ==="
input bool   DrawAllFVGs             = true;       // Zakreslovat vsechny FVG na aktivnim grafu
input bool   DrawFractals            = true;       // Zakreslovat horni/dolni fraktaly (sipky)
input bool   DrawValidZones          = true;       // Zakreslovat platne FunnyV2 zony + breakout linie (24/7)
input bool   DrawVwapLine            = true;       // Zakreslovat VWAP linku (kdyz je aktivni EMA_VWAP)
input int    DrawHistoryBars         = 400;        // Kolik poslednich svicek vykreslit na grafu
input color  ClrFvgBull              = C'28,90,170';
input color  ClrFvgBear              = C'155,35,55';
input color  ClrZoneBull             = clrDarkSeaGreen;
input color  ClrZoneBear             = clrIndianRed;
input color  ClrFracUp               = clrGold;
input color  ClrFracDn               = clrAqua;
input color  ClrVwap                 = clrMagenta;

input group "=== FULLSCREEN DASHBOARD A PREPINAC ==="
input bool   HideChartFullscreen     = true;       // Vychozi stav po spusteni: TRUE=Dashboard | FALSE=Graf
input int    DashboardFontSize       = 10;         // Velikost pisma v dashboardu
input int    PanelX                  = 18;
input int    PanelY                  = 16;
input color  ClrFullscreenBg         = C'13,16,23';
input color  ClrPanelBg              = C'20,24,34';
input color  ClrPanelBorder          = clrSteelBlue;
input color  ClrPanelText            = clrWhiteSmoke;

//+------------------------------------------------------------------+
//|  2. DATOVE STRUKTURY                                             |
//+------------------------------------------------------------------+
struct SHistTrade
{
   datetime closeTime;
   double   netR;
};

struct SPairState
{
   string   rawName;
   string   symbol;
   ulong    magic;
   int      digits;
   double   point;
   double   pipValue;

   int      hEma100;
   int      hEma72;
   int      hEma50;
   int      hEmaSingle;
   int      hFractal;

   bool     valid;
   bool     scanned;
   datetime lastBarTime;
   int      liveEmaTrend;

   bool     zoneActive;
   int      zoneDir;
   double   zoneTop;
   double   zoneBot;
   double   fracExtremum;
   double   brkLine;
   datetime fracTime;
   datetime brkTime;
   double   fvgTop;
   double   fvgBot;
   datetime fvgStart;
   datetime fvgEnd;
   datetime zoneExpiry;
   bool     brkOccurred;
   bool     orderPlaced;
   bool     gridFilledAny;

   int      statBars;
   datetime statFromTime;
   datetime statToTime;
   int      statSetups;
   int      statTotal;
   int      statWin;
   int      statBE;
   int      statLoss;
   double   statNetR;
   double   statGrossWinR;
   double   statGrossLossR;
   double   statMaxDDR;
};

//--- Globalni promenne
CTrade          trade;
ENUM_TIMEFRAMES actTF              = PERIOD_M15;
string          actTFStr           = "M15";
int             actZoneDuration    = 40;
ulong           effectiveBaseMagic = 12400;
SPairState      pairs[];
int             pairCount          = 0;
SHistTrade      portTrades[];
double          portMaxDDR         = 0.0;
datetime        statDateFrom       = 0;
datetime        statDateTo         = 0;

datetime        currentDayStart    = 0;
double          dailyStartRef      = 0.0;
bool            dailyLossLocked    = false;
string          lastGlobalStatus   = "Cekam na setup...";
bool            allScannedLogged   = false;

bool            viewChartMode      = false;
bool            visualsDrawn       = false;
datetime        lastChartBarDrawn  = 0;

const string    OBJ_PANEL_PREFIX   = "FV2MP_PNL_";
const string    OBJ_VIS_PREFIX     = "FV2MP_VIS_";

string ViewModeGVName() { return "FV2MP_VIEW_" + IntegerToString((long)ChartID()); }

//+------------------------------------------------------------------+
//|  MULTI-TF MAGIC ISOLATION                                        |
//+------------------------------------------------------------------+
int GetTimeframeSlot(ENUM_TIMEFRAMES tf)
{
   switch(tf)
   {
      case PERIOD_M1:  return 1;
      case PERIOD_M2:  return 2;
      case PERIOD_M3:  return 3;
      case PERIOD_M4:  return 4;
      case PERIOD_M5:  return 5;
      case PERIOD_M6:  return 6;
      case PERIOD_M10: return 7;
      case PERIOD_M12: return 8;
      case PERIOD_M15: return 9;
      case PERIOD_M20: return 10;
      case PERIOD_M30: return 11;
      case PERIOD_H1:  return 12;
      case PERIOD_H2:  return 13;
      case PERIOD_H3:  return 14;
      case PERIOD_H4:  return 15;
      case PERIOD_H6:  return 16;
      case PERIOD_H8:  return 17;
      case PERIOD_H12: return 18;
      case PERIOD_D1:  return 19;
      case PERIOD_W1:  return 20;
      case PERIOD_MN1: return 21;
      default:         return 0;
   }
}

bool IsManagedMagic(ulong m)
{
   if(AutoMagicByTF && ShareRiskAcrossTFs)
   {
      ulong familyStart = BaseMagicNumber * 1000;
      return (m > familyStart && m < familyStart + 3000);
   }
   return (m > effectiveBaseMagic && m <= effectiveBaseMagic + (ulong)pairCount);
}

//+------------------------------------------------------------------+
//|  VYPOCET VWAP (denni / tydenni, bez externich indikatoru)        |
//+------------------------------------------------------------------+
long GetVwapAnchorKey(datetime t)
{
   if(VwapPeriod == VWAP_DAILY)
      return (long)(t / 86400);

   MqlDateTime dt;
   TimeToStruct(t, dt);
   int dow = (dt.day_of_week == 0) ? 7 : dt.day_of_week;
   datetime mon = t - (datetime)((dow - 1) * 86400);
   return (long)(mon / 86400);
}

void ComputeVwapSeries(const MqlRates &rates[], int cnt, double &vwap[])
{
   ArrayResize(vwap, cnt);
   ArraySetAsSeries(vwap, true);

   long   curKey = -1;
   double cumPV  = 0.0;
   double cumV   = 0.0;

   for(int i = cnt - 1; i >= 0; i--)
   {
      long k = GetVwapAnchorKey(rates[i].time);
      if(k != curKey)
      {
         curKey = k;
         cumPV  = 0.0;
         cumV   = 0.0;
      }
      double tp = (rates[i].high + rates[i].low + rates[i].close) / 3.0;
      double v  = (rates[i].tick_volume > 0) ? (double)rates[i].tick_volume : 1.0;
      cumPV += tp * v;
      cumV  += v;
      vwap[i] = (cumV > 0.0) ? (cumPV / cumV) : tp;
   }
}

double GetLiveVwapValue(string sym, int shift)
{
   int tfSec   = MathMax(60, PeriodSeconds(actTF));
   int spanSec = (VwapPeriod == VWAP_DAILY) ? 86400 : 604800;
   int need    = (spanSec / tfSec) + shift + 20;
   if(need > 3000) need = 3000;

   MqlRates r[];
   ArraySetAsSeries(r, true);
   int copied = CopyRates(sym, actTF, 0, need, r);
   if(copied <= shift) return 0.0;

   long   targetKey = GetVwapAnchorKey(r[shift].time);
   double cumPV = 0.0, cumV = 0.0;

   for(int i = shift; i < copied; i++)
   {
      if(GetVwapAnchorKey(r[i].time) != targetKey) break;
      double tp = (r[i].high + r[i].low + r[i].close) / 3.0;
      double v  = (r[i].tick_volume > 0) ? (double)r[i].tick_volume : 1.0;
      cumPV += tp * v;
      cumV  += v;
   }
   return (cumV > 0.0) ? (cumPV / cumV) : 0.0;
}

//+------------------------------------------------------------------+
//|  FULLSCREEN MASKA GRAFU                                          |
//+------------------------------------------------------------------+
void ApplyFullscreenChartMask()
{
   if(MQLInfoInteger(MQL_TESTER)) return;
   ChartSetInteger(0, CHART_FOREGROUND,       false);
   ChartSetInteger(0, CHART_SHOW_DATE_SCALE,  false);
   ChartSetInteger(0, CHART_SHOW_PRICE_SCALE, false);
   ChartSetInteger(0, CHART_SHOW_OHLC,        false);
   ChartSetInteger(0, CHART_SHOW_GRID,        false);
}

void RestoreFullscreenChartMask()
{
   if(MQLInfoInteger(MQL_TESTER)) return;
   ChartSetInteger(0, CHART_FOREGROUND,       false);
   ChartSetInteger(0, CHART_SHOW_DATE_SCALE,  true);
   ChartSetInteger(0, CHART_SHOW_PRICE_SCALE, true);
   ChartSetInteger(0, CHART_SHOW_OHLC,        true);
   ChartSetInteger(0, CHART_SHOW_GRID,        false);
   ChartRedraw(0);
}

//+------------------------------------------------------------------+
//|  3. INICIALIZACE A UKONCENI                                      |
//+------------------------------------------------------------------+
int OnInit()
{
   actTF    = (StrategyTF == PERIOD_CURRENT) ? Period() : StrategyTF;
   actTFStr = EnumToString(actTF);
   StringReplace(actTFStr, "PERIOD_", "");

   if(actTF == PERIOD_M15)      actZoneDuration = InpZoneDurationM15;
   else if(actTF == PERIOD_M30) actZoneDuration = InpZoneDurationM30;
   else                         actZoneDuration = InpZoneDurationOther;

   effectiveBaseMagic = AutoMagicByTF
                        ? (BaseMagicNumber * 1000 + (ulong)GetTimeframeSlot(actTF) * 100)
                        : BaseMagicNumber;

   trade.SetDeviationInPoints(Slippage);
   Comment("");
   DeleteObjectsByPrefix(OBJ_PANEL_PREFIX);
   DeleteObjectsByPrefix(OBJ_VIS_PREFIX);
   ArrayResize(portTrades, 0);
   portMaxDDR = 0.0;
   statDateFrom = 0; statDateTo = 0;
   lastGlobalStatus = "Cekam na " + actTFStr + " setup...";
   visualsDrawn = false;
   lastChartBarDrawn = 0;

   string gvName = ViewModeGVName();
   if(GlobalVariableCheck(gvName))
      viewChartMode = (GlobalVariableGet(gvName) > 0.5);
   else
   {
      viewChartMode = !HideChartFullscreen;
      GlobalVariableSet(gvName, viewChartMode ? 1.0 : 0.0);
   }

   if(!ValidateInputs() || !InitializePairs())
      return(INIT_FAILED);

   Print(StringFormat("FunnyV2 MP [%s] v6.79 start | Magic: %I64u..%I64u | SplitGrid:%s (%.0f/%.0f @%.0f%%) | SLOff:%d | CSV:%s",
                      actTFStr, effectiveBaseMagic + 1, effectiveBaseMagic + (ulong)pairCount,
                      InpEnableSplitGrid ? "ANO" : "NE",
                      InpGrid1RiskSharePct, 100.0 - InpGrid1RiskSharePct, InpGrid2DepthPct,
                      InpSLOffsetPoints, ExportTradeCSV ? "ANO" : "NE"));

   if(viewChartMode)
      RestoreFullscreenChartMask();
   else
      ApplyFullscreenChartMask();

   UpdateDailyReference();
   allScannedLogged = false;
   InitScannerCSV();

   if(viewChartMode)
   {
      DrawCurrentChartVisuals();
      UpdateUI();
   }
   else
   {
      ProcessPendingScans();
      UpdateUI();
   }

   EventSetTimer(1);
   return(INIT_SUCCEEDED);
}

void OnDeinit(const int reason)
{
   EventKillTimer();
   for(int i = 0; i < pairCount; i++)
   {
      if(pairs[i].hEma100    != INVALID_HANDLE) IndicatorRelease(pairs[i].hEma100);
      if(pairs[i].hEma72     != INVALID_HANDLE) IndicatorRelease(pairs[i].hEma72);
      if(pairs[i].hEma50     != INVALID_HANDLE) IndicatorRelease(pairs[i].hEma50);
      if(pairs[i].hEmaSingle != INVALID_HANDLE) IndicatorRelease(pairs[i].hEmaSingle);
      if(pairs[i].hFractal   != INVALID_HANDLE) IndicatorRelease(pairs[i].hFractal);
   }

   DeleteObjectsByPrefix(OBJ_VIS_PREFIX);

   if(reason == REASON_REMOVE || reason == REASON_CHARTCLOSE || reason == REASON_PARAMETERS)
   {
      DeleteObjectsByPrefix(OBJ_PANEL_PREFIX);
      if(reason != REASON_PARAMETERS)
         GlobalVariableDel(ViewModeGVName());
      RestoreFullscreenChartMask();
      Comment("");
      ChartRedraw(0);
   }
}

//+------------------------------------------------------------------+
//|  OBSLUHA KLIKNUTI NA PREPINACE PARU A DASHBOARDU                 |
//+------------------------------------------------------------------+
void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   if(id == CHARTEVENT_CHART_CHANGE)
   {
      UpdateUI();
      return;
   }

   if(id != CHARTEVENT_OBJECT_CLICK) return;

   if(sparam == OBJ_PANEL_PREFIX + "BTN_DASH")
   {
      ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
      viewChartMode = false;
      GlobalVariableSet(ViewModeGVName(), 0.0);
      DeleteObjectsByPrefix(OBJ_VIS_PREFIX);
      DeleteObjectsByPrefix(OBJ_PANEL_PREFIX);
      ApplyFullscreenChartMask();
      ProcessPendingScans();
      UpdateUI();
      return;
   }

   if(sparam == OBJ_PANEL_PREFIX + "BTN_CHART")
   {
      ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
      SwitchToPairChart(_Symbol);
      return;
   }

   string btnPref = OBJ_PANEL_PREFIX + "BTN_P_";
   if(StringFind(sparam, btnPref) == 0)
   {
      ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
      int idx = (int)StringToInteger(StringSubstr(sparam, StringLen(btnPref)));
      if(idx >= 0 && idx < pairCount)
         SwitchToPairChart(pairs[idx].symbol);
      return;
   }
}

void SwitchToPairChart(string targetSym)
{
   viewChartMode = true;
   GlobalVariableSet(ViewModeGVName(), 1.0);

   if(targetSym != _Symbol || Period() != actTF)
   {
      DeleteObjectsByPrefix(OBJ_VIS_PREFIX);
      DeleteObjectsByPrefix(OBJ_PANEL_PREFIX);
      RestoreFullscreenChartMask();
      ChartSetSymbolPeriod(0, targetSym, actTF);
   }
   else
   {
      DeleteObjectsByPrefix(OBJ_PANEL_PREFIX);
      RestoreFullscreenChartMask();
      visualsDrawn = false;
      DrawCurrentChartVisuals();
      UpdateUI();
   }
}

bool ValidateInputs()
{
   if(InpRiskPercent <= 0 && InpRiskMoney <= 0) { Print("[CHYBA] Riziko musi byt > 0."); return false; }
   if(InpRewardToRisk <= 0 || InpMinGapPoints <= 0) { Print("[CHYBA] Neplatne parametry RRR/FVG."); return false; }
   if(InpZoneDurationM15 <= 0 || InpZoneDurationM30 <= 0 || InpZoneDurationOther <= 0)
   { Print("[CHYBA] Platnost zony (InpZoneDuration*) musi byt > 0."); return false; }
   if(InpEnableSplitGrid)
   {
      if(InpGrid1RiskSharePct <= 0.0 || InpGrid1RiskSharePct >= 100.0)
      { Print("[CHYBA] InpGrid1RiskSharePct musi byt mezi 1 a 99."); return false; }
      if(InpGrid2DepthPct <= 0.0 || InpGrid2DepthPct >= 100.0)
      { Print("[CHYBA] InpGrid2DepthPct musi byt mezi 1 a 99."); return false; }
   }
   if(EmaFilterMode == EMA_SEMAFOR_3 && (EmaRed <= EmaYellow || EmaYellow <= EmaGreen))
   { Print("[CHYBA] Musi platit EmaRed > EmaYellow > EmaGreen."); return false; }
   if(EmaFilterMode == EMA_SINGLE_PRICE && EmaSinglePeriod <= 0)
   { Print("[CHYBA] EmaSinglePeriod musi byt > 0."); return false; }
   if(OrderStartHour < 0 || OrderStartHour > 23 || CancelHour <= OrderStartHour || CancelHour > 24)
   { Print("[CHYBA] Musi platit 0 <= OrderStartHour < CancelHour <= 24."); return false; }
   return true;
}

bool InitializePairs()
{
   string tokens[];
   ushort sep = StringGetCharacter(",", 0);
   int rawCnt = StringSplit(PairsList, sep, tokens);
   if(rawCnt <= 0) return false;

   ArrayResize(pairs, 0);
   pairCount = 0;

   for(int i = 0; i < rawCnt; i++)
   {
      string nm = tokens[i];
      StringTrimLeft(nm); StringTrimRight(nm);
      if(nm == "") continue;

      string fullSym = nm + SymbolSuffix;
      if(!SymbolSelect(fullSym, true))
      {
         Print("FunnyV2 MP: Symbol '", fullSym, "' nenalezen v Market Watch - preskakuji.");
         continue;
      }

      int idx = pairCount;
      ArrayResize(pairs, pairCount + 1);
      pairCount++;

      pairs[idx].rawName  = nm;
      pairs[idx].symbol   = fullSym;
      pairs[idx].magic    = effectiveBaseMagic + (ulong)idx + 1;
      pairs[idx].digits   = (int)SymbolInfoInteger(fullSym, SYMBOL_DIGITS);
      pairs[idx].point    = SymbolInfoDouble(fullSym, SYMBOL_POINT);
      pairs[idx].pipValue = (pairs[idx].digits == 3 || pairs[idx].digits == 5) ? pairs[idx].point * 10.0 : pairs[idx].point;

      pairs[idx].hFractal   = iFractals(fullSym, actTF);
      pairs[idx].hEma100    = (EmaFilterMode == EMA_SEMAFOR_3)    ? iMA(fullSym, actTF, EmaRed,          0, MODE_EMA, PRICE_CLOSE) : INVALID_HANDLE;
      pairs[idx].hEma72     = (EmaFilterMode == EMA_SEMAFOR_3)    ? iMA(fullSym, actTF, EmaYellow,       0, MODE_EMA, PRICE_CLOSE) : INVALID_HANDLE;
      pairs[idx].hEma50     = (EmaFilterMode == EMA_SEMAFOR_3)    ? iMA(fullSym, actTF, EmaGreen,        0, MODE_EMA, PRICE_CLOSE) : INVALID_HANDLE;
      pairs[idx].hEmaSingle = (EmaFilterMode == EMA_SINGLE_PRICE) ? iMA(fullSym, actTF, EmaSinglePeriod, 0, MODE_EMA, PRICE_CLOSE) : INVALID_HANDLE;

      bool emaOK = true;
      if(EmaFilterMode == EMA_SEMAFOR_3)
         emaOK = (pairs[idx].hEma100 != INVALID_HANDLE && pairs[idx].hEma72 != INVALID_HANDLE && pairs[idx].hEma50 != INVALID_HANDLE);
      else if(EmaFilterMode == EMA_SINGLE_PRICE)
         emaOK = (pairs[idx].hEmaSingle != INVALID_HANDLE);

      pairs[idx].valid        = (pairs[idx].hFractal != INVALID_HANDLE && emaOK);
      pairs[idx].scanned      = false;
      pairs[idx].lastBarTime  = 0;
      pairs[idx].liveEmaTrend = 0;
      ResetPairZone(pairs[idx]);
      ResetPairStats(pairs[idx]);
   }
   return (pairCount > 0);
}

void ResetPairZone(SPairState &p)
{
   p.zoneActive = false; p.zoneDir = 0; p.zoneTop = 0; p.zoneBot = 0;
   p.fracExtremum = 0; p.brkLine = 0; p.fracTime = 0; p.brkTime = 0;
   p.fvgTop = 0; p.fvgBot = 0; p.fvgStart = 0; p.fvgEnd = 0;
   p.zoneExpiry = 0; p.brkOccurred = false; p.orderPlaced = false; p.gridFilledAny = false;
}

void ResetPairStats(SPairState &p)
{
   p.statBars = 0; p.statFromTime = 0; p.statToTime = 0;
   p.statSetups = 0; p.statTotal = 0;
   p.statWin = 0; p.statBE = 0; p.statLoss = 0;
   p.statNetR = 0.0; p.statGrossWinR = 0.0; p.statGrossLossR = 0.0; p.statMaxDDR = 0.0;
}

//+------------------------------------------------------------------+
//|  4. HLAVNI ENGINE (OnTick + OnTimer)                             |
//+------------------------------------------------------------------+
void OnTick()  { RunEngine(); }
void OnTimer() { RunEngine(); }

void RunEngine()
{
   bool needRedraw = false;

   if(ProcessPendingScans())
      needRedraw = true;

   if(viewChartMode && !MQLInfoInteger(MQL_TESTER))
   {
      datetime curChartBar = iTime(_Symbol, actTF, 0);
      if(!visualsDrawn || (curChartBar > 0 && curChartBar != lastChartBarDrawn))
         DrawCurrentChartVisuals();
   }

   if(EnableMaxDailyLoss)
   {
      CheckDailyLossLimit();
      if(dailyLossLocked) { UpdateUI(); return; }
   }

   MqlDateTime dtNow;
   TimeToStruct(TimeTradeServer(), dtNow);
   int  hour          = dtNow.hour;
   bool inOrderWindow = (hour >= OrderStartHour && hour < CancelHour);

   for(int i = 0; i < pairCount; i++)
   {
      if(!pairs[i].valid) continue;

      if(InpEnableAutoBE)
         ManageBreakEvenForPair(pairs[i]);

      // Mimo obchodni okno limitek zrusime jen jiz zadane cekajici limitky u brokera
      if(!inOrderWindow)
      {
         if(pairs[i].orderPlaced || CountPendingForPair(pairs[i]) > 0)
         {
            CancelPendingForPair(pairs[i]);
            ResetPairZone(pairs[i]);
            needRedraw = true;
         }
      }

      if(pairs[i].zoneActive)
      {
         int openCnt = CountPositionsForPair(pairs[i]);
         int pendCnt = CountPendingForPair(pairs[i]);

         if(pairs[i].orderPlaced)
         {
            if(openCnt > 0)
               pairs[i].gridFilledAny = true;

            // Pokud se 1. noha vyplnila a pak uzavrela (TP/BE/SL), zrusime zbyvajici 2. limitku
            if(InpCancelGrid2OnClose && pairs[i].gridFilledAny && openCnt == 0 && pendCnt > 0)
            {
               CancelPendingForPair(pairs[i]);
               ResetPairZone(pairs[i]);
               needRedraw = true;
            }
            else if(pendCnt == 0)
            {
               ResetPairZone(pairs[i]);
               needRedraw = true;
            }
            else if(TimeTradeServer() >= pairs[i].zoneExpiry)
            {
               CancelPendingForPair(pairs[i]);
               ResetPairZone(pairs[i]);
               needRedraw = true;
            }
         }
         else if(TimeTradeServer() >= pairs[i].zoneExpiry)
         {
            CancelPendingForPair(pairs[i]);
            ResetPairZone(pairs[i]);
            needRedraw = true;
         }
         else
         {
            if(!pairs[i].brkOccurred)
               CheckBreakoutForPair(pairs[i]);
            else if(!inOrderWindow)
            {
               // Mimo obchodni okno hlidame, zda cena zonu mezitim neotestovala
               double bid = SymbolInfoDouble(pairs[i].symbol, SYMBOL_BID);
               double ask = SymbolInfoDouble(pairs[i].symbol, SYMBOL_ASK);
               if((pairs[i].zoneDir == 1 && bid <= pairs[i].zoneTop) ||
                  (pairs[i].zoneDir == -1 && ask >= pairs[i].zoneBot))
               {
                  ResetPairZone(pairs[i]);
                  needRedraw = true;
               }
            }

            // Samotne polozeni limitky (nebo split-gridu) jen v oknu OrderStartHour..CancelHour
            if(pairs[i].zoneActive && pairs[i].brkOccurred && inOrderWindow)
            {
               PlaceLimitOrderForPair(pairs[i]);
               needRedraw = true;
            }
         }
      }

      datetime curBar = iTime(pairs[i].symbol, actTF, 0);
      if(curBar <= 0 || curBar == pairs[i].lastBarTime) continue;

      if(pairs[i].lastBarTime == 0 && !MQLInfoInteger(MQL_TESTER))
      {
         pairs[i].lastBarTime = curBar;
         if(IsPairDataReady(pairs[i])) UpdateLiveEmaTrend(pairs[i]);
         needRedraw = true;
         continue;
      }

      pairs[i].lastBarTime = curBar;
      if(!IsPairDataReady(pairs[i])) continue;

      UpdateLiveEmaTrend(pairs[i]);
      needRedraw = true;

      // Rozpoznavani zon bezi nonstop 24/7
      if(!pairs[i].zoneActive)
      {
         int existingPos = ShareRiskAcrossTFs ? CountAnyManagedPositionsOnSymbol(pairs[i].symbol)
                                              : CountPositionsForPair(pairs[i]);
         if(!InpOneTradePerPair || existingPos == 0)
            ScanLiveSetupForPair(pairs[i]);
      }
   }

   if(needRedraw)
      UpdateUI();
}

//+------------------------------------------------------------------+
//|  5. VYKRESLOVANI FVG, FRAKTALU, ZON A VWAP NA AKTIVNIM GRAFU     |
//+------------------------------------------------------------------+
int FindPairIndexBySymbol(string sym)
{
   for(int i = 0; i < pairCount; i++)
      if(pairs[i].symbol == sym) return i;
   return -1;
}

void DrawCurrentChartVisuals()
{
   if(MQLInfoInteger(MQL_TESTER)) return;

   int idx = FindPairIndexBySymbol(_Symbol);
   int hFrac = (idx >= 0) ? pairs[idx].hFractal : iFractals(_Symbol, actTF);
   if(hFrac == INVALID_HANDLE) return;

   int avail = iBars(_Symbol, actTF);
   if(avail < 30 || BarsCalculated(hFrac) < 30)
   {
      if(idx < 0) IndicatorRelease(hFrac);
      return;
   }

   int barsToDraw = MathMin(DrawHistoryBars, avail - 10);
   int extraPad   = (EmaFilterMode == EMA_VWAP && VwapPeriod == VWAP_WEEKLY) ? 550 : 120;
   int copyCnt    = MathMin(avail, barsToDraw + extraPad);
   if(copyCnt < 15)
   {
      if(idx < 0) IndicatorRelease(hFrac);
      return;
   }

   MqlRates rates[];
   double fUp[], fDn[];
   ArraySetAsSeries(rates, true); ArraySetAsSeries(fUp, true); ArraySetAsSeries(fDn, true);

   if(CopyRates(_Symbol, actTF, 0, copyCnt, rates) < copyCnt ||
      CopyBuffer(hFrac, 0, 0, copyCnt, fUp) < copyCnt ||
      CopyBuffer(hFrac, 1, 0, copyCnt, fDn) < copyCnt)
   {
      if(idx < 0) IndicatorRelease(hFrac);
      return;
   }

   double e100[], e72[], e50[], eSingle[], vwapArr[];
   bool hasTrendData = false;
   if(EmaFilterMode == EMA_SEMAFOR_3 && idx >= 0)
   {
      ArraySetAsSeries(e100, true); ArraySetAsSeries(e72, true); ArraySetAsSeries(e50, true);
      hasTrendData = (CopyBuffer(pairs[idx].hEma100, 0, 0, copyCnt, e100) == copyCnt &&
                      CopyBuffer(pairs[idx].hEma72,  0, 0, copyCnt, e72)  == copyCnt &&
                      CopyBuffer(pairs[idx].hEma50,  0, 0, copyCnt, e50)  == copyCnt);
   }
   else if(EmaFilterMode == EMA_SINGLE_PRICE && idx >= 0)
   {
      ArraySetAsSeries(eSingle, true);
      hasTrendData = (CopyBuffer(pairs[idx].hEmaSingle, 0, 0, copyCnt, eSingle) == copyCnt);
   }
   else if(EmaFilterMode == EMA_VWAP)
   {
      ComputeVwapSeries(rates, copyCnt, vwapArr);
      hasTrendData = true;
   }
   else if(EmaFilterMode == EMA_OFF)
      hasTrendData = true;

   DeleteObjectsByPrefix(OBJ_VIS_PREFIX);

   double pt     = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   int    tfSec  = PeriodSeconds(actTF);
   int    maxBar = MathMin(barsToDraw, copyCnt - 5);

   if(EmaFilterMode == EMA_VWAP && DrawVwapLine && hasTrendData)
   {
      for(int i = maxBar; i >= 1; i--)
      {
         if(GetVwapAnchorKey(rates[i].time) != GetVwapAnchorKey(rates[i - 1].time)) continue;
         string vNm = OBJ_VIS_PREFIX + "VW_" + IntegerToString(i);
         ObjectCreate(0, vNm, OBJ_TREND, 0, rates[i].time, vwapArr[i], rates[i - 1].time, vwapArr[i - 1]);
         ObjectSetInteger(0, vNm, OBJPROP_COLOR, ClrVwap);
         ObjectSetInteger(0, vNm, OBJPROP_WIDTH, 2);
         ObjectSetInteger(0, vNm, OBJPROP_RAY_RIGHT, false);
         ObjectSetInteger(0, vNm, OBJPROP_BACK, false);
         ObjectSetInteger(0, vNm, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, vNm, OBJPROP_HIDDEN, true);
      }
   }

   if(DrawFractals)
   {
      for(int i = maxBar; i >= 2; i--)
      {
         if(fUp[i] != EMPTY_VALUE)
         {
            string nm = OBJ_VIS_PREFIX + "FU_" + IntegerToString(i);
            ObjectCreate(0, nm, OBJ_ARROW, 0, rates[i].time, fUp[i]);
            ObjectSetInteger(0, nm, OBJPROP_ARROWCODE, 217);
            ObjectSetInteger(0, nm, OBJPROP_ANCHOR, ANCHOR_BOTTOM);
            ObjectSetInteger(0, nm, OBJPROP_COLOR, ClrFracUp);
            ObjectSetInteger(0, nm, OBJPROP_WIDTH, 1);
            ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
            ObjectSetInteger(0, nm, OBJPROP_HIDDEN, true);
         }
         if(fDn[i] != EMPTY_VALUE)
         {
            string nm = OBJ_VIS_PREFIX + "FD_" + IntegerToString(i);
            ObjectCreate(0, nm, OBJ_ARROW, 0, rates[i].time, fDn[i]);
            ObjectSetInteger(0, nm, OBJPROP_ARROWCODE, 218);
            ObjectSetInteger(0, nm, OBJPROP_ANCHOR, ANCHOR_TOP);
            ObjectSetInteger(0, nm, OBJPROP_COLOR, ClrFracDn);
            ObjectSetInteger(0, nm, OBJPROP_WIDTH, 1);
            ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
            ObjectSetInteger(0, nm, OBJPROP_HIDDEN, true);
         }
      }
   }

   for(int m = maxBar; m >= 1; m--)
   {
      bool isBullMid = (rates[m + 1].close > rates[m + 1].open);
      bool isBearMid = (rates[m + 1].close < rates[m + 1].open);

      int dir = 0;
      double fvgTop = 0, fvgBot = 0, fvgH = 0;

      if(isBullMid && rates[m].low > rates[m + 2].high &&
         ((rates[m].low - rates[m + 2].high) / pt) >= InpMinGapPoints)
      {
         dir = 1; fvgBot = rates[m + 2].high; fvgTop = rates[m].low; fvgH = fvgTop - fvgBot;
      }
      else if(isBearMid && rates[m].high < rates[m + 2].low &&
              ((rates[m + 2].low - rates[m].high) / pt) >= InpMinGapPoints)
      {
         dir = -1; fvgBot = rates[m].high; fvgTop = rates[m + 2].low; fvgH = fvgTop - fvgBot;
      }

      if(dir == 0) continue;

      if(DrawAllFVGs)
      {
         string fNm = OBJ_VIS_PREFIX + "FVG_" + IntegerToString(m);
         ObjectCreate(0, fNm, OBJ_RECTANGLE, 0, rates[m + 2].time, fvgTop, rates[m].time, fvgBot);
         ObjectSetInteger(0, fNm, OBJPROP_COLOR, (dir == 1) ? ClrFvgBull : ClrFvgBear);
         ObjectSetInteger(0, fNm, OBJPROP_BACK, true);
         ObjectSetInteger(0, fNm, OBJPROP_FILL, true);
         ObjectSetInteger(0, fNm, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, fNm, OBJPROP_HIDDEN, true);
      }

      if(!DrawValidZones || !hasTrendData || idx < 0) continue;

      bool trendOK = true;
      double refVal = 0.0;
      if(EmaFilterMode == EMA_SEMAFOR_3)
      {
         trendOK = (dir == 1) ? (e50[m] > e72[m] && e72[m] > e100[m]) : (e50[m] < e72[m] && e72[m] < e100[m]);
         refVal  = e100[m];
      }
      else if(EmaFilterMode == EMA_SINGLE_PRICE)
      {
         trendOK = (dir == 1) ? (rates[m].close > eSingle[m]) : (rates[m].close < eSingle[m]);
         refVal  = eSingle[m];
      }
      else if(EmaFilterMode == EMA_VWAP)
      {
         trendOK = (dir == 1) ? (rates[m].close > vwapArr[m]) : (rates[m].close < vwapArr[m]);
         refVal  = vwapArr[m];
      }
      if(!trendOK) continue;

      int fracIdx = -1;
      if(dir == 1)
      {
         if(fDn[m + 2] != EMPTY_VALUE)                            fracIdx = m + 2;
         else if(InpAllowLeftCandle && fDn[m + 3] != EMPTY_VALUE) fracIdx = m + 3;
      }
      else
      {
         if(fUp[m + 2] != EMPTY_VALUE)                            fracIdx = m + 2;
         else if(InpAllowLeftCandle && fUp[m + 3] != EMPTY_VALUE) fracIdx = m + 3;
      }
      if(fracIdx < 0) continue;

      double fracPrice = (dir == 1) ? fDn[fracIdx] : fUp[fracIdx];
      if(!CheckFractalFilters(pairs[idx], fracIdx, fracPrice, fvgBot, fvgTop, rates, (dir == 1), refVal)) continue;

      double zTop = rates[fracIdx].high;
      double zBot = rates[fracIdx].low;
      if(!CheckZoneOverlap(zTop, zBot, fvgTop, fvgBot, fvgH)) continue;

      double brkLine = (dir == 1) ? zTop : zBot;
      datetime brkTime = rates[fracIdx].time;

      if(BreakoutMode == BRK_OPPOSITE_FRACTAL)
      {
         brkLine = 0.0;
         int maxS = MathMin(copyCnt - 1, fracIdx + 60);
         for(int s = fracIdx + 1; s <= maxS; s++)
         {
            double fv = (dir == 1) ? fUp[s] : fDn[s];
            if(fv != EMPTY_VALUE) { brkLine = fv; brkTime = rates[s].time; break; }
         }
         if(brkLine <= 0.0) continue;
         if(dir == 1 && brkLine <= zTop) continue;
         if(dir == -1 && brkLine >= zBot) continue;
      }

      datetime zEnd     = rates[m].time + (datetime)(actZoneDuration * tfSec);
      datetime zDrawEnd = (zEnd > rates[0].time) ? rates[0].time : zEnd;

      string zNm = OBJ_VIS_PREFIX + "ZON_" + IntegerToString(m);
      ObjectCreate(0, zNm, OBJ_RECTANGLE, 0, rates[fracIdx].time, zTop, zDrawEnd, zBot);
      ObjectSetInteger(0, zNm, OBJPROP_COLOR, (dir == 1) ? ClrZoneBull : ClrZoneBear);
      ObjectSetInteger(0, zNm, OBJPROP_BACK, true);
      ObjectSetInteger(0, zNm, OBJPROP_FILL, true);
      ObjectSetInteger(0, zNm, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, zNm, OBJPROP_HIDDEN, true);

      if(BreakoutMode == BRK_OPPOSITE_FRACTAL)
      {
         string bNm = OBJ_VIS_PREFIX + "BRK_" + IntegerToString(m);
         ObjectCreate(0, bNm, OBJ_TREND, 0, brkTime, brkLine, zDrawEnd, brkLine);
         ObjectSetInteger(0, bNm, OBJPROP_COLOR, (dir == 1) ? clrDodgerBlue : clrTomato);
         ObjectSetInteger(0, bNm, OBJPROP_STYLE, STYLE_DASH);
         ObjectSetInteger(0, bNm, OBJPROP_WIDTH, 1);
         ObjectSetInteger(0, bNm, OBJPROP_RAY_RIGHT, false);
         ObjectSetInteger(0, bNm, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, bNm, OBJPROP_HIDDEN, true);
      }
   }

   if(idx < 0) IndicatorRelease(hFrac);

   visualsDrawn      = true;
   lastChartBarDrawn = rates[0].time;
   ChartRedraw(0);
}

//+------------------------------------------------------------------+
//|  5B. AUTOMATICKY SCREENSHOT PRI ZADANI LIMITKY                   |
//+------------------------------------------------------------------+
void CaptureTradeScreenshot(const SPairState &p, double entry1, double sl, double tp, double lot1,
                            double entry2 = 0.0, double lot2 = 0.0)
{
   if(!EnableScreenshots || MQLInfoInteger(MQL_TESTER)) return;

   long cid = ChartOpen(p.symbol, actTF);
   if(cid <= 0)
   {
      Print("FunnyV2 MP [", p.symbol, "]: Nelze otevrit docasny graf pro screenshot.");
      return;
   }

   ChartSetInteger(cid, CHART_MODE,              CHART_CANDLES);
   ChartSetInteger(cid, CHART_SHOW_GRID,         false);
   ChartSetInteger(cid, CHART_SHIFT,             true);
   ChartSetInteger(cid, CHART_AUTOSCROLL,        true);
   ChartSetInteger(cid, CHART_SCALE,             3);
   ChartSetInteger(cid, CHART_SHOW_TRADE_LEVELS, true);
   ChartSetInteger(cid, CHART_SHOW_OHLC,         true);
   ChartSetInteger(cid, CHART_SHOW_DATE_SCALE,   true);
   ChartSetInteger(cid, CHART_SHOW_PRICE_SCALE,  true);
   ChartSetInteger(cid, CHART_COLOR_BACKGROUND,  C'13,16,23');
   ChartSetInteger(cid, CHART_COLOR_FOREGROUND,  clrWhiteSmoke);

   if(p.hFractal != INVALID_HANDLE)
      ChartIndicatorAdd(cid, 0, p.hFractal);
   if(EmaFilterMode == EMA_SINGLE_PRICE && p.hEmaSingle != INVALID_HANDLE)
      ChartIndicatorAdd(cid, 0, p.hEmaSingle);
   else if(EmaFilterMode == EMA_SEMAFOR_3)
   {
      if(p.hEma100 != INVALID_HANDLE) ChartIndicatorAdd(cid, 0, p.hEma100);
      if(p.hEma72  != INVALID_HANDLE) ChartIndicatorAdd(cid, 0, p.hEma72);
      if(p.hEma50  != INVALID_HANDLE) ChartIndicatorAdd(cid, 0, p.hEma50);
   }

   // Vykresleni FVG mezery (modry / cerveny obdelnik)
   if(p.fvgStart > 0 && p.fvgEnd > 0 && p.fvgTop > p.fvgBot)
   {
      ObjectCreate(cid, "FV2SHOT_FVG", OBJ_RECTANGLE, 0, p.fvgStart, p.fvgTop, p.fvgEnd, p.fvgBot);
      ObjectSetInteger(cid, "FV2SHOT_FVG", OBJPROP_COLOR, (p.zoneDir == 1) ? ClrFvgBull : ClrFvgBear);
      ObjectSetInteger(cid, "FV2SHOT_FVG", OBJPROP_BACK, true);
      ObjectSetInteger(cid, "FV2SHOT_FVG", OBJPROP_FILL, true);
   }

   // Vykresleni FG zony a breakout linie
   datetime tNow   = iTime(p.symbol, actTF, 0);
   int      tfSec  = MathMax(60, PeriodSeconds(actTF));
   datetime zStart = (p.fracTime > 0) ? p.fracTime : (tNow - (datetime)(10 * tfSec));

   ObjectCreate(cid, "FV2SHOT_ZON", OBJ_RECTANGLE, 0, zStart, p.zoneTop, tNow, p.zoneBot);
   ObjectSetInteger(cid, "FV2SHOT_ZON", OBJPROP_COLOR, (p.zoneDir == 1) ? ClrZoneBull : ClrZoneBear);
   ObjectSetInteger(cid, "FV2SHOT_ZON", OBJPROP_BACK, true);
   ObjectSetInteger(cid, "FV2SHOT_ZON", OBJPROP_FILL, true);

   if(BreakoutMode == BRK_OPPOSITE_FRACTAL && p.brkLine > 0.0)
   {
      datetime bStart = (p.brkTime > 0) ? p.brkTime : zStart;
      ObjectCreate(cid, "FV2SHOT_BRK", OBJ_TREND, 0, bStart, p.brkLine, tNow, p.brkLine);
      ObjectSetInteger(cid, "FV2SHOT_BRK", OBJPROP_COLOR, (p.zoneDir == 1) ? clrDodgerBlue : clrTomato);
      ObjectSetInteger(cid, "FV2SHOT_BRK", OBJPROP_STYLE, STYLE_DASH);
      ObjectSetInteger(cid, "FV2SHOT_BRK", OBJPROP_WIDTH, 1);
      ObjectSetInteger(cid, "FV2SHOT_BRK", OBJPROP_RAY_RIGHT, false);
   }

   // Horizontalni linie Entry1 / (Entry2) / SL / TP
   ObjectCreate(cid, "FV2SHOT_ENT1", OBJ_HLINE, 0, 0, entry1);
   ObjectSetInteger(cid, "FV2SHOT_ENT1", OBJPROP_COLOR, clrLime);
   ObjectSetInteger(cid, "FV2SHOT_ENT1", OBJPROP_STYLE, STYLE_DASHDOT);

   if(entry2 > 0.0)
   {
      ObjectCreate(cid, "FV2SHOT_ENT2", OBJ_HLINE, 0, 0, entry2);
      ObjectSetInteger(cid, "FV2SHOT_ENT2", OBJPROP_COLOR, clrAqua);
      ObjectSetInteger(cid, "FV2SHOT_ENT2", OBJPROP_STYLE, STYLE_DASHDOT);
   }

   ObjectCreate(cid, "FV2SHOT_SL", OBJ_HLINE, 0, 0, sl);
   ObjectSetInteger(cid, "FV2SHOT_SL", OBJPROP_COLOR, clrTomato);
   ObjectSetInteger(cid, "FV2SHOT_SL", OBJPROP_STYLE, STYLE_DOT);

   ObjectCreate(cid, "FV2SHOT_TP", OBJ_HLINE, 0, 0, tp);
   ObjectSetInteger(cid, "FV2SHOT_TP", OBJPROP_COLOR, clrDeepSkyBlue);
   ObjectSetInteger(cid, "FV2SHOT_TP", OBJPROP_STYLE, STYLE_DOT);

   // Popisek vlevo nahore (pod 63 znaku, aby se neorezaval TP)
   string dirStr = (p.zoneDir == 1) ? "BUY" : "SELL";
   string info   = (entry2 > 0.0)
                   ? StringFormat("%s %s %s %.2f+%.2fl | SL:%s TP:%s",
                                  p.rawName, actTFStr, dirStr, lot1, lot2,
                                  DoubleToString(sl, p.digits),
                                  DoubleToString(tp, p.digits))
                   : StringFormat("%s %s %s %.2fl | E:%s SL:%s TP:%s",
                                  p.rawName, actTFStr, dirStr, lot1,
                                  DoubleToString(entry1, p.digits),
                                  DoubleToString(sl, p.digits),
                                  DoubleToString(tp, p.digits));

   ObjectCreate(cid, "FV2SHOT_LBL", OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(cid, "FV2SHOT_LBL", OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(cid, "FV2SHOT_LBL", OBJPROP_XDISTANCE, 12);
   ObjectSetInteger(cid, "FV2SHOT_LBL", OBJPROP_YDISTANCE, 24);
   ObjectSetString(cid,  "FV2SHOT_LBL", OBJPROP_FONT, "Consolas");
   ObjectSetInteger(cid, "FV2SHOT_LBL", OBJPROP_FONTSIZE, 10);
   ObjectSetInteger(cid, "FV2SHOT_LBL", OBJPROP_COLOR, clrGold);
   ObjectSetString(cid,  "FV2SHOT_LBL", OBJPROP_TEXT, info);

   ChartRedraw(cid);
   Sleep(MathMax(100, ScreenshotDelayMs));

   string ts = TimeToString(TimeTradeServer(), TIME_DATE | TIME_MINUTES);
   StringReplace(ts, ".", "-");
   StringReplace(ts, " ", "_");
   StringReplace(ts, ":", "-");

   string folder = ScreenshotFolder;
   StringTrimLeft(folder); StringTrimRight(folder);
   string relPath = (folder != "")
                    ? (folder + "\\" + ts + "_" + p.rawName + "_" + actTFStr + "_" + dirStr + ".png")
                    : (ts + "_" + p.rawName + "_" + actTFStr + "_" + dirStr + ".png");

   int w = MathMax(640, ScreenshotWidth);
   int h = MathMax(480, ScreenshotHeight);

   if(ChartScreenShot(cid, relPath, w, h, ALIGN_RIGHT))
      Print("FunnyV2 MP [", p.symbol, "]: Screenshot ulozen -> MQL5\\Files\\", relPath);
   else
      Print("FunnyV2 MP [", p.symbol, "]: Chyba ukladani screenshotu (", GetLastError(), ")");

   ChartClose(cid);
}

//+------------------------------------------------------------------+
//|  5C. CSV AUDIT EXPORT (SKENER + ZIVE LIMITKY PRO PAROVANI 1:1)   |
//+------------------------------------------------------------------+
string MakePairKey(string rawSym, datetime setupTime)
{
   return rawSym + "_" + TimeToString(setupTime, TIME_DATE | TIME_MINUTES);
}

void InitScannerCSV()
{
   if(!ExportTradeCSV || !ScanHistoryOnInit || MQLInfoInteger(MQL_TESTER)) return;
   string fname = "FunnyV2_Scanner_" + actTFStr + ".csv";
   int fh = FileOpen(fname, FILE_WRITE | FILE_CSV | FILE_ANSI, ';');
   if(fh != INVALID_HANDLE)
   {
      FileWrite(fh, "PairKey", "Symbol", "SetupTime", "ZoneTime", "Dir", "SpreadPts",
                "Entry1", "Entry2", "SL", "TP",
                "Filled1", "Filled2", "CloseTime", "Leg1R", "Leg2R", "TotalR", "Result");
      FileClose(fh);
   }
}

void LogLiveOrderCSV(const SPairState &p, string modeS, string dirS,
                     ulong ticket1, ulong ticket2, double riskMoney,
                     double entry1, double entry2, double sl, double tp,
                     double lot1, double lot2, double spread)
{
   if(!ExportTradeCSV || MQLInfoInteger(MQL_TESTER)) return;
   string fname = "FunnyV2_LiveOrders_" + actTFStr + ".csv";
   int fh = FileOpen(fname, FILE_READ | FILE_WRITE | FILE_CSV | FILE_ANSI, ';');
   if(fh == INVALID_HANDLE) return;

   if(FileSize(fh) == 0)
      FileWrite(fh, "PairKey", "Mode", "OrderTime", "Symbol", "SetupTime", "ZoneTime",
                "Dir", "RiskMoney", "SpreadPts",
                "Ticket1", "Ticket2", "Lot1", "Lot2", "Entry1", "Entry2", "SL", "TP");
   else
      FileSeek(fh, 0, SEEK_END);

   FileWrite(fh,
             MakePairKey(p.rawName, p.fvgEnd),
             modeS,
             TimeToString(TimeTradeServer(), TIME_DATE | TIME_MINUTES),
             p.rawName,
             TimeToString(p.fvgEnd, TIME_DATE | TIME_MINUTES),
             TimeToString(p.fracTime, TIME_DATE | TIME_MINUTES),
             dirS,
             DoubleToString(riskMoney, 2),
             DoubleToString(spread / p.point, 1),
             IntegerToString((long)ticket1),
             IntegerToString((long)ticket2),
             DoubleToString(lot1, 2),
             DoubleToString(lot2, 2),
             DoubleToString(entry1, p.digits),
             (entry2 > 0.0 ? DoubleToString(entry2, p.digits) : ""),
             DoubleToString(sl, p.digits),
             DoubleToString(tp, p.digits));
   FileClose(fh);
}

//+------------------------------------------------------------------+
//|  6. ZIVA DETEKCE SETUPU (na zvolenem StrategyTF)                 |
//+------------------------------------------------------------------+
void UpdateLiveEmaTrend(SPairState &p)
{
   if(EmaFilterMode == EMA_OFF) { p.liveEmaTrend = 0; return; }

   if(EmaFilterMode == EMA_SINGLE_PRICE)
   {
      double c1 = iClose(p.symbol, actTF, 1);
      double eS = GetIndVal(p.hEmaSingle, 0, 1);
      if(eS <= 0)        p.liveEmaTrend = 0;
      else if(c1 > eS)   p.liveEmaTrend = 1;
      else if(c1 < eS)   p.liveEmaTrend = -1;
      else               p.liveEmaTrend = 0;
      return;
   }

   if(EmaFilterMode == EMA_VWAP)
   {
      double c1 = iClose(p.symbol, actTF, 1);
      double vw = GetLiveVwapValue(p.symbol, 1);
      if(vw <= 0)        p.liveEmaTrend = 0;
      else if(c1 > vw)   p.liveEmaTrend = 1;
      else if(c1 < vw)   p.liveEmaTrend = -1;
      else               p.liveEmaTrend = 0;
      return;
   }

   double e100 = GetIndVal(p.hEma100, 0, 1);
   double e72  = GetIndVal(p.hEma72,  0, 1);
   double e50  = GetIndVal(p.hEma50,  0, 1);
   if(e50 > e72 && e72 > e100)      p.liveEmaTrend =  1;
   else if(e50 < e72 && e72 < e100) p.liveEmaTrend = -1;
   else                             p.liveEmaTrend =  0;
}

void ScanLiveSetupForPair(SPairState &p)
{
   MqlRates rates[];
   ArraySetAsSeries(rates, true);
   if(CopyRates(p.symbol, actTF, 0, 10, rates) < 6) return;

   bool   emaBuyOK  = true;
   bool   emaSellOK = true;
   double emaRefVal = 0.0;

   if(EmaFilterMode == EMA_SEMAFOR_3)
   {
      double e100 = GetIndVal(p.hEma100, 0, 1);
      double e72  = GetIndVal(p.hEma72,  0, 1);
      double e50  = GetIndVal(p.hEma50,  0, 1);
      if(e100 <= 0 || e72 <= 0 || e50 <= 0) return;
      emaBuyOK  = (e50 > e72 && e72 > e100);
      emaSellOK = (e50 < e72 && e72 < e100);
      emaRefVal = e100;
   }
   else if(EmaFilterMode == EMA_SINGLE_PRICE)
   {
      double eS = GetIndVal(p.hEmaSingle, 0, 1);
      if(eS <= 0) return;
      emaBuyOK  = (rates[1].close > eS);
      emaSellOK = (rates[1].close < eS);
      emaRefVal = eS;
   }
   else if(EmaFilterMode == EMA_VWAP)
   {
      double vw = GetLiveVwapValue(p.symbol, 1);
      if(vw <= 0) return;
      emaBuyOK  = (rates[1].close > vw);
      emaSellOK = (rates[1].close < vw);
      emaRefVal = vw;
   }

   double fUp[], fDn[];
   ArraySetAsSeries(fUp, true); ArraySetAsSeries(fDn, true);
   if(CopyBuffer(p.hFractal, 0, 0, 8, fUp) < 6 || CopyBuffer(p.hFractal, 1, 0, 8, fDn) < 6) return;

   bool isBullMid = (rates[2].close > rates[2].open);
   bool isBearMid = (rates[2].close < rates[2].open);

   int    dir = 0;
   double fvgTop = 0, fvgBot = 0, fvgH = 0;

   if(isBullMid && rates[1].low > rates[3].high &&
      ((rates[1].low - rates[3].high) / p.point) >= InpMinGapPoints && emaBuyOK)
   {
      dir = 1; fvgBot = rates[3].high; fvgTop = rates[1].low; fvgH = fvgTop - fvgBot;
   }
   else if(isBearMid && rates[1].high < rates[3].low &&
           ((rates[3].low - rates[1].high) / p.point) >= InpMinGapPoints && emaSellOK)
   {
      dir = -1; fvgBot = rates[1].high; fvgTop = rates[3].low; fvgH = fvgTop - fvgBot;
   }
   if(dir == 0) return;

   int fracIdx = -1;
   if(dir == 1)
   {
      if(fDn[3] != EMPTY_VALUE)                            fracIdx = 3;
      else if(InpAllowLeftCandle && fDn[4] != EMPTY_VALUE) fracIdx = 4;
   }
   else
   {
      if(fUp[3] != EMPTY_VALUE)                            fracIdx = 3;
      else if(InpAllowLeftCandle && fUp[4] != EMPTY_VALUE) fracIdx = 4;
   }
   if(fracIdx < 0) return;

   double fracPrice = (dir == 1) ? fDn[fracIdx] : fUp[fracIdx];
   if(!CheckFractalFilters(p, fracIdx, fracPrice, fvgBot, fvgTop, rates, (dir == 1), emaRefVal)) return;

   double zTop = rates[fracIdx].high;
   double zBot = rates[fracIdx].low;
   if(!CheckZoneOverlap(zTop, zBot, fvgTop, fvgBot, fvgH)) return;

   double   brkLine = (dir == 1) ? zTop : zBot;
   datetime brkTime = rates[fracIdx].time;
   bool     brkNow  = true;

   if(BreakoutMode == BRK_OPPOSITE_FRACTAL)
   {
      brkLine = FindNearestOppositeFractalForPair(p, fracIdx + 1, (dir == 1), brkTime);
      if(brkLine <= 0.0) return;
      if(dir == 1 && brkLine <= zTop) return;
      if(dir == -1 && brkLine >= zBot) return;
      brkNow = false;
   }

   p.zoneActive    = true;
   p.zoneDir       = dir;
   p.zoneTop       = zTop;
   p.zoneBot       = zBot;
   p.fracExtremum  = fracPrice;
   p.brkLine       = brkLine;
   p.fracTime      = rates[fracIdx].time;
   p.brkTime       = brkTime;
   p.fvgTop        = fvgTop;
   p.fvgBot        = fvgBot;
   p.fvgStart      = rates[3].time;
   p.fvgEnd        = rates[1].time;
   p.brkOccurred   = brkNow;
   p.orderPlaced   = false;
   p.gridFilledAny = false;
   p.zoneExpiry    = rates[0].time + (datetime)(actZoneDuration * PeriodSeconds(actTF));

   lastGlobalStatus = StringFormat("%s %s FG (%s)", p.rawName, (dir == 1 ? "BUY" : "SELL"),
                                   (brkNow ? "LIM" : "BRK"));
}

void CheckBreakoutForPair(SPairState &p)
{
   double bid = SymbolInfoDouble(p.symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(p.symbol, SYMBOL_ASK);

   if((p.zoneDir == 1 && bid <= p.zoneTop) || (p.zoneDir == -1 && ask >= p.zoneBot))
   {
      ResetPairZone(p);
      return;
   }
   if((p.zoneDir == 1 && ask > p.brkLine) || (p.zoneDir == -1 && bid < p.brkLine))
      p.brkOccurred = true;
}

void PlaceLimitOrderForPair(SPairState &p)
{
   double ask    = SymbolInfoDouble(p.symbol, SYMBOL_ASK);
   double bid    = SymbolInfoDouble(p.symbol, SYMBOL_BID);
   double spread = ask - bid;
   if((spread / p.pipValue) > MaxSpreadPips) { ResetPairZone(p); return; }

   double addSpr = InpAddSpreadToEntry ? spread : 0.0;
   double entry1 = 0, sl = 0, tp = 0;

   if(p.zoneDir == 1)
   {
      entry1 = NormalizeDouble(p.zoneTop + addSpr + InpEntryOffsetPoints * p.point, p.digits);
      sl     = NormalizeDouble(p.fracExtremum - InpSLOffsetPoints * p.point, p.digits);
      tp     = NormalizeDouble(entry1 + (entry1 - sl) * InpRewardToRisk, p.digits);
   }
   else
   {
      entry1 = NormalizeDouble(p.zoneBot - addSpr - InpEntryOffsetPoints * p.point, p.digits);
      sl     = NormalizeDouble(p.fracExtremum + InpSLOffsetPoints * p.point, p.digits);
      tp     = NormalizeDouble(entry1 - (sl - entry1) * InpRewardToRisk, p.digits);
   }

   double slDist1   = MathAbs(entry1 - sl);
   double stopLevel = (double)SymbolInfoInteger(p.symbol, SYMBOL_TRADE_STOPS_LEVEL) * p.point;
   if(slDist1 <= p.point) { ResetPairZone(p); return; }
   if(p.zoneDir == 1  && (entry1 <= sl || tp <= entry1 || (ask - entry1) <= stopLevel)) { ResetPairZone(p); return; }
   if(p.zoneDir == -1 && (entry1 >= sl || tp >= entry1 || (entry1 - bid) <= stopLevel)) { ResetPairZone(p); return; }

   // Vypocet 2. vstupu pro Split-Entry Grid uvnitr FG zony
   bool   useGrid = InpEnableSplitGrid;
   double entry2  = 0.0;
   double slDist2 = 0.0;

   if(useGrid)
   {
      double zH = MathAbs(p.zoneTop - p.zoneBot);
      if(p.zoneDir == 1)
         entry2 = NormalizeDouble(p.zoneTop - zH * (InpGrid2DepthPct / 100.0) + addSpr + InpEntryOffsetPoints * p.point, p.digits);
      else
         entry2 = NormalizeDouble(p.zoneBot + zH * (InpGrid2DepthPct / 100.0) - addSpr - InpEntryOffsetPoints * p.point, p.digits);

      slDist2 = MathAbs(entry2 - sl);
      bool e2Valid = (slDist2 > 2.0 * p.point);
      if(p.zoneDir == 1)
         e2Valid = e2Valid && (entry2 < entry1 - p.point) && (entry2 > sl + p.point) && ((ask - entry2) > stopLevel);
      else
         e2Valid = e2Valid && (entry2 > entry1 + p.point) && (entry2 < sl - p.point) && ((entry2 - bid) > stopLevel);

      if(!e2Valid)
      {
         useGrid = false;
         entry2  = 0.0;
      }
   }

   string dirS = (p.zoneDir == 1) ? "BUY" : "SELL";
   double baseRiskMoney = (InpRiskPercent > 0.0)
                          ? (AccountInfoDouble(ACCOUNT_BALANCE) * (InpRiskPercent / 100.0))
                          : InpRiskMoney;

   if(!AutoTrade)
   {
      p.orderPlaced = true;
      lastGlobalStatus = StringFormat("%s %s %s (ALRT)", p.rawName, dirS, useGrid ? "GRD" : "LIM");
      LogLiveOrderCSV(p, "ALRT", dirS, 0, 0, baseRiskMoney, entry1, entry2, sl, tp, 0.0, 0.0, spread);
      CaptureTradeScreenshot(p, entry1, sl, tp, 0.0, entry2, 0.0);
      return;
   }

   if(InpOneTradePerPair && ShareRiskAcrossTFs && CountAnyManagedPositionsAndOrdersOnSymbol(p.symbol) > 0)
   { ResetPairZone(p); return; }
   if(ShareRiskAcrossTFs && !AcquireSymbolLock(p.symbol))
   { ResetPairZone(p); return; }

   if(CountUniqueManagedSymbols() >= MaxSimultaneousTrades) { ResetPairZone(p); return; }
   if(IsCurrencyCapReached(p.symbol)) { ResetPairZone(p); return; }

   trade.SetExpertMagicNumber(p.magic);

   if(!useGrid)
   {
      double lot = CalculateLotSize(p.symbol, slDist1, 1.0);
      string cmt = "FV2MP_" + actTFStr + "_" + dirS;
      bool   ok  = (p.zoneDir == 1)
                   ? trade.BuyLimit(lot, entry1, p.symbol, sl, tp, ORDER_TIME_SPECIFIED, p.zoneExpiry, cmt)
                   : trade.SellLimit(lot, entry1, p.symbol, sl, tp, ORDER_TIME_SPECIFIED, p.zoneExpiry, cmt);
      ulong  tk1 = ok ? trade.ResultOrder() : 0;

      if(ok)
      {
         p.orderPlaced = true;
         lastGlobalStatus = StringFormat("%s %s %.2fl", p.rawName, dirS, lot);
         LogLiveOrderCSV(p, "AUTO", dirS, tk1, 0, baseRiskMoney, entry1, 0.0, sl, tp, lot, 0.0, spread);
         CaptureTradeScreenshot(p, entry1, sl, tp, lot);
      }
      else
      {
         Print("FunnyV2 MP [", p.symbol, "]: Chyba Limit prikazu: ", trade.ResultRetcode());
         ResetPairZone(p);
      }
      return;
   }

   // Split-Entry Grid: 2 limitky v ramci 100 % puvodniho rizika
   double r1   = InpGrid1RiskSharePct / 100.0;
   double r2   = 1.0 - r1;
   double lot1 = CalculateLotSize(p.symbol, slDist1, r1);
   double lot2 = CalculateLotSize(p.symbol, slDist2, r2);

   string cmt1 = "FV2MP_" + actTFStr + "_" + dirS + "_G1";
   string cmt2 = "FV2MP_" + actTFStr + "_" + dirS + "_G2";

   bool  ok1 = (p.zoneDir == 1)
               ? trade.BuyLimit(lot1, entry1, p.symbol, sl, tp, ORDER_TIME_SPECIFIED, p.zoneExpiry, cmt1)
               : trade.SellLimit(lot1, entry1, p.symbol, sl, tp, ORDER_TIME_SPECIFIED, p.zoneExpiry, cmt1);
   ulong tk1 = ok1 ? trade.ResultOrder() : 0;

   bool  ok2 = (p.zoneDir == 1)
               ? trade.BuyLimit(lot2, entry2, p.symbol, sl, tp, ORDER_TIME_SPECIFIED, p.zoneExpiry, cmt2)
               : trade.SellLimit(lot2, entry2, p.symbol, sl, tp, ORDER_TIME_SPECIFIED, p.zoneExpiry, cmt2);
   ulong tk2 = ok2 ? trade.ResultOrder() : 0;

   if(ok1 || ok2)
   {
      p.orderPlaced = true;
      lastGlobalStatus = StringFormat("%s %s %.2f+%.2fl", p.rawName, dirS, (ok1 ? lot1 : 0.0), (ok2 ? lot2 : 0.0));
      LogLiveOrderCSV(p, "AUTO", dirS, tk1, tk2, baseRiskMoney,
                      entry1, (ok2 ? entry2 : 0.0), sl, tp,
                      (ok1 ? lot1 : 0.0), (ok2 ? lot2 : 0.0), spread);
      CaptureTradeScreenshot(p, entry1, sl, tp, (ok1 ? lot1 : 0.0), (ok2 ? entry2 : 0.0), (ok2 ? lot2 : 0.0));
   }
   else
   {
      Print("FunnyV2 MP [", p.symbol, "]: Chyba Split-Grid prikazu: ", trade.ResultRetcode());
      ResetPairZone(p);
   }
}

//+------------------------------------------------------------------+
//|  7. RYCHLY MULTI-PAIR HISTORICKY SKENER (VCETNE SPLIT-GRIDU)     |
//+------------------------------------------------------------------+
void UpdateStatDateBounds()
{
   datetime fromArr[];
   int cnt = 0;
   statDateFrom = 0;
   statDateTo   = 0;

   for(int i = 0; i < pairCount; i++)
   {
      if(!pairs[i].scanned || pairs[i].statFromTime <= 0) continue;
      ArrayResize(fromArr, cnt + 1);
      fromArr[cnt] = pairs[i].statFromTime;
      cnt++;
      if(pairs[i].statToTime > statDateTo)
         statDateTo = pairs[i].statToTime;
   }

   if(cnt <= 0) return;

   ArraySort(fromArr);
   statDateFrom = fromArr[cnt / 2];
}

bool ProcessPendingScans()
{
   if(!ScanHistoryOnInit || MQLInfoInteger(MQL_TESTER)) return false;

   bool anyScanned = false;
   int  doneCnt    = 0;

   for(int i = 0; i < pairCount; i++)
   {
      if(!pairs[i].valid)  { doneCnt++; continue; }
      if(pairs[i].scanned) { doneCnt++; continue; }

      if(IsPairDataReady(pairs[i]))
      {
         ScanHistoryForPair(pairs[i]);
         UpdateLiveEmaTrend(pairs[i]);
         pairs[i].scanned = true;
         anyScanned       = true;
         doneCnt++;
      }
   }

   if(anyScanned)
   {
      portMaxDDR = ComputeMaxDDFromTrades(portTrades);
      UpdateStatDateBounds();
   }

   if(doneCnt == pairCount && !allScannedLogged)
   {
      allScannedLogged = true;
      LogPortfolioSummary();
   }
   return anyScanned;
}

void ScanHistoryForPair(SPairState &p)
{
   ResetPairStats(p);

   int totalBars = iBars(p.symbol, actTF);
   int reqEma    = (EmaFilterMode == EMA_SEMAFOR_3) ? EmaRed : ((EmaFilterMode == EMA_SINGLE_PRICE) ? EmaSinglePeriod : 20);
   int minReq    = reqEma + 80;
   if(totalBars <= minReq) return;

   int barsToScan = MathMin(HistoryScanBars, totalBars - minReq);
   if(barsToScan < 50) return;

   int copyCnt = barsToScan + 75;

   MqlRates rates[];
   double fUp[], fDn[];
   ArraySetAsSeries(rates, true); ArraySetAsSeries(fUp, true); ArraySetAsSeries(fDn, true);

   if(CopyRates(p.symbol, actTF, 0, copyCnt, rates) < copyCnt ||
      CopyBuffer(p.hFractal, 0, 0, copyCnt, fUp) < copyCnt ||
      CopyBuffer(p.hFractal, 1, 0, copyCnt, fDn) < copyCnt)
      return;

   double e100[], e72[], e50[], eSingle[], vwapArr[];
   if(EmaFilterMode == EMA_SEMAFOR_3)
   {
      ArraySetAsSeries(e100, true); ArraySetAsSeries(e72, true); ArraySetAsSeries(e50, true);
      if(CopyBuffer(p.hEma100, 0, 0, copyCnt, e100) < copyCnt ||
         CopyBuffer(p.hEma72,  0, 0, copyCnt, e72)  < copyCnt ||
         CopyBuffer(p.hEma50,  0, 0, copyCnt, e50)  < copyCnt)
         return;
   }
   else if(EmaFilterMode == EMA_SINGLE_PRICE)
   {
      ArraySetAsSeries(eSingle, true);
      if(CopyBuffer(p.hEmaSingle, 0, 0, copyCnt, eSingle) < copyCnt)
         return;
   }
   else if(EmaFilterMode == EMA_VWAP)
   {
      ComputeVwapSeries(rates, copyCnt, vwapArr);
   }

   p.statBars     = barsToScan;
   p.statFromTime = rates[barsToScan].time;
   p.statToTime   = rates[1].time;

   SHistTrade pairTrades[];
   ArrayResize(pairTrades, 0);

   double curSpread = InpAddSpreadToEntry ? (SymbolInfoDouble(p.symbol, SYMBOL_ASK) - SymbolInfoDouble(p.symbol, SYMBOL_BID)) : 0.0;
   int busyUntilBar = barsToScan + 1;

   int csvHandle = INVALID_HANDLE;
   if(ExportTradeCSV && !MQLInfoInteger(MQL_TESTER))
   {
      csvHandle = FileOpen("FunnyV2_Scanner_" + actTFStr + ".csv", FILE_READ | FILE_WRITE | FILE_CSV | FILE_ANSI, ';');
      if(csvHandle != INVALID_HANDLE)
         FileSeek(csvHandle, 0, SEEK_END);
   }

   for(int m = barsToScan; m >= 2; m--)
   {
      if(m > busyUntilBar) continue;

      bool isBullMid = (rates[m + 1].close > rates[m + 1].open);
      bool isBearMid = (rates[m + 1].close < rates[m + 1].open);

      bool   emaBuyOK  = true;
      bool   emaSellOK = true;
      double emaRefVal = 0.0;

      if(EmaFilterMode == EMA_SEMAFOR_3)
      {
         emaBuyOK  = (e50[m] > e72[m] && e72[m] > e100[m]);
         emaSellOK = (e50[m] < e72[m] && e72[m] < e100[m]);
         emaRefVal = e100[m];
      }
      else if(EmaFilterMode == EMA_SINGLE_PRICE)
      {
         emaBuyOK  = (rates[m].close > eSingle[m]);
         emaSellOK = (rates[m].close < eSingle[m]);
         emaRefVal = eSingle[m];
      }
      else if(EmaFilterMode == EMA_VWAP)
      {
         emaBuyOK  = (rates[m].close > vwapArr[m]);
         emaSellOK = (rates[m].close < vwapArr[m]);
         emaRefVal = vwapArr[m];
      }

      int dir = 0;
      double fvgTop = 0, fvgBot = 0, fvgH = 0;

      if(isBullMid && rates[m].low > rates[m + 2].high &&
         ((rates[m].low - rates[m + 2].high) / p.point) >= InpMinGapPoints && emaBuyOK)
      {
         dir = 1; fvgBot = rates[m + 2].high; fvgTop = rates[m].low; fvgH = fvgTop - fvgBot;
      }
      else if(isBearMid && rates[m].high < rates[m + 2].low &&
              ((rates[m + 2].low - rates[m].high) / p.point) >= InpMinGapPoints && emaSellOK)
      {
         dir = -1; fvgBot = rates[m].high; fvgTop = rates[m + 2].low; fvgH = fvgTop - fvgBot;
      }
      if(dir == 0) continue;

      int fracIdx = -1;
      if(dir == 1)
      {
         if(fDn[m + 2] != EMPTY_VALUE)                            fracIdx = m + 2;
         else if(InpAllowLeftCandle && fDn[m + 3] != EMPTY_VALUE) fracIdx = m + 3;
      }
      else
      {
         if(fUp[m + 2] != EMPTY_VALUE)                            fracIdx = m + 2;
         else if(InpAllowLeftCandle && fUp[m + 3] != EMPTY_VALUE) fracIdx = m + 3;
      }
      if(fracIdx < 0) continue;

      double fracPrice = (dir == 1) ? fDn[fracIdx] : fUp[fracIdx];
      if(!CheckFractalFilters(p, fracIdx, fracPrice, fvgBot, fvgTop, rates, (dir == 1), emaRefVal)) continue;

      double zTop = rates[fracIdx].high;
      double zBot = rates[fracIdx].low;
      if(!CheckZoneOverlap(zTop, zBot, fvgTop, fvgBot, fvgH)) continue;

      double brkLine = (dir == 1) ? zTop : zBot;
      bool   brkDone = true;

      if(BreakoutMode == BRK_OPPOSITE_FRACTAL)
      {
         brkLine = 0.0;
         int maxS = MathMin(copyCnt - 1, fracIdx + 60);
         for(int s = fracIdx + 1; s <= maxS; s++)
         {
            double fv = (dir == 1) ? fUp[s] : fDn[s];
            if(fv != EMPTY_VALUE) { brkLine = fv; break; }
         }
         if(brkLine <= 0.0) continue;
         if(dir == 1 && brkLine <= zTop) continue;
         if(dir == -1 && brkLine >= zBot) continue;
         brkDone = false;
      }

      p.statSetups++;

      double entry1  = (dir == 1) ? NormalizeDouble(zTop + curSpread + InpEntryOffsetPoints * p.point, p.digits)
                                  : NormalizeDouble(zBot - curSpread - InpEntryOffsetPoints * p.point, p.digits);
      double sl      = (dir == 1) ? NormalizeDouble(fracPrice - InpSLOffsetPoints * p.point, p.digits)
                                  : NormalizeDouble(fracPrice + InpSLOffsetPoints * p.point, p.digits);
      double slDist1 = MathAbs(entry1 - sl);
      if(slDist1 <= p.point) continue;

      double tp      = (dir == 1) ? NormalizeDouble(entry1 + slDist1 * InpRewardToRisk, p.digits)
                                  : NormalizeDouble(entry1 - slDist1 * InpRewardToRisk, p.digits);

      bool   useGrid = InpEnableSplitGrid;
      double entry2  = 0.0;
      double slDist2 = 0.0;
      if(useGrid)
      {
         double zH = MathAbs(zTop - zBot);
         entry2  = (dir == 1) ? NormalizeDouble(zTop - zH * (InpGrid2DepthPct / 100.0) + curSpread + InpEntryOffsetPoints * p.point, p.digits)
                              : NormalizeDouble(zBot + zH * (InpGrid2DepthPct / 100.0) - curSpread - InpEntryOffsetPoints * p.point, p.digits);
         slDist2 = MathAbs(entry2 - sl);
         bool e2OK = (slDist2 > 2.0 * p.point) &&
                     ((dir == 1 && entry2 < entry1 - p.point && entry2 > sl + p.point) ||
                      (dir == -1 && entry2 > entry1 + p.point && entry2 < sl - p.point));
         if(!e2OK) useGrid = false;
      }

      double r1 = useGrid ? (InpGrid1RiskSharePct / 100.0) : 1.0;
      double r2 = useGrid ? (1.0 - r1) : 0.0;

      double beTrig1 = (dir == 1) ? (entry1 + slDist1 * InpBETriggerR) : (entry1 - slDist1 * InpBETriggerR);
      double beSL1   = (dir == 1) ? (entry1 + InpBEOffsetPoints * p.point) : (entry1 - InpBEOffsetPoints * p.point);
      double beTrig2 = useGrid ? ((dir == 1) ? (entry2 + slDist2 * InpBETriggerR) : (entry2 - slDist2 * InpBETriggerR)) : 0.0;
      double beSL2   = useGrid ? ((dir == 1) ? (entry2 + InpBEOffsetPoints * p.point) : (entry2 - InpBEOffsetPoints * p.point)) : 0.0;

      bool     canFill1     = true;
      bool     canFill2     = useGrid;
      bool     filled1      = false;
      bool     filled2      = false;
      bool     closed1      = false;
      bool     closed2      = false;
      bool     beActive1    = false;
      bool     beActive2    = false;
      double   actSL1       = sl;
      double   actSL2       = sl;
      double   leg1R        = 0.0;
      double   leg2R        = 0.0;
      bool     orderWasLive = false;
      int      endBar       = m - 1;
      datetime closeT       = 0;

      for(int k = m - 1; k >= 1; k--)
      {
         endBar = k;
         MqlDateTime dtk;
         TimeToStruct(rates[k].time, dtk);
         bool inOrderWinK = (dtk.hour >= OrderStartHour && dtk.hour < CancelHour);

         if((m - k) >= actZoneDuration)
         {
            canFill1 = false;
            canFill2 = false;
         }

         if(orderWasLive && !inOrderWinK)
         {
            canFill1 = false;
            canFill2 = false;
         }

         if(!brkDone)
         {
            if(!canFill1) break;
            if((dir == 1 && rates[k].low <= zTop) || (dir == -1 && rates[k].high >= zBot)) { canFill1 = false; canFill2 = false; break; }
            if((dir == 1 && rates[k].high > brkLine) || (dir == -1 && rates[k].low < brkLine)) brkDone = true;
            continue;
         }

         if(!orderWasLive && !inOrderWinK)
         {
            if(!canFill1) break;
            if((dir == 1 && rates[k].low <= zTop) || (dir == -1 && rates[k].high >= zBot)) { canFill1 = false; canFill2 = false; break; }
            continue;
         }

         if(inOrderWinK && (canFill1 || canFill2))
            orderWasLive = true;

         bool justFilled1 = false;
         if(canFill1 && !filled1 && inOrderWinK)
         {
            if((dir == 1 && rates[k].low <= entry1) || (dir == -1 && rates[k].high >= entry1))
            {
               filled1     = true;
               canFill1    = false;
               justFilled1 = true;
               if((dir == 1 && rates[k].low <= actSL1) || (dir == -1 && rates[k].high >= actSL1))
               {
                  closed1 = true; leg1R = -r1; closeT = rates[k].time;
                  if(InpCancelGrid2OnClose) canFill2 = false;
               }
            }
         }

         bool justFilled2 = false;
         if(canFill2 && !filled2 && inOrderWinK)
         {
            if((dir == 1 && rates[k].low <= entry2) || (dir == -1 && rates[k].high >= entry2))
            {
               filled2     = true;
               canFill2    = false;
               justFilled2 = true;
               if((dir == 1 && rates[k].low <= actSL2) || (dir == -1 && rates[k].high >= actSL2))
               {
                  closed2 = true; leg2R = -r2; closeT = rates[k].time;
               }
            }
         }

         if(filled1 && !closed1 && !justFilled1)
         {
            if(dir == 1)
            {
               if(rates[k].low <= actSL1) { closed1 = true; leg1R = beActive1 ? 0.0 : -r1; closeT = rates[k].time; }
               else if(rates[k].high >= tp) { closed1 = true; leg1R = r1 * (MathAbs(tp - entry1) / slDist1); closeT = rates[k].time; }
               else if(InpEnableAutoBE && !beActive1 && rates[k].high >= beTrig1) { beActive1 = true; actSL1 = beSL1; }
            }
            else
            {
               if(rates[k].high >= actSL1) { closed1 = true; leg1R = beActive1 ? 0.0 : -r1; closeT = rates[k].time; }
               else if(rates[k].low <= tp) { closed1 = true; leg1R = r1 * (MathAbs(tp - entry1) / slDist1); closeT = rates[k].time; }
               else if(InpEnableAutoBE && !beActive1 && rates[k].low <= beTrig1) { beActive1 = true; actSL1 = beSL1; }
            }
            if(closed1 && InpCancelGrid2OnClose && !filled2) canFill2 = false;
         }

         if(filled2 && !closed2 && !justFilled2)
         {
            if(dir == 1)
            {
               if(rates[k].low <= actSL2) { closed2 = true; leg2R = beActive2 ? 0.0 : -r2; closeT = rates[k].time; }
               else if(rates[k].high >= tp) { closed2 = true; leg2R = r2 * (MathAbs(tp - entry2) / slDist2); closeT = rates[k].time; }
               else if(InpEnableAutoBE && !beActive2 && rates[k].high >= beTrig2) { beActive2 = true; actSL2 = beSL2; }
            }
            else
            {
               if(rates[k].high >= actSL2) { closed2 = true; leg2R = beActive2 ? 0.0 : -r2; closeT = rates[k].time; }
               else if(rates[k].low <= tp) { closed2 = true; leg2R = r2 * (MathAbs(tp - entry2) / slDist2); closeT = rates[k].time; }
               else if(InpEnableAutoBE && !beActive2 && rates[k].low <= beTrig2) { beActive2 = true; actSL2 = beSL2; }
            }
         }

         bool leg1Done = (!canFill1 && (!filled1 || closed1));
         bool leg2Done = (!canFill2 && (!filled2 || closed2));
         if(leg1Done && leg2Done) break;
      }

      if(!filled1 && !filled2)
      {
         busyUntilBar = endBar - 1;
         continue;
      }

      if((filled1 && !closed1) || (filled2 && !closed2) || closeT == 0)
      {
         busyUntilBar = endBar - 1;
         continue;
      }

      double tradeR = leg1R + leg2R;
      p.statTotal++;
      if(tradeR > 0.0001)       { p.statWin++;  p.statGrossWinR  += tradeR; }
      else if(tradeR < -0.0001) { p.statLoss++; p.statGrossLossR += (-tradeR); }
      else                      { p.statBE++; }

      p.statNetR += tradeR;

      if(csvHandle != INVALID_HANDLE)
      {
         string res = (tradeR > 0.0001) ? "WIN" : ((tradeR < -0.0001) ? "LOSS" : "BE");
         FileWrite(csvHandle,
                   MakePairKey(p.rawName, rates[m].time),
                   p.rawName,
                   TimeToString(rates[m].time, TIME_DATE | TIME_MINUTES),
                   TimeToString(rates[fracIdx].time, TIME_DATE | TIME_MINUTES),
                   (dir == 1 ? "BUY" : "SELL"),
                   DoubleToString(curSpread / p.point, 1),
                   DoubleToString(entry1, p.digits),
                   (useGrid ? DoubleToString(entry2, p.digits) : ""),
                   DoubleToString(sl, p.digits),
                   DoubleToString(tp, p.digits),
                   (filled1 ? "1" : "0"),
                   (filled2 ? "1" : "0"),
                   TimeToString(closeT, TIME_DATE | TIME_MINUTES),
                   DoubleToString(leg1R, 3),
                   DoubleToString(leg2R, 3),
                   DoubleToString(tradeR, 3),
                   res);
      }

      int pn = ArraySize(pairTrades);
      ArrayResize(pairTrades, pn + 1, 256);
      pairTrades[pn].closeTime = closeT;
      pairTrades[pn].netR      = tradeR;

      int gn = ArraySize(portTrades);
      ArrayResize(portTrades, gn + 1, 1024);
      portTrades[gn].closeTime = closeT;
      portTrades[gn].netR      = tradeR;

      busyUntilBar = InpOneTradePerPair ? (endBar - 1) : (m - 1);
   }

   if(csvHandle != INVALID_HANDLE)
      FileClose(csvHandle);

   p.statMaxDDR = ComputeMaxDDFromTrades(pairTrades);
}

double ComputeMaxDDFromTrades(SHistTrade &arr[])
{
   int n = ArraySize(arr);
   if(n <= 0) return 0.0;

   for(int gap = n / 2; gap > 0; gap /= 2)
   {
      for(int i = gap; i < n; i++)
      {
         SHistTrade tmp = arr[i];
         int j = i;
         while(j >= gap && arr[j - gap].closeTime > tmp.closeTime)
         {
            arr[j] = arr[j - gap];
            j -= gap;
         }
         arr[j] = tmp;
      }
   }

   double eq = 0.0, peak = 0.0, maxDD = 0.0;
   for(int i = 0; i < n; i++)
   {
      eq += arr[i].netR;
      if(eq > peak) peak = eq;
      if(peak - eq > maxDD) maxDD = peak - eq;
   }
   return maxDD;
}

string GetEmaModeLabel()
{
   if(EmaFilterMode == EMA_SEMAFOR_3)    return StringFormat("%d/%d/%d", EmaGreen, EmaYellow, EmaRed);
   if(EmaFilterMode == EMA_SINGLE_PRICE) return StringFormat("EMA%d", EmaSinglePeriod);
   if(EmaFilterMode == EMA_VWAP)         return (VwapPeriod == VWAP_DAILY) ? "VWAP-D" : "VWAP-W";
   return "VYP";
}

void LogPortfolioSummary()
{
   int totTr = 0, totW = 0, totBE = 0, totL = 0;
   double totR = 0, totGW = 0, totGL = 0;
   for(int i = 0; i < pairCount; i++)
   {
      totTr += pairs[i].statTotal; totW += pairs[i].statWin;
      totBE += pairs[i].statBE;    totL += pairs[i].statLoss;
      totR  += pairs[i].statNetR;  totGW += pairs[i].statGrossWinR; totGL += pairs[i].statGrossLossR;
   }
   double wr = (totTr > 0) ? (100.0 * totW / totTr) : 0.0;
   double pf = (totGL > 0) ? (totGW / totGL) : (totGW > 0 ? 9.99 : 0.0);
   string grdS = InpEnableSplitGrid ? StringFormat("GRD %.0f/%.0f @%.0f%%", InpGrid1RiskSharePct, 100.0 - InpGrid1RiskSharePct, InpGrid2DepthPct) : "1-LIM";
   Print(StringFormat("=== FunnyV2 MP %s (%d paru | %s | %s | SL:%d | Filtr:%s | O:%02d-%02dh) | Obch:%d (W:%d, BE:%d, L:%d) | WR:%.1f%% | PF:%.2f | MaxDD:-%.1fR | ZISK:%+.1fR ===",
                      actTFStr, pairCount, (BreakoutMode == BRK_FRACTAL_WICK ? "WICK" : "FRAC"),
                      grdS, InpSLOffsetPoints, GetEmaModeLabel(), OrderStartHour, CancelHour,
                      totTr, totW, totBE, totL, wr, pf, portMaxDDR, totR));
}

//+------------------------------------------------------------------+
//|  8. FILTRY, BREAK-EVEN, KORELACE A DAILY LOSS                    |
//+------------------------------------------------------------------+
bool CheckFractalFilters(const SPairState &p, int idx, double fracPrice,
                         double fvgBot, double fvgTop, const MqlRates &rates[],
                         bool isBuyFrac, double emaRefVal)
{
   if(EmaFilterMode != EMA_OFF && InpRequireFracEMA && emaRefVal > 0.0)
   {
      if(isBuyFrac  && fracPrice <= emaRefVal) return false;
      if(!isBuyFrac && fracPrice >= emaRefVal) return false;
   }

   double bTop = MathMax(rates[idx].open, rates[idx].close);
   double bBot = MathMin(rates[idx].open, rates[idx].close);
   if(bBot >= fvgBot && bTop <= fvgTop) return false;

   if(InpUseReverseBar)
   {
      bool isFB = (rates[idx].close > rates[idx].open);
      bool isNB = (rates[idx - 1].close > rates[idx - 1].open);
      if(isFB == isNB) return false;
   }

   if(MathAbs(rates[idx].open - rates[idx].close) <= InpMaxDojiBodyPoints * p.point)
      return false;

   return true;
}

bool CheckZoneOverlap(double zTop, double zBot, double fvgTop, double fvgBot, double fvgH)
{
   double ov = MathMax(0.0, MathMin(fvgTop, zTop) - MathMax(fvgBot, zBot));
   return (ov <= fvgH * 0.5);
}

double FindNearestOppositeFractalForPair(const SPairState &p, int startIdx, bool isUpper, datetime &outTime)
{
   outTime = 0;
   double buf[];
   ArraySetAsSeries(buf, true);
   if(CopyBuffer(p.hFractal, (isUpper ? 0 : 1), 0, 60, buf) < 60) return 0.0;
   for(int i = startIdx; i < 60; i++)
   {
      if(buf[i] != EMPTY_VALUE)
      {
         outTime = iTime(p.symbol, actTF, i);
         return buf[i];
      }
   }
   return 0.0;
}

void ManageBreakEvenForPair(const SPairState &p)
{
   double stopLevel = (double)SymbolInfoInteger(p.symbol, SYMBOL_TRADE_STOPS_LEVEL) * p.point;
   double offset    = InpBEOffsetPoints * p.point;
   double bid       = SymbolInfoDouble(p.symbol, SYMBOL_BID);
   double ask       = SymbolInfoDouble(p.symbol, SYMBOL_ASK);

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != p.symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != p.magic) continue;

      double op = PositionGetDouble(POSITION_PRICE_OPEN);
      double sl = PositionGetDouble(POSITION_SL);
      double tp = PositionGetDouble(POSITION_TP);
      long   pt = PositionGetInteger(POSITION_TYPE);
      if(sl <= 0) continue;

      if(pt == POSITION_TYPE_BUY && sl < op - p.point * 0.5)
      {
         double risk = op - sl;
         double beP  = NormalizeDouble(op + offset, p.digits);
         if(bid >= op + risk * InpBETriggerR && (bid - beP) > stopLevel)
         { trade.SetExpertMagicNumber(p.magic); trade.PositionModify(ticket, beP, tp); }
      }
      else if(pt == POSITION_TYPE_SELL && sl > op + p.point * 0.5)
      {
         double risk = sl - op;
         double beP  = NormalizeDouble(op - offset, p.digits);
         if(ask <= op - risk * InpBETriggerR && (beP - ask) > stopLevel)
         { trade.SetExpertMagicNumber(p.magic); trade.PositionModify(ticket, beP, tp); }
      }
   }
}

double CalculateLotSize(string sym, double slDistance, double riskMult = 1.0)
{
   double baseRisk  = (InpRiskPercent > 0.0) ? (AccountInfoDouble(ACCOUNT_BALANCE) * (InpRiskPercent / 100.0)) : InpRiskMoney;
   double riskMoney = baseRisk * riskMult;
   double tv = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_VALUE_LOSS);
   if(tv <= 0) tv = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_VALUE);
   double ts = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_SIZE);
   double minL = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN), maxL = SymbolInfoDouble(sym, SYMBOL_VOLUME_MAX), stepL = SymbolInfoDouble(sym, SYMBOL_VOLUME_STEP);
   if(tv <= 0 || ts <= 0 || slDistance <= 0) return minL;

   double lots = riskMoney / ((slDistance / ts) * tv);
   lots = MathMax(minL, MathMin(maxL, MathFloor(lots / stepL) * stepL));
   int d = (int)MathRound(-MathLog10(stepL));
   return NormalizeDouble(lots, MathMax(0, d));
}

int CountPositionsForPair(const SPairState &p)
{
   int c = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
      if(PositionGetTicket(i) > 0 && PositionGetString(POSITION_SYMBOL) == p.symbol &&
         (ulong)PositionGetInteger(POSITION_MAGIC) == p.magic) c++;
   return c;
}

int CountAnyManagedPositionsOnSymbol(string sym)
{
   int c = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
      if(PositionGetTicket(i) > 0 && PositionGetString(POSITION_SYMBOL) == sym &&
         IsManagedMagic((ulong)PositionGetInteger(POSITION_MAGIC))) c++;
   return c;
}

int CountAnyManagedPositionsAndOrdersOnSymbol(string sym)
{
   int c = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
      if(PositionGetTicket(i) > 0 && PositionGetString(POSITION_SYMBOL) == sym &&
         IsManagedMagic((ulong)PositionGetInteger(POSITION_MAGIC))) c++;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
      if(OrderGetTicket(i) > 0 && OrderGetString(ORDER_SYMBOL) == sym &&
         IsManagedMagic((ulong)OrderGetInteger(ORDER_MAGIC))) c++;
   return c;
}

bool AcquireSymbolLock(string sym)
{
   string gv = "FV2MP_LOCK_" + sym;
   if(!GlobalVariableCheck(gv))
      GlobalVariableTemp(gv);

   double now = (double)TimeLocal();
   double cur = GlobalVariableGet(gv);
   if(cur > 0.0 && (now - cur) < 5.0)
      return false;

   return GlobalVariableSetOnCondition(gv, now, cur);
}

int CountPendingForPair(const SPairState &p)
{
   int c = 0;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
      if(OrderGetTicket(i) > 0 && OrderGetString(ORDER_SYMBOL) == p.symbol &&
         (ulong)OrderGetInteger(ORDER_MAGIC) == p.magic) c++;
   return c;
}

void CancelPendingForPair(const SPairState &p)
{
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong t = OrderGetTicket(i);
      if(t > 0 && OrderGetString(ORDER_SYMBOL) == p.symbol && (ulong)OrderGetInteger(ORDER_MAGIC) == p.magic)
      { trade.SetExpertMagicNumber(p.magic); trade.OrderDelete(t); }
   }
}

bool IsSymbolInList(const string &list[], int cnt, string sym)
{
   for(int i = 0; i < cnt; i++)
      if(list[i] == sym) return true;
   return false;
}

int GetUniqueManagedSymbols(string &syms[])
{
   ArrayResize(syms, 0);
   int cnt = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(PositionGetTicket(i) == 0) continue;
      if(!IsManagedMagic((ulong)PositionGetInteger(POSITION_MAGIC))) continue;
      string ps = PositionGetString(POSITION_SYMBOL);
      if(!IsSymbolInList(syms, cnt, ps)) { ArrayResize(syms, cnt + 1); syms[cnt++] = ps; }
   }
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      if(OrderGetTicket(i) == 0) continue;
      if(!IsManagedMagic((ulong)OrderGetInteger(ORDER_MAGIC))) continue;
      string ps = OrderGetString(ORDER_SYMBOL);
      if(!IsSymbolInList(syms, cnt, ps)) { ArrayResize(syms, cnt + 1); syms[cnt++] = ps; }
   }
   return cnt;
}

int CountUniqueManagedSymbols()
{
   string syms[];
   return GetUniqueManagedSymbols(syms);
}

bool IsCurrencyCapReached(string candSym)
{
   if(!EnableCurrencyCap || MaxTradesPerCurrency <= 0) return false;
   string bC = SymbolInfoString(candSym, SYMBOL_CURRENCY_BASE), qC = SymbolInfoString(candSym, SYMBOL_CURRENCY_PROFIT);
   if(bC == "" || qC == "") return false;

   string activeSyms[];
   int n = GetUniqueManagedSymbols(activeSyms);
   int bCnt = 0, qCnt = 0;

   for(int i = 0; i < n; i++)
   {
      string pb = SymbolInfoString(activeSyms[i], SYMBOL_CURRENCY_BASE);
      string pq = SymbolInfoString(activeSyms[i], SYMBOL_CURRENCY_PROFIT);
      if(pb == bC || pq == bC) bCnt++;
      if(pb == qC || pq == qC) qCnt++;
   }
   return (bCnt >= MaxTradesPerCurrency || qCnt >= MaxTradesPerCurrency);
}

void UpdateDailyReference()
{
   datetime td = iTime(_Symbol, PERIOD_D1, 0);
   if(td != currentDayStart && td > 0)
   {
      currentDayStart = td;
      dailyStartRef   = MathMax(AccountInfoDouble(ACCOUNT_BALANCE), AccountInfoDouble(ACCOUNT_EQUITY));
      dailyLossLocked = false;
   }
}

void CheckDailyLossLimit()
{
   UpdateDailyReference();
   if(dailyStartRef <= 0) return;
   double ddPct = (dailyStartRef - AccountInfoDouble(ACCOUNT_EQUITY)) / dailyStartRef * 100.0;
   if(ddPct >= MaxDailyLossPct && !dailyLossLocked)
   {
      dailyLossLocked = true;
      for(int i = 0; i < pairCount; i++) { CancelPendingForPair(pairs[i]); ResetPairZone(pairs[i]); }
      if(CloseAllOnDailyLoss)
      {
         for(int i = PositionsTotal() - 1; i >= 0; i--)
         {
            ulong t = PositionGetTicket(i);
            if(t == 0) continue;
            ulong m = (ulong)PositionGetInteger(POSITION_MAGIC);
            if(IsManagedMagic(m)) { trade.SetExpertMagicNumber(m); trade.PositionClose(t); }
         }
      }
      Print(StringFormat("FunnyV2 MP [%s]: MAX DAILY LOSS (%.2f%%)! Dnes zamceno.", actTFStr, ddPct));
   }
}

//+------------------------------------------------------------------+
//|  9. UI: FULLSCREEN DASHBOARD NEBO KOMPAKTNI PREPINAC PARU        |
//+------------------------------------------------------------------+
void CreateOrUpdateButton(string name, int x, int y, int w, int h, string text,
                          color bgClr, color txtClr, color borderClr, int fSize)
{
   if(ObjectFind(0, name) < 0)
   {
      ObjectCreate(0, name, OBJ_BUTTON, 0, 0, 0);
      ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetString(0,  name, OBJPROP_FONT, "Consolas");
      ObjectSetInteger(0, name, OBJPROP_BACK, false);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, name, OBJPROP_ZORDER, 5);
   }
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, name, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, name, OBJPROP_YSIZE, h);
   ObjectSetString(0,  name, OBJPROP_TEXT, text);
   ObjectSetInteger(0, name, OBJPROP_BGCOLOR, bgClr);
   ObjectSetInteger(0, name, OBJPROP_COLOR, txtClr);
   ObjectSetInteger(0, name, OBJPROP_BORDER_COLOR, borderClr);
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, fSize);
   ObjectSetInteger(0, name, OBJPROP_STATE, false);
}

void UpdateUI()
{
   if(MQLInfoInteger(MQL_TESTER)) return;

   if(viewChartMode)
      DrawChartSwitcherBar();
   else
      DrawFullscreenDashboard();
}

void DrawChartSwitcherBar()
{
   ObjectDelete(0, OBJ_PANEL_PREFIX + "FULLBG");
   ObjectDelete(0, OBJ_PANEL_PREFIX + "BG");
   ObjectDelete(0, OBJ_PANEL_PREFIX + "BTN_CHART");
   for(int i = 0; i < pairCount + 20; i++)
      ObjectDelete(0, OBJ_PANEL_PREFIX + "L_" + IntegerToString(i));

   int btnW   = 68;
   int btnH   = 22;
   int gapX   = 4;
   int gapY   = 4;
   int maxPer = 7;
   int startX = 12;
   int startY = 22;

   int dashW  = 86;
   CreateOrUpdateButton(OBJ_PANEL_PREFIX + "BTN_DASH", startX, startY, dashW, btnH,
                        "DASHBOARD", clrSteelBlue, clrWhite, clrLightSkyBlue, 8);

   int baseX = startX + dashW + 8;
   for(int i = 0; i < pairCount; i++)
   {
      int col = i % maxPer;
      int row = i / maxPer;
      int bx  = baseX + col * (btnW + gapX);
      int by  = startY + row * (btnH + gapY);

      bool isCur = (pairs[i].symbol == _Symbol);
      color bg   = isCur ? clrDodgerBlue : C'26,32,46';
      color brd  = isCur ? clrWhite : clrSteelBlue;
      color txt  = isCur ? clrWhite : clrLightGray;

      if(!isCur && CountPositionsForPair(pairs[i]) > 0) bg = clrDarkGreen;
      else if(!isCur && pairs[i].zoneActive)            bg = C'75,60,20';

      CreateOrUpdateButton(OBJ_PANEL_PREFIX + "BTN_P_" + IntegerToString(i),
                           bx, by, btnW, btnH, StringSubstr(pairs[i].rawName, 0, 6),
                           bg, txt, brd, 8);
   }

   ChartRedraw(0);
}

void DrawFullscreenDashboard()
{
   ObjectDelete(0, OBJ_PANEL_PREFIX + "BTN_DASH");

   int maxRows = pairCount + 12;
   string lines[]; color clrs[];
   ArrayResize(lines, maxRows); ArrayResize(clrs, maxRows);
   int cnt = 0;

   MqlDateTime dtNow;
   TimeToStruct(TimeTradeServer(), dtNow);
   int  curHour    = dtNow.hour;
   bool inOrderWin = (curHour >= OrderStartHour && curHour < CancelHour);

   string brkS  = (BreakoutMode == BRK_FRACTAL_WICK) ? "WICK" : "FRAC";
   string emaS  = GetEmaModeLabel();
   string grdS  = InpEnableSplitGrid ? StringFormat("G%.0f/%.0f", InpGrid1RiskSharePct, 100.0 - InpGrid1RiskSharePct) : "1LIM";
   string riskS = (InpRiskPercent > 0) ? StringFormat("%.1f%%", InpRiskPercent) : StringFormat("$%.0f", InpRiskMoney);
   string dFrom = (statDateFrom > 0) ? TimeToString(statDateFrom, TIME_DATE) : "-";
   string dTo   = (statDateTo   > 0) ? TimeToString(statDateTo,   TIME_DATE) : "-";

   lines[cnt] = StringFormat("FUNNY V2 %s MP | %s | TR:%s | %s | %s",
                             actTFStr, (AutoTrade ? "AUTO" : "ALRT"), emaS, brkS, grdS);
   clrs[cnt]  = clrDeepSkyBlue; cnt++;

   lines[cnt] = StringFormat("TP 1:%.1f | Risk:%s | Lim:%02d-%02dh | Dur:%db | D:%.0f%%",
                             InpRewardToRisk, riskS, OrderStartHour, CancelHour, actZoneDuration,
                             InpEnableSplitGrid ? InpGrid2DepthPct : 0.0);
   clrs[cnt]  = dailyLossLocked ? clrTomato : clrLightSkyBlue; cnt++;

   lines[cnt] = StringFormat("Obdobi: %s-%s | Poz:%d/%d | %s",
                             dFrom, dTo, CountUniqueManagedSymbols(), MaxSimultaneousTrades,
                             StringSubstr(lastGlobalStatus, 0, 15));
   clrs[cnt]  = ClrPanelText; cnt++;

   lines[cnt] = "----------------------------------------------------------";
   clrs[cnt]  = clrSteelBlue; cnt++;

   lines[cnt] = "PAR    | TR | OBCH |  WR% |  PF  | MaxDD |  ZISK  | STAV";
   clrs[cnt]  = clrGold; cnt++;

   int firstPairRow = cnt;
   int totTr = 0, totW = 0, totBE = 0, totL = 0;
   double totR = 0.0, totGW = 0.0, totGL = 0.0;

   for(int i = 0; i < pairCount; i++)
   {
      string trS = (pairs[i].liveEmaTrend == 1) ? "L " : (pairs[i].liveEmaTrend == -1 ? "S " : "- ");
      string stS = !pairs[i].scanned ? "LOAD"
                   : (CountPositionsForPair(pairs[i]) > 0 ? "OPEN"
                   : (CountPendingForPair(pairs[i]) > 0 ? "LIM "
                   : (pairs[i].zoneActive ? ((pairs[i].brkOccurred && !inOrderWin) ? "WAIT" : "ZONA") : "OK")));

      double wr = (pairs[i].statTotal > 0) ? (100.0 * pairs[i].statWin / pairs[i].statTotal) : 0.0;
      double pf = (pairs[i].statGrossLossR > 0.0) ? (pairs[i].statGrossWinR / pairs[i].statGrossLossR)
                  : (pairs[i].statGrossWinR > 0.0 ? 9.99 : 0.0);

      totTr += pairs[i].statTotal; totW += pairs[i].statWin;
      totBE += pairs[i].statBE;    totL += pairs[i].statLoss;
      totR  += pairs[i].statNetR;  totGW += pairs[i].statGrossWinR; totGL += pairs[i].statGrossLossR;

      lines[cnt] = StringFormat("%-6s | %s | %4d | %4.1f | %4.2f | -%4.1f | %+5.1fR | %s",
                                StringSubstr(pairs[i].rawName, 0, 6), trS,
                                pairs[i].statTotal, wr, MathMin(9.99, pf),
                                pairs[i].statMaxDDR, pairs[i].statNetR, stS);

      if(!pairs[i].scanned)          clrs[cnt] = clrSilver;
      else if(pairs[i].statNetR > 0) clrs[cnt] = clrLime;
      else if(pairs[i].statNetR < 0) clrs[cnt] = clrTomato;
      else                           clrs[cnt] = ClrPanelText;
      cnt++;
   }

   lines[cnt] = "----------------------------------------------------------";
   clrs[cnt]  = clrSteelBlue; cnt++;

   double totWR = (totTr > 0) ? (100.0 * totW / totTr) : 0.0;
   double totPF = (totGL > 0.0) ? (totGW / totGL) : (totGW > 0.0 ? 9.99 : 0.0);
   string totVal = (InpRiskPercent > 0) ? StringFormat("%+.1f%%", totR * InpRiskPercent)
                                        : StringFormat("%+.0f$", totR * InpRiskMoney);

   lines[cnt] = StringFormat("CELKEM |%2dp | %4d | %4.1f | %4.2f | -%4.1f | %+5.1fR | %s",
                             pairCount, totTr, totWR, MathMin(9.99, totPF),
                             portMaxDDR, totR, totVal);
   clrs[cnt]  = (totR > 0.0) ? clrLime : (totR < 0.0 ? clrTomato : clrGold); cnt++;

   string fullBg = OBJ_PANEL_PREFIX + "FULLBG";
   int cW = (int)ChartGetInteger(0, CHART_WIDTH_IN_PIXELS) + 20;
   int cH = (int)ChartGetInteger(0, CHART_HEIGHT_IN_PIXELS) + 20;
   if(ObjectFind(0, fullBg) < 0)
   {
      ObjectCreate(0, fullBg, OBJ_RECTANGLE_LABEL, 0, 0, 0);
      ObjectSetInteger(0, fullBg, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, fullBg, OBJPROP_BORDER_TYPE, BORDER_FLAT);
      ObjectSetInteger(0, fullBg, OBJPROP_BACK, false);
      ObjectSetInteger(0, fullBg, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, fullBg, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, fullBg, OBJPROP_ZORDER, 0);
   }
   ObjectSetInteger(0, fullBg, OBJPROP_XDISTANCE, 0); ObjectSetInteger(0, fullBg, OBJPROP_YDISTANCE, 0);
   ObjectSetInteger(0, fullBg, OBJPROP_XSIZE, cW);    ObjectSetInteger(0, fullBg, OBJPROP_YSIZE, cH);
   ObjectSetInteger(0, fullBg, OBJPROP_BGCOLOR, ClrFullscreenBg);
   ObjectSetInteger(0, fullBg, OBJPROP_COLOR, ClrFullscreenBg);

   int fSize = MathMax(8, MathMin(15, DashboardFontSize));
   int charW = MathMax(7, fSize - 1);
   int rowH  = fSize * 2 + 1;
   int btnW  = 52;
   int pW    = 60 * charW + 32 + btnW + 8;
   int pH    = cnt * rowH + 22;

   string bg = OBJ_PANEL_PREFIX + "BG";
   if(ObjectFind(0, bg) < 0)
   {
      ObjectCreate(0, bg, OBJ_RECTANGLE_LABEL, 0, 0, 0);
      ObjectSetInteger(0, bg, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, bg, OBJPROP_BORDER_TYPE, BORDER_FLAT);
      ObjectSetInteger(0, bg, OBJPROP_BACK, false);
      ObjectSetInteger(0, bg, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, bg, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, bg, OBJPROP_ZORDER, 1);
   }
   ObjectSetInteger(0, bg, OBJPROP_XDISTANCE, PanelX); ObjectSetInteger(0, bg, OBJPROP_YDISTANCE, PanelY);
   ObjectSetInteger(0, bg, OBJPROP_XSIZE, pW);         ObjectSetInteger(0, bg, OBJPROP_YSIZE, pH);
   ObjectSetInteger(0, bg, OBJPROP_BGCOLOR, ClrPanelBg);
   ObjectSetInteger(0, bg, OBJPROP_COLOR, ClrPanelBorder);

   for(int i = 0; i < cnt; i++)
   {
      string lbl = OBJ_PANEL_PREFIX + "L_" + IntegerToString(i);
      if(ObjectFind(0, lbl) < 0)
      {
         ObjectCreate(0, lbl, OBJ_LABEL, 0, 0, 0);
         ObjectSetInteger(0, lbl, OBJPROP_CORNER, CORNER_LEFT_UPPER);
         ObjectSetString(0,  lbl, OBJPROP_FONT, "Consolas");
         ObjectSetInteger(0, lbl, OBJPROP_BACK, false);
         ObjectSetInteger(0, lbl, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, lbl, OBJPROP_HIDDEN, true);
         ObjectSetInteger(0, lbl, OBJPROP_ZORDER, 2);
      }
      ObjectSetInteger(0, lbl, OBJPROP_FONTSIZE, fSize);
      ObjectSetInteger(0, lbl, OBJPROP_XDISTANCE, PanelX + 14);
      ObjectSetInteger(0, lbl, OBJPROP_YDISTANCE, PanelY + 10 + i * rowH);
      ObjectSetString(0,  lbl, OBJPROP_TEXT, lines[i]);
      ObjectSetInteger(0, lbl, OBJPROP_COLOR, clrs[i]);
   }
   for(int i = cnt; i < cnt + 20; i++) ObjectDelete(0, OBJ_PANEL_PREFIX + "L_" + IntegerToString(i));

   int btnX = PanelX + pW - btnW - 12;
   CreateOrUpdateButton(OBJ_PANEL_PREFIX + "BTN_CHART", btnX, PanelY + 8, btnW, rowH - 2,
                        "GRAF", clrSteelBlue, clrWhite, clrLightSkyBlue, MathMax(7, fSize - 2));

   for(int i = 0; i < pairCount; i++)
   {
      int by = PanelY + 10 + (firstPairRow + i) * rowH - 1;
      bool isCur = (pairs[i].symbol == _Symbol);
      CreateOrUpdateButton(OBJ_PANEL_PREFIX + "BTN_P_" + IntegerToString(i),
                           btnX, by, btnW, rowH - 3, "GRAF",
                           isCur ? clrDodgerBlue : C'32,40,56',
                           clrWhite, clrSteelBlue, MathMax(7, fSize - 2));
   }

   ChartRedraw(0);
}

//+------------------------------------------------------------------+
//|  POMOCNE FUNKCE                                                  |
//+------------------------------------------------------------------+
bool IsPairDataReady(const SPairState &p)
{
   int reqEma = (EmaFilterMode == EMA_SEMAFOR_3) ? EmaRed : ((EmaFilterMode == EMA_SINGLE_PRICE) ? EmaSinglePeriod : 20);
   if(iBars(p.symbol, actTF) < reqEma + 80) return false;
   if(BarsCalculated(p.hFractal) < 60) return false;

   if(EmaFilterMode == EMA_SEMAFOR_3)
   {
      if(BarsCalculated(p.hEma100) < EmaRed || BarsCalculated(p.hEma72) < EmaYellow ||
         BarsCalculated(p.hEma50)  < EmaGreen) return false;
   }
   else if(EmaFilterMode == EMA_SINGLE_PRICE)
   {
      if(BarsCalculated(p.hEmaSingle) < EmaSinglePeriod) return false;
   }
   return true;
}

double GetIndVal(int handle, int bufIdx, int shift)
{
   double buf[1];
   return (CopyBuffer(handle, bufIdx, shift, 1, buf) == 1) ? buf[0] : 0.0;
}

void DeleteObjectsByPrefix(string prefix)
{
   for(int i = ObjectsTotal(0) - 1; i >= 0; i--)
   {
      string name = ObjectName(0, i);
      if(StringFind(name, prefix) == 0) ObjectDelete(0, name);
   }
}
