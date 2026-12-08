# MT5 Bollinger Squeeze

Indicatore + Expert Advisor MQL5 per identificare gli squeeze delle Bande di Bollinger e operare il breakout.

## File

| File | Destinazione in MT5 (`File > Apri cartella dati`) |
|---|---|
| `MQL5/Include/BBSqueeze/SqueezeCommon.mqh` | `MQL5\Include\BBSqueeze\` |
| `MQL5/Indicators/BBW.mq5` | `MQL5\Indicators\` |
| `MQL5/Indicators/BBSqueeze.mq5` | `MQL5\Indicators\` |
| `MQL5/Indicators/BBSqueezeDashboard.mq5` | `MQL5\Indicators\` |
| `MQL5/Indicators/CurrencyStrengthDash.mq5` | `MQL5\Indicators\` |
| `MQL5/Experts/BBSqueezeEA.mq5` | `MQL5\Experts\` |

Compilare in MetaEditor (F7) prima l'indicatore, poi l'EA. L'EA **non** dipende dall'indicatore (calcola tutto internamente con la stessa logica dell'include comune), quindi indicatore ed EA danno sempre lo stesso squeeze a parità di parametri.

## `BBW.mq5`

Porting 1:1 del "Bollinger BandWidth" integrato di TradingView: SMA + deviazione standard di popolazione, BBW = (upper − lower) / basis × 100, Highest Expansion e Lowest Contraction su 125 barre. Autonomo (nessun include). Non replica l'input `timeframe` (multi-timeframe) di TradingView.

## Definizione di squeeze

- `SQZ_BANDWIDTH` (default): BandWidth = (Upper − Lower) / Middle × 100. Squeeze se il BandWidth è entro `InpBWTolPct`% dal minimo delle ultime `InpBWLookback` barre. Il default 125 riprende la regola di Bollinger (BandWidth ai minimi di ~6 mesi su grafico daily); su timeframe intraday va ricalibrato.
- `SQZ_KELTNER`: bande di Bollinger interamente dentro il canale di Keltner (EMA ± ATR × 1.5), stile TTM Squeeze.
- `SQZ_BOTH`: entrambe.

Filtri aggiuntivi (stessi di TradingView): BW piatto (`InpFlatBars`, `InpFlatMax`) e media centrale piatta (`InpSlopeMax` × ATR). Nota: l'ATR di MT5 è una media semplice del True Range, quello di TradingView una RMA: piccole differenze sulla pendenza sono attese.

## Fasi (logica in `SqueezeCommon.mqh`, struct `SqzTracker`)

1. **SQUEEZE**: squeeze valido da almeno `InpMinBars` barre.
2. **PRONTO**: squeeze valido finito da al massimo `InpArmBars` barre (IN FORMAZIONE = squeeze ancora più corto del minimo).
3. **PRE ▲/▼**: con setup armato, candela chiusa sulla banda (tolleranza `InpTouchTol`) e BW maggiore delle `InpRiseBars` barre precedenti. Una volta per direzione per episodio.
4. **BREAKOUT ▲/▼**: entro `InpConfBars` barre dal PRE, una candela apre oltre la banda della barra precedente.

## Indicatore `BBSqueeze.mq5` (v2)

Pannello BW: blu normale, rosso squeeze valido, arancio squeeze corto / PRONTO; linee Lowest Contraction e Highest Expansion. Sul prezzo: freccia sottile = PRE, freccia grossa = BREAKOUT, rettangolo = range dello squeeze. Buffer per `iCustom`: 4 = stato (0/1/2), 5 = PRE (±2), 6 = BREAKOUT (±3). Alert e push opzionali.

## Dashboard `BBSqueezeDashboard.mq5`

Indicatore sul grafico che analizza la lista di simboli (aggiungere il suffisso del broker se serve; il DAX ha nomi diversi da broker a broker, default `D30EUR` (BCM Markets)). Colonne: Simbolo (clic = carica il simbolo nel grafico di lavoro, cioè l'altro grafico con l'indicatore BBW, mantenendone il timeframe), Fase, Barre di squeeze, BW sopra il minimo, ADR pip (20 giorni chiusi; per oro e indici in unità di prezzo), Spread/ADR % (spread medio delle ultime barre diviso range giornaliero medio: verde ≤5%, giallo ≤10%, rosso oltre). Ordine: BREAKOUT, PRE, SQUEEZE, PRONTO, VICINO; a parità, costo più basso prima. Per default mostra tutti i simboli (opzione "solo attivi" disponibile). Lo spread medio usa il campo `spread` delle barre registrato dal broker; se manca usa lo spread corrente.

## Dashboard `CurrencyStrengthDash.mq5`

Replica grafica della scheda STRENGTH di una dashboard di forza valutaria: barra del titolo, riquadro "REAL-TIME CURRENCY STRENGTH", una colonna per valuta (`InpColumns`, default `USD,XAU`; `USD,EUR,GBP,JPY,CHF,AUD,NZD,CAD,XAU` per tutte le colonne dell'originale. Le valute di `InpBasket` entrano comunque nel calcolo anche senza colonna) e quattro righe, più il grafico del percorso della Strength (`InpPathCcy`, default XAU in oro e USD in blu, ultime `InpPathBars` = 60 barre). Si aggiorna ogni `InpRefreshMs` ms (default 250) e a ogni tick del grafico, usando il prezzo attuale (barra in formazione inclusa). Calcola su `InpTF` (default M1), qualunque sia il timeframe del grafico. È autonomo: non usa include.

| Riga | Lettura |
|---|---|
| **Trend** | Nome della valuta colorato: verde = Strength positiva, rosso = negativa, grigio = neutra (entro ±`InpNeutral`). |
| **Strength** | 0 = neutro, ±1 = movimento normale, ±2 o più = forte. Stesso colore del Trend. Freccia ▲/▼/→: la Strength sta salendo, scendendo o è stabile (variazione nelle ultime `InpSmooth` barre oltre ±`InpArrowMin`). |
| **Momentum** | Scala 0–10, 5 = neutro. |
| **Volatility** | Variazione % quadratica media per barra delle ultime `InpVolShort` barre (oro più alto delle valute). |

- **Dati**: lo storico prezzi del terminale MT5 su cui gira (broker collegato). Usa `XAUUSD` e i cross con USD (`EURUSD`, `GBPUSD`, `USDJPY`, `USDCHF`, `AUDUSD`, `NZDUSD`, `USDCAD`). Li aggiunge da solo al Market Watch. Se il broker usa nomi con suffisso, impostare `InpSuffix`. Una valuta senza simbolo viene esclusa, con un messaggio nel log.
- **Indice**: ogni valuta viene espressa in USD con un ln del prezzo, e USD vale 0. L'indice è il valore meno la media del paniere `InpBasket` + USD, cioè un paniere equipesato in stile DXY. L'oro entra nella media solo se `InpGoldInBasket = true`.
- **Strength**: variazione dell'indice in `InpStrLen` barre (default 10), divisa per la variazione normale (scarto quadratico medio per barra delle ultime `InpVolLen` barre chiuse × √`InpStrLen`), poi smussata barra per barra con EMA(`InpSmooth`, default 5); l'ultimo punto usa il prezzo attuale. Il grafico del percorso disegna questa stessa serie, con griglia a ±1 e ±2.
- **Momentum**: RSI(`InpMomLen`) dell'indice diviso 10.

Descrive cosa sta succedendo adesso, non è una previsione. L'aspetto replica l'originale; le formule no, perché quelle del vecchio indicatore con licenza non sono note, quindi i valori non coincidono con i suoi.

## Logica EA (v1, da riallineare alle fasi quando l'indicatore è definitivo)

1. Episodio di squeeze valido se dura almeno `InpMinSqueezeBars`; si registrano max/min delle barre di squeeze.
2. Setup armato durante lo squeeze valido e per `InpArmedBars` barre dopo la fine.
3. Ingresso:
   - `ENTRY_CLOSE_BREAKOUT`: chiusura oltre la banda (e, se `InpRequireRangeBreak`, oltre max/min dello squeeze) → ordine a mercato all'apertura della barra successiva.
   - `ENTRY_PENDING_OCO`: buy stop sul massimo e sell stop sul minimo dello squeeze; quando uno scatta l'altro viene cancellato.
4. SL oltre il lato opposto del range (+ `InpSLBufferATR` × ATR). Trade scartato se SL > `InpMaxSL_ATR` × ATR.
5. TP: multiplo dell'altezza del range, R:R, o nessuno. Trailing opzionale su banda centrale o ATR.
6. Un solo trade per episodio. Lotto fisso o % di rischio sul balance (se il lotto calcolato è sotto il minimo del broker il trade viene scartato, non arrotondato per eccesso).
7. All'avvio l'EA ricostruisce lo stato dalle ultime `InpReplayBars` barre senza aprire trade.

## Da verificare in MT5

Il codice è stato scritto fuori da MetaEditor e non è ancora stato compilato né testato. Prima dell'uso reale:

1. Compilazione senza errori/warning.
2. Confronto visivo: rettangoli dell'EA (`InpDrawRange`) vs barre rosse dell'indicatore.
3. Strategy Tester "Ogni tick basato su tick reali", su più simboli/timeframe, con costi reali.

## TradingView: `tradingview/BB_Squeeze_PreBreakout.pine`

Indicatore Pine Script v6 a tre fasi:

1. **Squeeze** (sfondo rosso nel pannello BW): BW entro `tolPct`% dalla linea "Lowest Contraction" (minimo di 125 barre, come il BBW integrato di TradingView e l'EA MT5), BW piatto e media centrale piatta (entrambi disattivabili).
2. **Pre-esplosione** (triangolo "Pre" sul prezzo): durante uno squeeze valido o entro `armBars` barre dalla fine, candela chiusa sulla banda superiore/inferiore e BW in salita da `riseBars` barre. Una volta per direzione per episodio.
3. **Conferma** (etichetta "OK"): entro `confBars` barre, una candela apre oltre la banda della barra precedente.

Installazione: Pine Editor → incolla → Salva → Aggiungi al grafico. Alert: crea un alert scegliendo l'indicatore e la condizione. Per il Pine Screener usare il plot "Stato" (3/-3 conferma, 2/-2 pre-esplosione, 1 squeeze).

## TradingView: `tradingview/BB_Squeeze_Scanner.pine`

Dashboard compatta multi-simbolo (28 cross + oro + DAX) con la stessa logica di `BB_Squeeze_PreBreakout.pine`, letta sull'ultima barra chiusa. Mostra solo i simboli attivi, ognuno come nome + fase: BREAKOUT ▲/▼ (conferma), PRE ▲/▼, SQUEEZE n (barre), PRONTO (squeeze finito), opzionalmente VICINO. Sotto la fase l'ADR % giornaliero; dettagli nel tooltip della cella.

Usa 30 richieste `request.security` (limite 40 sui piani non Professional). Le due copie della logica (indicatore e scanner) vanno tenute allineate a mano: Pine non importa file locali.
