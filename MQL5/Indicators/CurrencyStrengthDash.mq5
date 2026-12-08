//+------------------------------------------------------------------+
//|                                         CurrencyStrengthDash.mq5 |
//|  Replica della scheda STRENGTH di una dashboard di forza delle   |
//|  valute: righe Trend / Strength / Momentum / Volatility, una     |
//|  colonna per valuta (default USD e XAU; le altre valute del      |
//|  paniere entrano comunque nel calcolo, senza colonna),           |
//|  aggiornata in tempo reale (prezzo attuale incluso).             |
//|                                                                  |
//|  Metodo (ricostruzione propria, non quella del vecchio           |
//|  indicatore con licenza, che non è nota):                        |
//|  - ogni valuta c è espressa in USD: lp_c = ±ln(prezzo del cross  |
//|    con USD), lp_USD = 0, lp_XAU = ln(XAUUSD);                    |
//|  - indice di c = lp_c − media(lp del paniere), cioè il valore    |
//|    di c contro la media del paniere (stile DXY equipesato);      |
//|  - Strength   = variazione dell'indice in InpStrLen barre, in    |
//|                 unità di volatilità normale (0 neutro, ±1        |
//|                 normale, ±2 forte), smussata con EMA(InpSmooth)  |
//|                 barra per barra; l'ultimo punto usa il prezzo    |
//|                 attuale;                                         |
//|  - Trend      = colore della valuta: verde Strength positiva,    |
//|                 rosso negativa, grigio neutra;                   |
//|  - Momentum   = RSI(InpMomLen) dell'indice / 10 (0..10, 5 neutro)|
//|  - Volatility = variazione % quadratica media per barra delle    |
//|                 ultime InpVolShort barre (barra in formazione    |
//|                 inclusa).                                        |
//|  Descrive cosa sta succedendo adesso: non è una previsione.      |
//|                                                                  |
//|  Le misure del pannello derivano dalla dimensione reale dei      |
//|  testi (TextGetSize), così restano allineate anche con il        |
//|  ridimensionamento dello schermo di Windows oltre il 100%.       |
//+------------------------------------------------------------------+
#property copyright   "Dario"
#property version     "1.30"
#property description "Forza delle valute e dell'oro in tempo reale (Trend / Strength / Momentum / Volatility)"

#property indicator_chart_window
#property indicator_buffers 0
#property indicator_plots   0

enum ENUM_DASH_POS
  {
   POS_TL = 0, // In alto a sinistra
   POS_TR = 1, // In alto a destra
   POS_BL = 2, // In basso a sinistra
   POS_BR = 3  // In basso a destra
  };

//--- input
input group "Simboli"
input string          InpColumns      = "USD,XAU";                            // Colonne mostrate (in ordine, es. USD,EUR,GBP,JPY,CHF,AUD,NZD,CAD,XAU)
input string          InpBasket       = "EUR,GBP,JPY,CHF,AUD,NZD,CAD";         // Paniere per la media (oltre a USD)
input string          InpGold         = "XAUUSD";                             // Simbolo oro
input string          InpSuffix       = "";                                   // Suffisso broker (es. .r, m)
input bool            InpGoldInBasket = false;                                // Includi l'oro nella media del paniere

input group "Calcolo"
input ENUM_TIMEFRAMES InpTF           = PERIOD_M1;      // Timeframe di calcolo (indipendente dal grafico)
input int             InpStrLen       = 10;             // Strength: barre
input int             InpSmooth       = 5;              // Strength: smussamento EMA (barre, 1 = nessuno)
input int             InpMomLen       = 21;             // Momentum: periodo RSI
input int             InpVolShort     = 15;             // Volatility: barre recenti
input int             InpVolLen       = 60;             // Volatilità normale (per Strength): barre chiuse
input double          InpNeutral      = 0.05;           // Strength: soglia neutra (grigio)

input group "Pannello"
input ENUM_DASH_POS   InpPos          = POS_TL;         // Posizione
input int             InpX            = 10;             // Margine orizzontale (px)
input int             InpY            = 25;             // Margine verticale (px)
input int             InpFontSize     = 9;              // Dimensione testo
input int             InpRefreshMs    = 250;            // Aggiornamento (millisecondi)

//--- valuta espressa in USD
struct Leg
  {
   string            ccy;
   string            sym;
   int               sign;      // +1 se CCYUSD (o XAUUSD), -1 se USDCCY
   bool              inMean;    // entra nella media del paniere
   double            lp[];      // ±ln(prezzo) allineato ai tempi del simbolo di riferimento
  };

Leg             L[];            // L[0] = riferimento dei tempi (l'oro, se disponibile)
string          g_col[];        // valute in colonna
int             g_colLeg[];     // colonna -> indice in L (-1 = USD, -2 = non disponibile)
ENUM_TIMEFRAMES g_tf;
int             g_need = 0;     // barre necessarie
uint            g_lastMs = 0;
string          g_status = "";
bool            g_ready = false;

//--- risultati per colonna
double g_str[], g_mom[], g_vol[];

//--- stile
const color  CLR_BG     = C'21,25,35';
const color  CLR_BORDER = C'45,50,62';
const color  CLR_TITLE  = C'30,35,47';
const color  CLR_PANEL  = C'17,20,29';
const color  CLR_LABEL  = C'200,204,212';
const color  CLR_UP     = C'0,230,0';
const color  CLR_DN     = C'235,30,30';
const color  CLR_FLAT   = C'140,140,140';
const string PFX        = "CSD_";

//+------------------------------------------------------------------+
int OnInit()
  {
   if(InpStrLen < 1 || InpSmooth < 1 || InpMomLen < 2 || InpVolShort < 1 || InpVolLen < 3)
     {
      Print("CurrencyStrengthDash: parametri non validi");
      return INIT_PARAMETERS_INCORRECT;
     }

   g_tf   = (InpTF == PERIOD_CURRENT) ? (ENUM_TIMEFRAMES)_Period : InpTF;
   g_need = MathMax(MathMax(4 * InpSmooth + InpStrLen, InpVolShort),
                    MathMax(3 * InpMomLen, InpVolLen + 1)) + 2;

   string cols[], basket[];
   int nCol = SplitCcy(InpColumns, cols);
   int nBsk = SplitCcy(InpBasket, basket);
   if(nCol == 0)
     {
      Print("CurrencyStrengthDash: nessuna colonna");
      return INIT_PARAMETERS_INCORRECT;
     }

//--- oro per primo: ha meno ore di contrattazione, fa da riferimento dei tempi
   ArrayResize(L, 0);
   if(InList("XAU", cols) || InpGoldInBasket)
      AddLeg("XAU", InpGoldInBasket);
   for(int k = 0; k < nBsk; k++)
      if(basket[k] != "USD" && basket[k] != "XAU")
         AddLeg(basket[k], true);
   for(int k = 0; k < nCol; k++)
      if(cols[k] != "USD" && FindLeg(cols[k]) < 0)
         AddLeg(cols[k], false);
   if(ArraySize(L) == 0)
     {
      Print("CurrencyStrengthDash: nessun simbolo disponibile");
      return INIT_FAILED;
     }

   ArrayResize(g_col, nCol);
   ArrayResize(g_colLeg, nCol);
   ArrayResize(g_str, nCol);
   ArrayResize(g_mom, nCol);
   ArrayResize(g_vol, nCol);
   for(int k = 0; k < nCol; k++)
     {
      g_col[k]    = cols[k];
      g_colLeg[k] = (cols[k] == "USD") ? -1 : FindLeg(cols[k]);
      if(g_colLeg[k] < 0 && cols[k] != "USD")
         g_colLeg[k] = -2;
     }

   IndicatorSetString(INDICATOR_SHORTNAME, "CurrencyStrengthDash");
   EventSetMillisecondTimer(MathMax(50, InpRefreshMs));
   Refresh(true);
   return INIT_SUCCEEDED;
  }

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   EventKillTimer();
   ObjectsDeleteAll(0, PFX);
  }

//+------------------------------------------------------------------+
int OnCalculate(const int rates_total, const int prev_calculated, const int begin, const double &price[])
  {
   Refresh(false);
   return rates_total;
  }

//+------------------------------------------------------------------+
void OnTimer()
  {
   Refresh(true);
  }

//+------------------------------------------------------------------+
void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
  {
   if(id == CHARTEVENT_CHART_CHANGE)
      Render();
  }

//+------------------------------------------------------------------+
//| Lista di valute separate da virgola, maiuscole, senza vuoti      |
//+------------------------------------------------------------------+
int SplitCcy(const string list, string &out[])
  {
   string parts[];
   int n = StringSplit(list, ',', parts);
   ArrayResize(out, 0);
   for(int k = 0; k < n; k++)
     {
      string c = parts[k];
      StringTrimLeft(c);
      StringTrimRight(c);
      StringToUpper(c);
      if(c == "" || InList(c, out))
         continue;
      int i = ArraySize(out);
      ArrayResize(out, i + 1);
      out[i] = c;
     }
   return ArraySize(out);
  }

//+------------------------------------------------------------------+
bool InList(const string c, const string &list[])
  {
   for(int k = 0; k < ArraySize(list); k++)
      if(list[k] == c)
         return true;
   return false;
  }

//+------------------------------------------------------------------+
int FindLeg(const string c)
  {
   for(int i = 0; i < ArraySize(L); i++)
      if(L[i].ccy == c)
         return i;
   return -1;
  }

//+------------------------------------------------------------------+
//| Aggiunge la valuta cercando CCYUSD, poi USDCCY (oro: InpGold)    |
//+------------------------------------------------------------------+
void AddLeg(const string c, const bool inMean)
  {
   string sym  = "";
   int    sign = 0;
   if(c == "XAU")
     {
      if(SymbolSelect(InpGold + InpSuffix, true)) { sym = InpGold + InpSuffix; sign = 1; }
     }
   else
     {
      string s1 = c + "USD" + InpSuffix;
      string s2 = "USD" + c + InpSuffix;
      if(SymbolSelect(s1, true))      { sym = s1; sign =  1; }
      else if(SymbolSelect(s2, true)) { sym = s2; sign = -1; }
     }
   if(sign == 0)
     {
      PrintFormat("CurrencyStrengthDash: nessun simbolo per %s, valuta esclusa", c);
      return;
     }
   int i = ArraySize(L);
   ArrayResize(L, i + 1);
   L[i].ccy    = c;
   L[i].sym    = sym;
   L[i].sign   = sign;
   L[i].inMean = inMean;
  }

//+------------------------------------------------------------------+
//| Ricalcola e ridisegna; dai tick del grafico al massimo ogni 100ms|
//+------------------------------------------------------------------+
void Refresh(const bool force)
  {
   uint now = GetTickCount();
   if(!force && now - g_lastMs < 100)
      return;
   g_lastMs = now;
   g_ready  = Compute();
   Render();
  }

//+------------------------------------------------------------------+
bool Compute()
  {
   datetime rt[];
   if(CopyTime(L[0].sym, g_tf, 0, g_need, rt) != g_need)
     {
      g_status = "Loading " + L[0].ccy;
      return false;
     }
   for(int i = 0; i < ArraySize(L); i++)
      if(!FillLeg(i, rt))
        {
         g_status = "Loading " + L[i].ccy;
         return false;
        }

//--- media del paniere (USD incluso, lp = 0)
   double mean[];
   ArrayResize(mean, g_need);
   int cnt = 1;
   for(int i = 0; i < ArraySize(L); i++)
      if(L[i].inMean)
         cnt++;
   for(int k = 0; k < g_need; k++)
     {
      double sum = 0.0;
      for(int i = 0; i < ArraySize(L); i++)
         if(L[i].inMean)
            sum += L[i].lp[k];
      mean[k] = sum / cnt;
     }

//--- indice di ogni colonna contro la media
   double x[];
   ArrayResize(x, g_need);
   for(int c = 0; c < ArraySize(g_col); c++)
     {
      int li = g_colLeg[c];
      if(li == -2)
         continue;
      for(int k = 0; k < g_need; k++)
         x[k] = (li >= 0 ? L[li].lp[k] : 0.0) - mean[k];
      if(!Stats(x, c))
        {
         g_status = "Flat data " + g_col[c];
         return false;
        }
     }
   g_status = "";
   return true;
  }

//+------------------------------------------------------------------+
//| Strength, momentum e volatility di un indice                     |
//+------------------------------------------------------------------+
bool Stats(const double &x[], const int c)
  {
   int    last = g_need - 1;
   double norm = Rms(x, last - InpVolLen, last - 1);           // solo barre chiuse
   if(norm <= 0.0)
      return false;
   double den   = norm * MathSqrt((double)InpStrLen);
   double alpha = 2.0 / (InpSmooth + 1.0);
   int    start = last - 4 * InpSmooth;                        // riscaldamento EMA
   double e     = (x[start] - x[start - InpStrLen]) / den;
   for(int k = start + 1; k <= last; k++)
      e += alpha * ((x[k] - x[k - InpStrLen]) / den - e);
   g_str[c] = e;
   g_mom[c] = Rsi(x) / 10.0;
   g_vol[c] = Rms(x, last - InpVolShort + 1, last) * 100.0;    // barra in formazione inclusa
   return true;
  }

//+------------------------------------------------------------------+
//| Variazione quadratica media per barra, da x[from] a x[to]        |
//+------------------------------------------------------------------+
double Rms(const double &x[], const int from, const int to)
  {
   double sq = 0.0;
   for(int k = from; k <= to; k++)
     {
      double d = x[k] - x[k - 1];
      sq += d * d;
     }
   return MathSqrt(sq / (to - from + 1));
  }

//+------------------------------------------------------------------+
//| Chiusure del simbolo allineate ai tempi del riferimento (ultimo  |
//| valore noto a quell'ora). La barra in formazione usa il prezzo   |
//| attuale.                                                         |
//+------------------------------------------------------------------+
bool FillLeg(const int i, const datetime &rt[])
  {
   ArrayResize(L[i].lp, g_need);
   if(i == 0)
     {
      double c[];
      if(CopyClose(L[0].sym, g_tf, 0, g_need, c) != g_need)
         return false;
      for(int k = 0; k < g_need; k++)
        {
         if(c[k] <= 0.0)
            return false;
         L[0].lp[k] = L[0].sign * MathLog(c[k]);
        }
      return true;
     }

//--- il riferimento (oro) ha meno ore di contrattazione delle valute: serve più storia
   int want = g_need * 2;
   datetime t[];
   double   c[];
   int m = 0;
   for(int attempt = 0; attempt < 3; attempt++, want *= 2)
     {
      m = CopyTime(L[i].sym, g_tf, 0, want, t);
      if(m <= 0 || CopyClose(L[i].sym, g_tf, 0, m, c) != m)
         return false;
      if(t[0] <= rt[0] || m < want)
         break;
     }
   if(t[0] > rt[0])
      return false;

   int j = 0;
   for(int k = 0; k < g_need; k++)
     {
      while(j + 1 < m && t[j + 1] <= rt[k])
         j++;
      if(c[j] <= 0.0)
         return false;
      L[i].lp[k] = L[i].sign * MathLog(c[j]);
     }
   return true;
  }

//+------------------------------------------------------------------+
//| RSI di Wilder sull'intera serie (riscaldamento ≥ 2 periodi)      |
//+------------------------------------------------------------------+
double Rsi(const double &x[])
  {
   int n = ArraySize(x);
   double ag = 0.0, al = 0.0;
   for(int k = 1; k <= InpMomLen; k++)
     {
      double d = x[k] - x[k - 1];
      if(d > 0) ag += d; else al -= d;
     }
   ag /= InpMomLen;
   al /= InpMomLen;
   for(int k = InpMomLen + 1; k < n; k++)
     {
      double d = x[k] - x[k - 1];
      ag = (ag * (InpMomLen - 1) + (d > 0 ?  d : 0.0)) / InpMomLen;
      al = (al * (InpMomLen - 1) + (d < 0 ? -d : 0.0)) / InpMomLen;
     }
   if(ag + al <= 0.0)
      return 50.0;
   return 100.0 * ag / (ag + al);
  }

//+------------------------------------------------------------------+
color TrendColor(const double v)
  {
   if(v >  InpNeutral) return CLR_UP;
   if(v < -InpNeutral) return CLR_DN;
   return CLR_FLAT;
  }

//+------------------------------------------------------------------+
//| Dimensione in pixel di un testo come lo disegna OBJ_LABEL        |
//| (dimensione negativa = punti, scalati come i caratteri di        |
//| Windows)                                                         |
//+------------------------------------------------------------------+
void TextPx(const string text, const int size, const bool bold, int &w, int &h)
  {
   uint tw = 0, th = 0;
   TextSetFont(bold ? "Arial Bold" : "Arial", -size * 10);
   TextGetSize(text, tw, th);
   w = (int)tw;
   h = (int)th;
  }

//+------------------------------------------------------------------+
void Render()
  {
   int n  = ArraySize(g_col);
   int fs = InpFontSize;
   int w, h, hN, hTitle, hSec;

//--- misure ricavate dai testi reali
   TextPx("Ag", fs, false, w, hN);
   int pad    = hN;
   TextPx("Ag", fs + 3, true, w, hTitle);
   TextPx("Ag", fs + 2, true, w, hSec);
   int titleH = hTitle * 2 + hTitle / 2;
   int secH   = hSec * 2 + hSec / 2;
   int rowH   = hN * 2;

   TextPx("Volatility", fs, false, w, h);
   int labelW = w + pad * 2;
   int colW   = 0;
   TextPx("-10.0", fs, false, w, h);  colW = MathMax(colW, w);
   TextPx("WWW",   fs, true,  w, h);  colW = MathMax(colW, w);
   colW += pad * 2;

   int titleW, statW, secW;
   TextPx("CURRENCY STRENGTH", fs + 3, true, titleW, h);
   TextPx("Loading XAU", fs, false, statW, h);
   TextPx("REAL-TIME CURRENCY STRENGTH", fs + 2, true, secW, h);

   int inner  = MathMax(labelW + colW * n, secW + pad);   // contenuto del riquadro interno
   int W      = MathMax(inner + pad * 3, titleW + statW + pad * 4);
   int panelH = secH + rowH * 4 + pad / 2;
   int H      = titleH + pad + panelH + pad;
   int chW    = (int)ChartGetInteger(0, CHART_WIDTH_IN_PIXELS);
   int chH    = (int)ChartGetInteger(0, CHART_HEIGHT_IN_PIXELS);
   int x0     = (InpPos == POS_TR || InpPos == POS_BR) ? chW - W - InpX : InpX;
   int y0     = (InpPos == POS_BL || InpPos == POS_BR) ? chH - H - InpY : InpY;

//--- sfondo, barra del titolo, riquadro interno (creati in quest'ordine: stanno sotto il testo)
   Box("bg",    x0, y0, W, H, CLR_BG, CLR_BORDER);
   Box("title", x0 + 1, y0 + 1, W - 2, titleH - 1, CLR_TITLE, CLR_TITLE);
   int py = y0 + titleH + pad;
   Box("panel", x0 + pad / 2, py, W - pad, panelH, CLR_PANEL, CLR_BORDER);

   Txt("t", x0 + pad, y0 + titleH / 2, "CURRENCY STRENGTH", clrWhite, ANCHOR_LEFT, fs + 3, true);
   string tf = StringSubstr(EnumToString(g_tf), 7);
   Txt("st", x0 + W - pad, y0 + titleH / 2, g_ready ? tf + " | Live" : g_status,
       g_ready ? CLR_UP : clrOrange, ANCHOR_RIGHT, fs, false);

   int xl = x0 + pad + pad / 2;
   Txt("sec", xl, py + secH / 2, "REAL-TIME CURRENCY STRENGTH", clrWhite, ANCHOR_LEFT, fs + 2, true);

   string row[4] = {"Trend", "Strength", "Momentum", "Volatility"};
   int y = py + secH + rowH / 2;
   for(int r = 0; r < 4; r++, y += rowH)
     {
      Txt("l" + IntegerToString(r), xl, y, row[r], CLR_LABEL, ANCHOR_LEFT, fs, false);
      for(int c = 0; c < n; c++)
        {
         int    x   = xl + labelW + c * colW;
         bool   ok  = g_ready && g_colLeg[c] != -2;
         color  tc  = ok ? TrendColor(g_str[c]) : CLR_FLAT;
         string txt = "-";
         color  clr = clrWhite;
         switch(r)
           {
            case 0:
               txt = g_col[c];
               clr = tc;
               break;
            case 1:
               if(ok)
                  txt = (MathAbs(g_str[c]) < 0.05) ? "+0.0" : StringFormat("%+.1f", g_str[c]);
               clr = tc;
               break;
            case 2:
               if(ok)
                  txt = DoubleToString(g_mom[c], 1);
               break;
            default:
               if(ok)
                  txt = DoubleToString(g_vol[c], 2);
               break;
           }
         Txt("v" + IntegerToString(r) + "_" + IntegerToString(c), x, y, txt, clr, ANCHOR_LEFT, fs, r == 0);
        }
     }

   ChartRedraw(0);
  }

//+------------------------------------------------------------------+
void Box(const string id, const int x, const int y, const int w, const int h,
         const color bg, const color border)
  {
   string name = PFX + id;
   if(ObjectFind(0, name) < 0)
     {
      if(!ObjectCreate(0, name, OBJ_RECTANGLE_LABEL, 0, 0, 0))
         return;
      ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, name, OBJPROP_BORDER_TYPE, BORDER_FLAT);
      ObjectSetInteger(0, name, OBJPROP_BACK, false);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
     }
   ObjectSetInteger(0, name, OBJPROP_BGCOLOR, bg);
   ObjectSetInteger(0, name, OBJPROP_COLOR, border);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, name, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, name, OBJPROP_YSIZE, h);
  }

//+------------------------------------------------------------------+
void Txt(const string id, const int x, const int y, const string text, const color clr,
         const ENUM_ANCHOR_POINT anchor, const int size, const bool bold)
  {
   string name = PFX + id;
   if(ObjectFind(0, name) < 0)
     {
      if(!ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0))
         return;
      ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, name, OBJPROP_ANCHOR, anchor);
      ObjectSetString(0, name, OBJPROP_FONT, bold ? "Arial Bold" : "Arial");
      ObjectSetInteger(0, name, OBJPROP_FONTSIZE, size);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
     }
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
  }
//+------------------------------------------------------------------+
