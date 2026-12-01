#property strict
#property version   "1.00"
#property description "Quantum Sage MT5 EA: external ML, Royal Structure, and liquidity-sweep/FVG strategies."

#include <Trade/Trade.mqh>

input string InpAppBaseUrl = "";
input string InpAppApiKey = "";
input string InpApiSymbol = "";
input string InpModelEndpoint = "";
input string InpModelApiKey = "";
input string InpModelId = "quantumsage-model";

input bool   InpEnableMLCore = true;
input bool   InpEnableRoyalStructure = true;
input bool   InpEnableKyenkyenheneHybrid = true;
input bool   InpEnableSignalJournal = true;
input bool   InpRequireAppSizingProposal = true;
input bool   InpEnableLiveTrading = false;
input bool   InpEnableMT5Heartbeat = true;
input int    InpStatusHeartbeatSeconds = 30;

input double InpRiskPerTradePct = 0.50;
input double InpMaxAggregateRiskPct = 2.0;
input double InpMaxDailyDrawdownPct = 2.0;
input double InpMaxWeeklyDrawdownPct = 5.0;
input int    InpMaxConsecutiveLosses = 3;
input int    InpMaxDailyTrades = 10;
input int    InpMaxOpenPositions = 3;
input int    InpMagicNumber = 931616;
input int    InpDeviationPoints = 20;
input int    InpMaxSpreadPoints = 50;
input double InpRiskCostBufferPct = 10.0;

input int    InpAtrPeriod = 14;
input double InpAtrStopMultiplier = 2.0;
input double InpMinStopLossPips = 5.0;
input int    InpSwingLookbackBars = 40;
input int    InpSetupExpiryBars = 12;
input int    InpVolumeAverageBars = 20;
input double InpVolumeSpikeMultiplier = 2.5;
input bool   InpEnableVolumeSpikeFilter = false;
input int    InpBreakEvenPips = 20;
input bool   InpEnablePyramiding = false;
input double InpLayerLotMultiplier = 0.50;
input int    InpLayerPips1 = 30;
input int    InpLayerPips2 = 50;
input int    InpLayerPips3 = 70;
input int    InpLayerPips4 = 100;
input bool   InpEnableNewsFilter = false;
input string InpNewsCurrency1 = "";
input string InpNewsCurrency2 = "";
input int    InpNewsWindowBeforeMinutes = 30;
input int    InpNewsWindowAfterMinutes = 15;
input bool   InpBlockIfCalendarUnavailable = true;
input int    InpHttpTimeoutMs = 5000;
input double InpMinMLConfidence = 70.0;
input int    InpFeatureBars = 64;
input int    InpMaxModelSignalAgeSeconds = 300;
input int    InpMaxApiFailures = 3;
input int    InpApiCooldownMinutes = 5;

struct ModelSignal
{
   int direction;
   double confidence;
   string modelId;
   string modelVersion;
   string trainingDataThrough;
   string requestId;
   string signalTime;
};

CTrade g_trade;
int g_atrHandle = INVALID_HANDLE;
datetime g_lastBarTime = 0;
datetime g_lastEntryBarTime = 0;
datetime g_lastModelAttemptBarTime = 0;
int g_barNumber = 0;
int g_modelFailures = 0;
int g_sizingApiFailures = 0;
datetime g_modelCircuitOpenUntil = 0;
datetime g_sizingCircuitOpenUntil = 0;

bool g_royalBullActive = false;
bool g_royalBearActive = false;
double g_royalBullLow = 0.0;
double g_royalBullHigh = 0.0;
double g_royalBearLow = 0.0;
double g_royalBearHigh = 0.0;
int g_royalBullExpiry = 0;
int g_royalBearExpiry = 0;

int g_hybridDirection = 0;
int g_hybridStage = 0;
int g_hybridStartBar = 0;
double g_hybridSweepLevel = 0.0;
double g_hybridZoneLow = 0.0;
double g_hybridZoneHigh = 0.0;
int g_hybridExpiry = 0;

bool g_hasCachedModelSignal = false;
datetime g_modelSignalBarTime = 0;
datetime g_newsCheckBarTime = 0;
bool g_newsBlocked = false;
ModelSignal g_cachedModelSignal;

string Trimmed(string value)
{
   StringTrimLeft(value);
   StringTrimRight(value);
   return value;
}

string AppBaseUrl()
{
   string value = Trimmed(InpAppBaseUrl);
   while(StringLen(value) > 0 &&
         StringSubstr(value, StringLen(value) - 1, 1) == "/")
      value = StringSubstr(value, 0, StringLen(value) - 1);
   return value;
}

string EffectiveSymbol()
{
   string configured = Trimmed(InpApiSymbol);
   return configured == "" ? _Symbol : configured;
}

string TimeframeCode()
{
   if(_Period == PERIOD_MN1)
      return "MN1";
   string value = EnumToString((ENUM_TIMEFRAMES)_Period);
   if(StringFind(value, "PERIOD_") == 0)
      return StringSubstr(value, 7);
   return value;
}

string JsonEscape(string value)
{
   StringReplace(value, "\\", "\\\\");
   StringReplace(value, "\"", "\\\"");
   StringReplace(value, "\r", "\\r");
   StringReplace(value, "\n", "\\n");
   return value;
}

string IsoUtc(datetime value)
{
   MqlDateTime parts;
   TimeToStruct(value, parts);
   return StringFormat("%04d-%02d-%02dT%02d:%02d:%02dZ",
                       parts.year, parts.mon, parts.day,
                       parts.hour, parts.min, parts.sec);
}

datetime BrokerTimeToUtc(datetime value)
{
   return value + (TimeGMT() - TimeTradeServer());
}

string ServerDayKey(datetime value)
{
   MqlDateTime parts;
   TimeToStruct(value, parts);
   return StringFormat("%04d%02d%02d", parts.year, parts.mon, parts.day);
}

string GlobalKey(string suffix)
{
   return StringFormat("QS.%I64d.%d.%s", AccountInfoInteger(ACCOUNT_LOGIN),
                       InpMagicNumber, suffix);
}

string AccountGlobalKey(string suffix)
{
   return StringFormat("QS.%I64d.ACCOUNT.%s",
                       AccountInfoInteger(ACCOUNT_LOGIN), suffix);
}

double PipSize()
{
   double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   return (digits == 3 || digits == 5) ? point * 10.0 : point;
}

double PriceToPips(double distance)
{
   double pip = PipSize();
   return pip > 0.0 ? distance / pip : 0.0;
}

double NormalizePrice(double price)
{
   double tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   if(tickSize > 0.0)
      price = MathRound(price / tickSize) * tickSize;
   return NormalizeDouble(price, digits);
}

double NormalizeLotsDown(double lots)
{
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   double minimum = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maximum = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   if(step <= 0.0 || lots < minimum)
      return 0.0;
   lots = MathMin(lots, maximum);
   lots = MathFloor((lots + 1e-10) / step) * step;
   int digits = 0;
   double scaledStep = step;
   while(digits < 8 && MathAbs(scaledStep - MathRound(scaledStep)) > 1e-8)
   {
      scaledStep *= 10.0;
      digits++;
   }
   lots = NormalizeDouble(lots, digits);
   return lots >= minimum ? lots : 0.0;
}

bool ReadJsonString(const string json, const string key, string &value)
{
   string marker = "\"" + key + "\"";
   int position = StringFind(json, marker);
   if(position < 0)
      return false;
   position = StringFind(json, ":", position + StringLen(marker));
   if(position < 0)
      return false;
   position++;
   while(position < StringLen(json) && StringGetCharacter(json, position) <= 32)
      position++;
   if(position >= StringLen(json) || StringGetCharacter(json, position) != '"')
      return false;
   position++;
   value = "";
   bool escaped = false;
   for(int i = position; i < StringLen(json); i++)
   {
      ushort character = StringGetCharacter(json, i);
      if(escaped)
      {
         if(character == '"' || character == '\\' || character == '/')
            value += ShortToString(character);
         else if(character == 'n')
            value += "\n";
         else if(character == 'r')
            value += "\r";
         else if(character == 't')
            value += "\t";
         escaped = false;
      }
      else if(character == '\\')
         escaped = true;
      else if(character == '"')
         return true;
      else
         value += ShortToString(character);
   }
   return false;
}
bool ReadJsonNumber(const string json, const string key, double &value)
{
   string marker = "\"" + key + "\"";
   int position = StringFind(json, marker);
   if(position < 0)
      return false;
   position = StringFind(json, ":", position + StringLen(marker));
   if(position < 0)
      return false;
   position++;
   while(position < StringLen(json) && StringGetCharacter(json, position) <= 32)
      position++;
   int end = position;
   while(end < StringLen(json))
   {
      ushort character = StringGetCharacter(json, end);
      if(character == ',' || character == '}' || character <= 32)
         break;
      end++;
   }
   if(end == position)
      return false;
   value = StringToDouble(StringSubstr(json, position, end - position));
   return MathIsValidNumber(value);
}

bool HttpRequest(const string method, const string url, const string body,
                 const string apiKey, string &response)
{
   char requestData[];
   char responseData[];
   string headers = "Content-Type: application/json\r\n";
   if(apiKey != "")
      headers += "x-api-key: " + apiKey + "\r\n";

   if(body != "")
   {
      int copied = StringToCharArray(body, requestData, 0, WHOLE_ARRAY, CP_UTF8);
      if(copied <= 1)
         return false;
      ArrayResize(requestData, copied - 1);
   }

   ResetLastError();
   int status = WebRequest(method, url, headers, InpHttpTimeoutMs,
                           requestData, responseData, headers);
   if(status < 200 || status >= 300)
   {
      PrintFormat("Quantum Sage HTTP %s failed: status=%d error=%d url=%s",
                  method, status, GetLastError(), url);
      return false;
   }
   response = CharArrayToString(responseData, 0, -1, CP_UTF8);
   return true;
}

bool SendMT5Heartbeat()
{
   if(!InpEnableMT5Heartbeat || AppBaseUrl() == "" ||
      Trimmed(InpAppApiKey) == "" || MQLInfoInteger(MQL_TESTER))
      return false;

   bool connected = TerminalInfoInteger(TERMINAL_CONNECTED) != 0 &&
                    AccountInfoInteger(ACCOUNT_LOGIN) > 0;
   string body = StringFormat("{\"connected\":%s}",
                              connected ? "true" : "false");
   string response;
   if(!HttpRequest("POST", AppBaseUrl() + "/api/mt5-status",
                   body, InpAppApiKey, response))
   {
      Print("MT5 heartbeat failed; dashboard status will expire to disconnected.");
      return false;
   }
   return true;
}

bool GetRates(MqlRates &rates[], const int requested)
{
   ArraySetAsSeries(rates, true);
   int copied = CopyRates(_Symbol, (ENUM_TIMEFRAMES)_Period, 0, requested, rates);
   return copied >= MathMin(requested, 10);
}

double CurrentAtrPrice()
{
   if(g_atrHandle == INVALID_HANDLE)
      return 0.0;
   double values[1];
   if(CopyBuffer(g_atrHandle, 0, 1, 1, values) != 1)
      return 0.0;
   return values[0];
}

double CurrentAtrPips()
{
   return PriceToPips(CurrentAtrPrice());
}

bool IsNewBar()
{
   datetime current = iTime(_Symbol, (ENUM_TIMEFRAMES)_Period, 0);
   if(current <= 0 || current == g_lastBarTime)
      return false;
   g_lastBarTime = current;
   g_barNumber++;
   return true;
}

bool IsSwingHigh(MqlRates &rates[], int index, int radius)
{
   for(int offset = 1; offset <= radius; offset++)
   {
      if(rates[index].high <= rates[index - offset].high ||
         rates[index].high <= rates[index + offset].high)
         return false;
   }
   return true;
}

bool IsSwingLow(MqlRates &rates[], int index, int radius)
{
   for(int offset = 1; offset <= radius; offset++)
   {
      if(rates[index].low >= rates[index - offset].low ||
         rates[index].low >= rates[index + offset].low)
         return false;
   }
   return true;
}

bool FindRecentSwings(MqlRates &rates[], int count, double &swingHigh, double &swingLow)
{
   swingHigh = 0.0;
   swingLow = 0.0;
   int last = MathMin(count - 3, InpSwingLookbackBars);
   for(int i = 3; i <= last; i++)
   {
      if(swingHigh == 0.0 && IsSwingHigh(rates, i, 2))
         swingHigh = rates[i].high;
      if(swingLow == 0.0 && IsSwingLow(rates, i, 2))
         swingLow = rates[i].low;
      if(swingHigh > 0.0 && swingLow > 0.0)
         return true;
   }
   return swingHigh > 0.0 && swingLow > 0.0;
}

void UpdateRoyalZones(MqlRates &rates[], int count)
{
   if(g_royalBullActive && g_barNumber > g_royalBullExpiry)
      g_royalBullActive = false;
   if(g_royalBearActive && g_barNumber > g_royalBearExpiry)
      g_royalBearActive = false;

   double swingHigh, swingLow;
   if(!FindRecentSwings(rates, count, swingHigh, swingLow))
      return;

   if(rates[1].close > swingHigh)
   {
      for(int i = 2; i < MathMin(count, InpSwingLookbackBars); i++)
      {
         if(rates[i].close < rates[i].open)
         {
            g_royalBullLow = rates[i].low;
            g_royalBullHigh = rates[i].high;
            g_royalBullExpiry = g_barNumber + InpSetupExpiryBars;
            g_royalBullActive = true;
            g_royalBearActive = false;
            break;
         }
      }
   }
   else if(rates[1].close < swingLow)
   {
      for(int i = 2; i < MathMin(count, InpSwingLookbackBars); i++)
      {
         if(rates[i].close > rates[i].open)
         {
            g_royalBearLow = rates[i].low;
            g_royalBearHigh = rates[i].high;
            g_royalBearExpiry = g_barNumber + InpSetupExpiryBars;
            g_royalBearActive = true;
            g_royalBullActive = false;
            break;
         }
      }
   }
}

int RoyalRetestSignal(double &confidence)
{
   MqlTick tick;
   if(!SymbolInfoTick(_Symbol, tick))
      return 0;
   double mid = (tick.ask + tick.bid) * 0.5;
   if(g_royalBullActive && mid >= g_royalBullLow && mid <= g_royalBullHigh)
   {
      confidence = 75.0;
      return 1;
   }
   if(g_royalBearActive && mid >= g_royalBearLow && mid <= g_royalBearHigh)
   {
      confidence = 75.0;
      return -1;
   }
   return 0;
}

void UpdateHybridSetup(MqlRates &rates[], int count)
{
   if(g_hybridStage > 0 && g_barNumber > g_hybridExpiry)
   {
      g_hybridStage = 0;
      g_hybridDirection = 0;
   }

   double swingHigh, swingLow;
   if(!FindRecentSwings(rates, count, swingHigh, swingLow))
      return;

   if(g_hybridStage == 0)
   {
      if(rates[1].low < swingLow && rates[1].close > swingLow)
      {
         g_hybridDirection = 1;
         g_hybridStage = 1;
         g_hybridStartBar = g_barNumber;
         g_hybridSweepLevel = rates[1].low;
         g_hybridExpiry = g_barNumber + InpSetupExpiryBars;
      }
      else if(rates[1].high > swingHigh && rates[1].close < swingHigh)
      {
         g_hybridDirection = -1;
         g_hybridStage = 1;
         g_hybridStartBar = g_barNumber;
         g_hybridSweepLevel = rates[1].high;
         g_hybridExpiry = g_barNumber + InpSetupExpiryBars;
      }
      return;
   }

   if(g_hybridStage == 1 && g_barNumber > g_hybridStartBar)
   {
      bool bullishMss = g_hybridDirection == 1 && rates[1].close > swingHigh;
      bool bearishMss = g_hybridDirection == -1 && rates[1].close < swingLow;
      if(!bullishMss && !bearishMss)
         return;

      if(bullishMss && rates[1].low > rates[3].high)
      {
         g_hybridZoneLow = rates[3].high;
         g_hybridZoneHigh = rates[1].low;
         g_hybridStage = 2;
      }
      else if(bearishMss && rates[1].high < rates[3].low)
      {
         g_hybridZoneLow = rates[1].high;
         g_hybridZoneHigh = rates[3].low;
         g_hybridStage = 2;
      }
      else
      {
         g_hybridStage = 0;
         g_hybridDirection = 0;
      }
   }
}

int HybridRetestSignal(double &confidence)
{
   if(g_hybridStage != 2)
      return 0;
   MqlTick tick;
   if(!SymbolInfoTick(_Symbol, tick))
      return 0;
   double mid = (tick.ask + tick.bid) * 0.5;
   if(mid >= g_hybridZoneLow && mid <= g_hybridZoneHigh)
   {
      confidence = 80.0;
      return g_hybridDirection;
   }
   return 0;
}

bool IsVolumeSpike(MqlRates &rates[], int count)
{
   if(count <= InpVolumeAverageBars + 1)
      return true;
   double average = 0.0;
   for(int i = 2; i < InpVolumeAverageBars + 2; i++)
      average += (double)rates[i].tick_volume;
   average /= (double)InpVolumeAverageBars;
   return average > 0.0 &&
          (double)rates[1].tick_volume > average * InpVolumeSpikeMultiplier;
}

bool CheckCurrencyNews(const string currency, datetime now)
{
   if(currency == "")
      return false;
   MqlCalendarValue values[];
   datetime from = now - InpNewsWindowBeforeMinutes * 60;
   datetime to = now + InpNewsWindowAfterMinutes * 60;
   ResetLastError();
   int count = CalendarValueHistory(values, from, to, NULL, currency);
   if(count < 0)
   {
      PrintFormat("Economic calendar query failed for %s: %d", currency, GetLastError());
      return InpBlockIfCalendarUnavailable;
   }
   for(int i = 0; i < count; i++)
   {
      MqlCalendarEvent event;
      if(CalendarEventById(values[i].event_id, event) &&
         event.importance == CALENDAR_IMPORTANCE_HIGH)
         return true;
   }
   return false;
}

bool IsNewsWindow()
{
   string base = Trimmed(InpNewsCurrency1);
   string quote = Trimmed(InpNewsCurrency2);
   if(base == "" && StringLen(_Symbol) >= 6)
      base = StringSubstr(_Symbol, 0, 3);
   if(quote == "" && StringLen(_Symbol) >= 6)
      quote = StringSubstr(_Symbol, 3, 3);
   if(base == "" && quote == "")
      return InpBlockIfCalendarUnavailable;
   datetime now = TimeTradeServer();
   return (base != "" && CheckCurrencyNews(base, now)) ||
          (quote != "" && CheckCurrencyNews(quote, now));
}

bool NewsFilterBlocks()
{
   if(!InpEnableNewsFilter)
      return false;
   if(g_newsCheckBarTime != g_lastBarTime)
   {
      g_newsCheckBarTime = g_lastBarTime;
      g_newsBlocked = IsNewsWindow();
   }
   return g_newsBlocked;
}

bool GetModelSignal(ModelSignal &signal, MqlRates &rates[], int count)
{
   signal.direction = 0;
   signal.confidence = 0.0;
   if(Trimmed(InpModelEndpoint) == "" || count < 10)
      return false;
   datetime closedBarTime = BrokerTimeToUtc(rates[0].time);
   datetime now = TimeGMT();
   if(closedBarTime > now ||
      now - closedBarTime > InpMaxModelSignalAgeSeconds)
   {
      Print("ML inference skipped: latest closed-bar signal is stale or future-dated.");
      return false;
   }
   signal.signalTime = IsoUtc(closedBarTime);
   signal.requestId = StringFormat("%s-%s-%I64d",
                                   EffectiveSymbol(), TimeframeCode(),
                                   (long)closedBarTime);

   double rsi = 50.0;
   int rsiHandle = iRSI(_Symbol, (ENUM_TIMEFRAMES)_Period, 14, PRICE_CLOSE);
   if(rsiHandle != INVALID_HANDLE)
   {
      double rsiBuffer[1];
      if(CopyBuffer(rsiHandle, 0, 1, 1, rsiBuffer) == 1)
         rsi = rsiBuffer[0];
      IndicatorRelease(rsiHandle);
   }

   double atrPips = CurrentAtrPips();
   string request = StringFormat(
      "{\"requestId\":\"%s\",\"modelId\":\"%s\",\"symbol\":\"%s\","
      "\"timeframe\":\"%s\",\"signalTime\":\"%s\","
      "\"features\":{\"close\":%.10f,"
      "\"rsi14\":%.4f,\"atr14Pips\":%.4f,\"tickVolume\":%I64d,"
      "\"bars\":[",
      JsonEscape(signal.requestId), JsonEscape(InpModelId),
      JsonEscape(EffectiveSymbol()), JsonEscape(TimeframeCode()),
      signal.signalTime, rates[1].close, rsi, atrPips, rates[1].tick_volume);

   int bars = MathMin(count, MathMax(10, InpFeatureBars));
   for(int i = bars; i >= 1; i--)
   {
      if(i != bars)
         request += ",";
      request += StringFormat("{\"time\":\"%s\",\"open\":%.10f,"
                              "\"high\":%.10f,\"low\":%.10f,"
                              "\"close\":%.10f,\"volume\":%I64d}",
                              IsoUtc(BrokerTimeToUtc(rates[i].time)), rates[i].open,
                              rates[i].high, rates[i].low, rates[i].close,
                              rates[i].tick_volume);
   }
   request += "]}}";

   string response;
   if(!HttpRequest("POST", InpModelEndpoint, request, InpModelApiKey, response))
      return false;

   string direction;
   if(!ReadJsonString(response, "signal", direction) ||
      !ReadJsonNumber(response, "confidence", signal.confidence) ||
      !ReadJsonString(response, "modelId", signal.modelId) ||
      !ReadJsonString(response, "modelVersion", signal.modelVersion) ||
      !ReadJsonString(response, "trainingDataThrough", signal.trainingDataThrough))
   {
      Print("ML inference response is missing required fields.");
      return false;
   }
   string responseRequestId;
   string responseSignalTime;
   if(!ReadJsonString(response, "requestId", responseRequestId) ||
      !ReadJsonString(response, "signalTime", responseSignalTime) ||
      responseRequestId != signal.requestId ||
      responseSignalTime != signal.signalTime ||
      signal.modelId != InpModelId)
   {
      Print("ML inference response is stale or does not match the requested model/bar.");
      return false;
   }

   if(direction == "Buy")
      signal.direction = 1;
   else if(direction == "Sell")
      signal.direction = -1;
   else if(direction != "Hold")
   {
      PrintFormat("ML inference returned an unsupported signal: %s", direction);
      return false;
   }

   if(signal.confidence < 0.0 || signal.confidence > 100.0)
      return false;
   return true;
}

bool JournalModelSignal(const ModelSignal &signal, const double entryPrice,
                        const datetime signalTime)
{
   if(!InpEnableSignalJournal)
      return true;
   if(AppBaseUrl() == "" || Trimmed(InpAppApiKey) == "")
      return false;

   string direction = signal.direction > 0 ? "Buy" :
                      signal.direction < 0 ? "Sell" : "Hold";
   string id = signal.requestId + "-" + signal.modelVersion;
   string request = StringFormat(
      "{\"signalId\":\"%s\",\"modelId\":\"%s\",\"modelVersion\":\"%s\","
      "\"symbol\":\"%s\",\"timeframe\":\"%s\",\"signal\":\"%s\","
      "\"confidence\":%.4f,\"signalTime\":\"%s\","
      "\"trainingDataThrough\":\"%s\",\"entryPrice\":%.10f}",
      JsonEscape(id), JsonEscape(signal.modelId),
      JsonEscape(signal.modelVersion), JsonEscape(EffectiveSymbol()),
      JsonEscape(TimeframeCode()), direction, signal.confidence,
      IsoUtc(signalTime), JsonEscape(signal.trainingDataThrough), entryPrice);

   string response;
   return HttpRequest("POST", AppBaseUrl() + "/api/ml-signals",
                      request, InpAppApiKey, response);
}

int CachedModelDirection(MqlRates &rates[], int count, double &confidence)
{
   datetime barTime = rates[1].time;
   if(g_hasCachedModelSignal && g_modelSignalBarTime == barTime)
   {
      confidence = g_cachedModelSignal.confidence;
      return g_cachedModelSignal.direction;
   }

   if(g_lastModelAttemptBarTime == barTime)
      return 0;
   g_lastModelAttemptBarTime = barTime;
   g_hasCachedModelSignal = false;
   if(g_modelCircuitOpenUntil > TimeGMT())
   {
      Print("ML inference circuit is open; technical strategies remain available.");
      return 0;
   }
   if(g_modelCircuitOpenUntil > 0)
   {
      g_modelCircuitOpenUntil = 0;
      g_modelFailures = 0;
   }

   ModelSignal signal;
   if(!GetModelSignal(signal, rates, count))
   {
      g_modelFailures++;
      if(g_modelFailures >= InpMaxApiFailures)
      {
         g_modelCircuitOpenUntil = TimeGMT() + InpApiCooldownMinutes * 60;
         PrintFormat("ML inference circuit opened for %d minutes after repeated failures.",
                     InpApiCooldownMinutes);
      }
      return 0;
   }

   if(signal.direction != 0 && signal.confidence < InpMinMLConfidence)
      signal.direction = 0;

   MqlTick tick;
   double price = SymbolInfoTick(_Symbol, tick) ?
                  (signal.direction > 0 ? tick.ask : tick.bid) : rates[1].close;
   datetime signalTime = BrokerTimeToUtc(rates[0].time);
   if(!JournalModelSignal(signal, price, signalTime))
   {
      Print("ML signal was not journaled; rejecting it.");
      g_modelFailures++;
      if(g_modelFailures >= InpMaxApiFailures)
      {
         g_modelCircuitOpenUntil = TimeGMT() + InpApiCooldownMinutes * 60;
         PrintFormat("ML signal circuit opened for %d minutes after repeated journaling failures.",
                     InpApiCooldownMinutes);
      }
      return 0;
   }

   g_modelFailures = 0;
   g_modelCircuitOpenUntil = 0;
   g_cachedModelSignal = signal;
   g_modelSignalBarTime = barTime;
   g_hasCachedModelSignal = true;
   confidence = signal.confidence;
   return signal.direction;
}

int CombinedSignal(MqlRates &rates[], int count, double &confidence,
                   string &strategyName)
{
   int direction = 0;
   double totalConfidence = 0.0;
   int votes = 0;
   bool conflict = false;
   string singleStrategy = "";

   if(InpEnableMLCore)
   {
      double score = 0.0;
      int candidate = CachedModelDirection(rates, count, score);
      if(candidate != 0)
      {
         direction = candidate;
         totalConfidence += score;
         votes++;
         singleStrategy = "ML";
      }
   }

   if(InpEnableRoyalStructure)
   {
      double score = 0.0;
      int candidate = RoyalRetestSignal(score);
      if(candidate != 0)
      {
         if(direction != 0 && direction != candidate)
            conflict = true;
         direction = candidate;
         totalConfidence += score;
         votes++;
         if(votes == 1)
            singleStrategy = "Royal";
      }
   }

   if(InpEnableKyenkyenheneHybrid)
   {
      double score = 0.0;
      int candidate = HybridRetestSignal(score);
      if(candidate != 0)
      {
         if(direction != 0 && direction != candidate)
            conflict = true;
         direction = candidate;
         totalConfidence += score;
         votes++;
         if(votes == 1)
            singleStrategy = "Hybrid";
      }
   }

   if(votes == 0 || conflict)
      return 0;
   confidence = totalConfidence / votes;
   strategyName = votes > 1 ? "Consensus" : singleStrategy;
   return direction;
}

datetime StartOfDay(datetime now)
{
   MqlDateTime parts;
   TimeToStruct(now, parts);
   parts.hour = 0;
   parts.min = 0;
   parts.sec = 0;
   return StructToTime(parts);
}

datetime StartOfWeek(datetime now)
{
   MqlDateTime parts;
   TimeToStruct(now, parts);
   int daysFromMonday = (parts.day_of_week + 6) % 7;
   datetime today = StartOfDay(now);
   return today - daysFromMonday * 86400;
}

double AccountNetDealsSince(datetime from)
{
   if(!HistorySelect(from, TimeTradeServer()))
      return 0.0;
   double total = 0.0;
   for(int i = 0; i < HistoryDealsTotal(); i++)
   {
      ulong ticket = HistoryDealGetTicket(i);
      if(ticket == 0)
         continue;
      total += HistoryDealGetDouble(ticket, DEAL_PROFIT);
      total += HistoryDealGetDouble(ticket, DEAL_SWAP);
      total += HistoryDealGetDouble(ticket, DEAL_COMMISSION);
      total += HistoryDealGetDouble(ticket, DEAL_FEE);
   }
   return total;
}

double PeriodStartEquity(datetime periodStart, string periodKey)
{
   string key = AccountGlobalKey(periodKey + "." + ServerDayKey(periodStart));
   if(GlobalVariableCheck(key))
      return GlobalVariableGet(key);
   double startEquity = AccountInfoDouble(ACCOUNT_BALANCE) -
                        AccountNetDealsSince(periodStart);
   if(startEquity <= 0.0)
      startEquity = AccountInfoDouble(ACCOUNT_EQUITY);
   GlobalVariableSet(key, startEquity);
   return startEquity;
}

int ConsecutiveLosses()
{
   if(!HistorySelect(0, TimeTradeServer()))
      return 0;
   int losses = 0;
   for(int i = HistoryDealsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = HistoryDealGetTicket(i);
      if(ticket == 0)
         continue;
      if(HistoryDealGetInteger(ticket, DEAL_MAGIC) != InpMagicNumber)
         continue;
      long entry = HistoryDealGetInteger(ticket, DEAL_ENTRY);
      if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY)
         continue;
      long type = HistoryDealGetInteger(ticket, DEAL_TYPE);
      if(type != DEAL_TYPE_BUY && type != DEAL_TYPE_SELL)
         continue;
      double net = HistoryDealGetDouble(ticket, DEAL_PROFIT) +
                   HistoryDealGetDouble(ticket, DEAL_SWAP) +
                   HistoryDealGetDouble(ticket, DEAL_COMMISSION) +
                   HistoryDealGetDouble(ticket, DEAL_FEE);
      if(net < 0.0)
         losses++;
      else if(net > 0.0)
         break;
   }
   return losses;
}

int TradesOpenedToday()
{
   if(!HistorySelect(StartOfDay(TimeTradeServer()), TimeTradeServer()))
      return InpMaxDailyTrades;
   int count = 0;
   for(int i = 0; i < HistoryDealsTotal(); i++)
   {
      ulong ticket = HistoryDealGetTicket(i);
      if(ticket == 0)
         continue;
      if(HistoryDealGetInteger(ticket, DEAL_MAGIC) == InpMagicNumber &&
         HistoryDealGetInteger(ticket, DEAL_ENTRY) == DEAL_ENTRY_IN)
         count++;
   }
   return count;
}

bool RiskLimitsAllowEntry()
{
   datetime now = TimeTradeServer();
   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   double dayStart = PeriodStartEquity(StartOfDay(now), "DAY");
   double weekStart = PeriodStartEquity(StartOfWeek(now), "WEEK");
   if(dayStart > 0.0 &&
      ((dayStart - equity) / dayStart * 100.0) >= InpMaxDailyDrawdownPct)
   {
      Print("Daily equity drawdown limit reached; entries halted.");
      return false;
   }
   if(weekStart > 0.0 &&
      ((weekStart - equity) / weekStart * 100.0) >= InpMaxWeeklyDrawdownPct)
   {
      Print("Weekly equity drawdown limit reached; entries halted.");
      return false;
   }
   if(ConsecutiveLosses() >= InpMaxConsecutiveLosses)
   {
      Print("Consecutive-loss limit reached; entries halted.");
      return false;
   }
   if(TradesOpenedToday() >= InpMaxDailyTrades)
   {
      Print("Daily trade limit reached; entries halted.");
      return false;
   }
   return true;
}

int ManagedOpenPositions()
{
   int count = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket))
         continue;
      if(PositionGetInteger(POSITION_MAGIC) == InpMagicNumber)
         count++;
   }
   return count;
}

double ExistingWorstCaseRisk()
{
   double total = 0.0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket))
         continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagicNumber)
         continue;
      double stop = PositionGetDouble(POSITION_SL);
      if(stop <= 0.0)
         return DBL_MAX;
      ENUM_POSITION_TYPE side = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      ENUM_ORDER_TYPE orderType = side == POSITION_TYPE_BUY ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
      double risk = 0.0;
      if(!OrderCalcProfit(orderType, PositionGetString(POSITION_SYMBOL),
                          PositionGetDouble(POSITION_VOLUME),
                          PositionGetDouble(POSITION_PRICE_OPEN), stop, risk))
         return DBL_MAX;
      total += MathAbs(risk);
   }
   return total;
}

double LossPerLotAtStop(double entry, double stop, int direction)
{
   ENUM_ORDER_TYPE side = direction > 0 ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double result = 0.0;
   if(!OrderCalcProfit(side, _Symbol, 1.0, entry, stop, result))
      return 0.0;
   return MathAbs(result);
}

bool AppSizingProposal(int direction, double confidence, double entry,
                       double stopLossPips, double effectivePipValue,
                       double &lots)
{
   lots = 0.0;
   if(Trimmed(InpAppBaseUrl) == "")
   {
      if(InpRequireAppSizingProposal)
         return false;
      lots = AccountInfoDouble(ACCOUNT_EQUITY) * InpRiskPerTradePct / 100.0 /
             (stopLossPips * effectivePipValue);
      return lots > 0.0;
   }
   if(g_sizingCircuitOpenUntil > TimeGMT())
   {
      Print("App sizing circuit is open; rejecting entry until cooldown expires.");
      return false;
   }
   if(g_sizingCircuitOpenUntil > 0)
   {
      g_sizingCircuitOpenUntil = 0;
      g_sizingApiFailures = 0;
   }

   string side = direction > 0 ? "Buy" : "Sell";
   string body = StringFormat(
      "{\"pair\":\"%s\",\"direction\":\"%s\",\"entryPrice\":%.10f,"
      "\"accountBalance\":%.2f,\"stopLossPips\":%.4f,"
      "\"pipValuePerLot\":%.8f,\"riskPerTradePct\":%.4f,"
      "\"confidence\":%.2f,\"applyVolatilityAdjustment\":false,"
      "\"layerConfig\":{\"layers\":1,\"spacingPips\":0}}",
      JsonEscape(EffectiveSymbol()), side, entry,
      AccountInfoDouble(ACCOUNT_EQUITY), stopLossPips,
      effectivePipValue, InpRiskPerTradePct, confidence);
   string response;
   if(!HttpRequest("POST", AppBaseUrl() + "/api/place-order",
                   body, "", response))
   {
      g_sizingApiFailures++;
      if(g_sizingApiFailures >= InpMaxApiFailures)
      {
         g_sizingCircuitOpenUntil = TimeGMT() + InpApiCooldownMinutes * 60;
         PrintFormat("App sizing circuit opened for %d minutes after repeated failures.",
                     InpApiCooldownMinutes);
      }
      return false;
   }

   double resultLots = 0.0;
   if(!ReadJsonNumber(response, "baseLots", resultLots) || resultLots <= 0.0)
   {
      g_sizingApiFailures++;
      if(g_sizingApiFailures >= InpMaxApiFailures)
      {
         g_sizingCircuitOpenUntil = TimeGMT() + InpApiCooldownMinutes * 60;
         PrintFormat("App sizing circuit opened for %d minutes after invalid responses.",
                     InpApiCooldownMinutes);
      }
      return false;
   }
   g_sizingApiFailures = 0;
   g_sizingCircuitOpenUntil = 0;
   lots = resultLots;
   return true;
}

double TierRatio(int tier, double confidence)
{
   if(confidence >= 90.0)
      return tier == 1 ? 1.2 : tier == 2 ? 2.0 : 5.0;
   if(confidence >= 75.0)
      return tier == 1 ? 1.0 : tier == 2 ? 1.5 : 3.0;
   return tier == 1 ? 0.8 : tier == 2 ? 1.2 : 2.0;
}

bool PlaceEntry(int direction, double confidence, string strategy,
                double requestedRiskPct = -1.0, double stopOverride = 0.0)
{
   MqlTick tick;
   if(!SymbolInfoTick(_Symbol, tick))
   {
      Print("Entry blocked: current broker quote is unavailable.");
      return false;
   }
   double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   if(point <= 0.0)
   {
      Print("Entry blocked: broker reports an invalid symbol point size.");
      return false;
   }
   double spreadPoints = (tick.ask - tick.bid) / point;
   if(spreadPoints > InpMaxSpreadPoints)
   {
      PrintFormat("Entry blocked: spread %.1f points exceeds the %.1f-point limit.",
                  spreadPoints, (double)InpMaxSpreadPoints);
      return false;
   }

   double atr = CurrentAtrPrice();
   double pip = PipSize();
   if(atr <= 0.0 || pip <= 0.0)
   {
      Print("Entry blocked: ATR or symbol pip-size calculation is unavailable.");
      return false;
   }
   double entry = direction > 0 ? tick.ask : tick.bid;
   double stopPips = MathMax(InpMinStopLossPips,
                             atr / pip * InpAtrStopMultiplier);
   double stop = stopOverride > 0.0 ? stopOverride :
                 entry - direction * stopPips * pip;
   stop = NormalizePrice(stop);
   stopPips = MathAbs(entry - stop) / pip;
   if(stopPips <= 0.0)
   {
      Print("Entry blocked: stop-loss distance is invalid.");
      return false;
   }

   double brokerMinDistance =
      (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * point;
   double stopReference = direction > 0 ? tick.bid : tick.ask;
   if((direction > 0 && stopReference - stop < brokerMinDistance) ||
      (direction < 0 && stop - stopReference < brokerMinDistance))
   {
      Print("Entry blocked: stop-loss violates the broker stops-level distance.");
      return false;
   }

   double lossPerLot = LossPerLotAtStop(entry, stop, direction);
   if(lossPerLot <= 0.0)
   {
      Print("Entry blocked: OrderCalcProfit could not estimate one-lot stop loss.");
      return false;
   }
   double effectivePipValue = lossPerLot / stopPips;
   double lots = 0.0;
   if(requestedRiskPct > 0.0)
   {
      lots = AccountInfoDouble(ACCOUNT_EQUITY) * requestedRiskPct / 100.0 /
             lossPerLot;
   }
   else if(!AppSizingProposal(direction, confidence, entry, stopPips,
                              effectivePipValue, lots))
   {
      Print("No valid app sizing proposal; rejecting entry.");
      return false;
   }
   lots = NormalizeLotsDown(lots);
   if(lots <= 0.0)
   {
      Print("Entry blocked: calculated volume is below the broker minimum or invalid.");
      return false;
   }

   double candidateRisk = lots * lossPerLot *
                          (1.0 + InpRiskCostBufferPct / 100.0);
   double riskCap = AccountInfoDouble(ACCOUNT_EQUITY) *
                    InpMaxAggregateRiskPct / 100.0;
   double existingRisk = ExistingWorstCaseRisk();
   if(existingRisk == DBL_MAX || existingRisk + candidateRisk > riskCap)
   {
      PrintFormat("Entry blocked by aggregate risk: open=%.2f new=%.2f cap=%.2f",
                  existingRisk, candidateRisk, riskCap);
      return false;
   }

   double takeProfit = NormalizePrice(
      entry + direction * stopPips * TierRatio(3, confidence) * pip);
   double takeProfitReference = direction > 0 ? tick.bid : tick.ask;
   if((direction > 0 && takeProfit - takeProfitReference < brokerMinDistance) ||
      (direction < 0 && takeProfitReference - takeProfit < brokerMinDistance))
   {
      Print("Entry blocked: take-profit violates the broker stops-level distance.");
      return false;
   }
   string comment = StringFormat("QS-%s", strategy);
   bool sent = direction > 0 ?
               g_trade.Buy(lots, _Symbol, 0.0, stop, takeProfit, comment) :
               g_trade.Sell(lots, _Symbol, 0.0, stop, takeProfit, comment);
   if(!sent)
   {
      PrintFormat("Order rejected: retcode=%u %s",
                  g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription());
      return false;
   }
   uint retcode = g_trade.ResultRetcode();
   if(retcode != TRADE_RETCODE_DONE &&
      retcode != TRADE_RETCODE_DONE_PARTIAL &&
      retcode != TRADE_RETCODE_PLACED)
   {
      PrintFormat("Order was not accepted: retcode=%u %s",
                  retcode, g_trade.ResultRetcodeDescription());
      return false;
   }

   PrintFormat("Opened %s %s %.2f lots at %.5f, SL %.5f, TP %.5f, risk %.2f",
               strategy, direction > 0 ? "BUY" : "SELL", lots, entry,
               stop, takeProfit, candidateRisk);
   return true;
}

string PositionStateKey(ulong identifier, string state)
{
   return GlobalKey(StringFormat("%I64u.%s", identifier, state));
}

bool StateAlreadySet(ulong identifier, string state)
{
   return GlobalVariableCheck(PositionStateKey(identifier, state));
}

bool ClosePartial(ulong ticket, double volume)
{
   if(!g_trade.PositionClosePartial(ticket, volume, InpDeviationPoints))
   {
      PrintFormat("Partial close request failed: %s",
                  g_trade.ResultRetcodeDescription());
      return false;
   }
   uint retcode = g_trade.ResultRetcode();
   if(retcode != TRADE_RETCODE_DONE &&
      retcode != TRADE_RETCODE_DONE_PARTIAL)
   {
      PrintFormat("Partial close was not accepted: retcode=%u %s",
                  retcode, g_trade.ResultRetcodeDescription());
      return false;
   }
   return true;
}

void SetPositionState(ulong identifier, string state)
{
   GlobalVariableSet(PositionStateKey(identifier, state), 1.0);
}

void ManagePositions()
{
   MqlTick tick;
   if(!SymbolInfoTick(_Symbol, tick))
      return;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket) ||
         PositionGetString(POSITION_SYMBOL) != _Symbol ||
         PositionGetInteger(POSITION_MAGIC) != InpMagicNumber)
         continue;

      ulong identifier = (ulong)PositionGetInteger(POSITION_IDENTIFIER);
      ENUM_POSITION_TYPE side = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      int direction = side == POSITION_TYPE_BUY ? 1 : -1;
      double open = PositionGetDouble(POSITION_PRICE_OPEN);
      double current = direction > 0 ? tick.bid : tick.ask;
      double profitPips = direction * (current - open) / PipSize();
      double stop = PositionGetDouble(POSITION_SL);
      double take = PositionGetDouble(POSITION_TP);
      string initialRiskKey = PositionStateKey(identifier, "INITIAL_RISK");
      string initialVolumeKey = PositionStateKey(identifier, "INITIAL_VOLUME");
      if(!GlobalVariableCheck(initialRiskKey) && stop > 0.0)
         GlobalVariableSet(initialRiskKey, MathAbs(open - stop) / PipSize());
      if(!GlobalVariableCheck(initialVolumeKey))
         GlobalVariableSet(initialVolumeKey, PositionGetDouble(POSITION_VOLUME));
      double threshold = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) *
                         SymbolInfoDouble(_Symbol, SYMBOL_POINT);

      if(profitPips >= InpBreakEvenPips)
      {
         double breakeven = NormalizePrice(open);
         bool improves = direction > 0 ?
                         (stop == 0.0 || breakeven > stop) :
                         (stop == 0.0 || breakeven < stop);
         bool distanceOk = direction > 0 ?
                           current - breakeven >= threshold :
                           breakeven - current >= threshold;
         if(improves && distanceOk &&
            !g_trade.PositionModify(ticket, breakeven, take))
            PrintFormat("Breakeven modification failed: %s",
                        g_trade.ResultRetcodeDescription());
      }

      double slPips = GlobalVariableCheck(initialRiskKey) ?
                      GlobalVariableGet(initialRiskKey) : 0.0;
      if(slPips <= 0.0)
         continue;

      bool hedgingAccount =
         AccountInfoInteger(ACCOUNT_MARGIN_MODE) == ACCOUNT_MARGIN_MODE_RETAIL_HEDGING;
      if(hedgingAccount &&
         profitPips >= slPips * TierRatio(1, 75.0) &&
         !StateAlreadySet(identifier, "TP1"))
      {
         double initialVolume = GlobalVariableGet(initialVolumeKey);
         double volume = NormalizeLotsDown(initialVolume * 0.30);
         double remaining = PositionGetDouble(POSITION_VOLUME) - volume;
         if(volume > 0.0 && remaining >= SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN) &&
            ClosePartial(ticket, volume))
            SetPositionState(identifier, "TP1");
         else if(volume <= 0.0)
            SetPositionState(identifier, "TP1");
      }

      if(hedgingAccount &&
         profitPips >= slPips * TierRatio(2, 75.0) &&
         !StateAlreadySet(identifier, "TP2"))
      {
         double initialVolume = GlobalVariableGet(initialVolumeKey);
         double volume = NormalizeLotsDown(initialVolume * 0.40);
         double remaining = PositionGetDouble(POSITION_VOLUME) - volume;
         if(volume > 0.0 && remaining >= SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN) &&
            ClosePartial(ticket, volume))
            SetPositionState(identifier, "TP2");
         else if(volume <= 0.0)
            SetPositionState(identifier, "TP2");
      }

      if(hedgingAccount && InpEnablePyramiding && InpEnableLiveTrading &&
         ManagedOpenPositions() < InpMaxOpenPositions)
      {
         int levels[4] = {InpLayerPips1, InpLayerPips2, InpLayerPips3, InpLayerPips4};
         for(int layer = 0; layer < 4; layer++)
         {
            string layerState = StringFormat("L%d", layer + 1);
            if(levels[layer] <= 0 || profitPips < levels[layer] ||
               StateAlreadySet(identifier, layerState))
               continue;
            double layerRisk = InpRiskPerTradePct * InpLayerLotMultiplier;
            double layerStop = open;
            if(PlaceEntry(direction, 75.0, layerState, layerRisk, layerStop))
               SetPositionState(identifier, layerState);
            break;
         }
      }
   }
}

int OnInit()
{
   if(InpRiskPerTradePct <= 0.0 || InpMaxAggregateRiskPct <= 0.0 ||
      InpMaxDailyTrades <= 0 || InpMaxConsecutiveLosses <= 0 ||
      InpAtrPeriod <= 0 || InpSwingLookbackBars < 10 ||
      InpMinStopLossPips <= 0.0 || InpAtrStopMultiplier <= 0.0 ||
      InpHttpTimeoutMs <= 0 || InpFeatureBars < 10 ||
      InpMaxOpenPositions <= 0 || InpMaxDailyDrawdownPct <= 0.0 ||
      InpMaxWeeklyDrawdownPct <= 0.0 || InpBreakEvenPips < 0 ||
      InpRiskCostBufferPct < 0.0 || InpSetupExpiryBars <= 0 ||
      InpVolumeAverageBars < 2 || InpVolumeSpikeMultiplier <= 0.0 ||
      InpLayerLotMultiplier <= 0.0 || InpMaxModelSignalAgeSeconds <= 0 ||
      InpMaxApiFailures <= 0 || InpApiCooldownMinutes <= 0 ||
      (InpEnableMT5Heartbeat && InpStatusHeartbeatSeconds <= 0) ||
      InpMinMLConfidence < 0.0 || InpMinMLConfidence > 100.0)
      return INIT_PARAMETERS_INCORRECT;

   if(AccountInfoInteger(ACCOUNT_MARGIN_MODE) != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
      Print("Netting account detected: partial exits and pyramiding are disabled; broker TP remains active.");
   if(InpEnableMLCore && Trimmed(InpModelEndpoint) == "")
      Print("ML Core is enabled but InpModelEndpoint is empty; ML signals will fail closed.");
   if(InpEnableSignalJournal &&
      (AppBaseUrl() == "" || Trimmed(InpAppApiKey) == ""))
      Print("Signal journaling is enabled but app URL/API key is incomplete; ML signals will fail closed.");
   if(InpRequireAppSizingProposal && AppBaseUrl() == "")
      Print("App sizing is required but InpAppBaseUrl is empty; entries will be rejected.");
   if(!InpEnableLiveTrading)
      Print("Order submission is disabled. Enable only for a controlled tester or demo session.");
   if(InpEnableMT5Heartbeat &&
      (AppBaseUrl() == "" || Trimmed(InpAppApiKey) == ""))
      Print("MT5 heartbeat is enabled but app URL/API key is incomplete; dashboard will show disconnected.");

   g_trade.SetExpertMagicNumber(InpMagicNumber);
   g_trade.SetDeviationInPoints(InpDeviationPoints);
   g_trade.SetTypeFillingBySymbol(_Symbol);
   g_atrHandle = iATR(_Symbol, (ENUM_TIMEFRAMES)_Period, InpAtrPeriod);
   if(g_atrHandle == INVALID_HANDLE)
      return INIT_FAILED;

   g_lastBarTime = iTime(_Symbol, (ENUM_TIMEFRAMES)_Period, 0);
   if(InpEnableMT5Heartbeat)
   {
      if(EventSetTimer(InpStatusHeartbeatSeconds))
         SendMT5Heartbeat();
      else
         PrintFormat("Could not start MT5 status timer: error=%d", GetLastError());
   }
   PrintFormat("Quantum Sage EA initialized: symbol=%s timeframe=%s live=%s",
               _Symbol, TimeframeCode(),
               InpEnableLiveTrading ? "enabled" : "disabled");
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   EventKillTimer();
   if(g_atrHandle != INVALID_HANDLE)
      IndicatorRelease(g_atrHandle);
   PrintFormat("Quantum Sage EA stopped, reason=%d", reason);
}

void OnTimer()
{
   SendMT5Heartbeat();
}

void OnTick()
{
   ManagePositions();
   bool newBar = IsNewBar();
   if(newBar)
   {
      int requested = MathMax(InpSwingLookbackBars + 5,
                              InpVolumeAverageBars + 5);
      requested = MathMax(requested, InpFeatureBars + 5);
      MqlRates rates[];
      if(!GetRates(rates, requested))
      {
         Print("Insufficient broker history; skipping signal evaluation.");
         return;
      }
      UpdateRoyalZones(rates, ArraySize(rates));
      UpdateHybridSetup(rates, ArraySize(rates));
   }

   MqlRates rates[];
   int requested = MathMax(InpSwingLookbackBars + 5,
                           InpVolumeAverageBars + 5);
   requested = MathMax(requested, InpFeatureBars + 5);
   if(!GetRates(rates, requested))
      return;

   bool blockedByVolume = InpEnableVolumeSpikeFilter &&
                          IsVolumeSpike(rates, ArraySize(rates));
   bool blockedByNews = NewsFilterBlocks();

   double confidence = 0.0;
   string strategy = "";
   int direction = CombinedSignal(rates, ArraySize(rates), confidence, strategy);
   if(blockedByVolume)
      Print("Abnormal tick volume; skipping new entry.");
   if(blockedByNews)
      Print("High-impact economic calendar event; skipping new entry.");
   if(direction == 0 || blockedByVolume || blockedByNews ||
      !InpEnableLiveTrading ||
      g_lastEntryBarTime == g_lastBarTime ||
      ManagedOpenPositions() >= InpMaxOpenPositions ||
      !RiskLimitsAllowEntry())
      return;

   g_lastEntryBarTime = g_lastBarTime;
   PlaceEntry(direction, confidence, strategy);
}
