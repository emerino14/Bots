//+------------------------------------------------------------------+
//|                                             EMA9_TrendBot.mq5    |
//|  Estrategia de tendencia basada en el cruce de cierre de vela    |
//|  M5 contra la EMA de 9 periodos, con control horario, objetivo   |
//|  diario, limite de perdida diario y maximo de entradas por dia.  |
//|  Logica identica a la version MT4 (EMA9_TrendBot.mq4).           |
//+------------------------------------------------------------------+
#property copyright "EMA9 TrendBot"
#property version   "1.00"

#include <Trade/Trade.mqh>
CTrade trade;

input group "===== Horario Operativo (hora de servidor) ====="
input int    InpStartHour               = 8;     // Hora inicio analisis/entradas
input int    InpStartMinute             = 0;     // Minuto inicio
input int    InpEndHour                 = 12;    // Hora fin analisis/entradas
input int    InpEndMinute               = 0;     // Minuto fin

input group "===== Cierre Forzoso de Posiciones ====="
input int    InpForceCloseHour          = 16;    // Hora de cierre forzoso
input int    InpForceCloseMinute        = 0;     // Minuto de cierre forzoso

input group "===== Gestion de Lotaje ====="
input bool   InpUseRiskPercent          = false; // Usar % de riesgo en vez de lote fijo
input double InpFixedLot                = 0.10;  // Lote fijo
input double InpRiskPercent             = 1.0;   // % de riesgo por operacion (si InpUseRiskPercent=true)

input group "===== Objetivo y Limite Diario ====="
input double InpDailyProfitTarget       = 50.0;  // Objetivo de ganancia diaria (0 = desactivado)
input bool   InpUseDailyLossLimit       = false; // Activar limite de perdida diaria
input double InpDailyLossLimit          = 50.0;  // Perdida maxima diaria (moneda cuenta)

input group "===== Control de Operaciones ====="
input int    InpMaxTradesPerDay         = 5;     // Maximo de entradas por dia

input group "===== Indicador ====="
input int    InpEMAPeriod               = 9;         // Periodo de la EMA
input ENUM_TIMEFRAMES InpTimeframe      = PERIOD_M5;  // Timeframe de analisis

input group "===== Filtros Anti-Ruido (opcionales) ====="
input bool   InpUseSLDistanceFilter     = false; // Activar filtro de distancia de SL
input double InpMinSLDistancePoints     = 50;    // Distancia minima de SL (puntos)
input double InpMaxSLDistancePoints     = 500;   // Distancia maxima de SL (puntos)
input bool   InpUseEMASeparationFilter  = false; // Activar filtro de separacion cierre-EMA
input double InpMinEMASeparationPoints  = 20;    // Separacion minima cierre-EMA (puntos)

input group "===== Otros ====="
input int    InpMagicNumber             = 90921;
input string InpTradeComment            = "EMA9TrendBot";
input int    InpSlippage                = 5;

int      g_emaHandle = INVALID_HANDLE;
datetime g_lastBarTime = 0;

//+------------------------------------------------------------------+
int OnInit()
{
   g_emaHandle = iMA(_Symbol, InpTimeframe, InpEMAPeriod, 0, MODE_EMA, PRICE_CLOSE);
   if(g_emaHandle == INVALID_HANDLE)
   {
      Print("Error creando el handle de la EMA");
      return INIT_FAILED;
   }

   trade.SetExpertMagicNumber(InpMagicNumber);
   trade.SetDeviationInPoints(InpSlippage);
   trade.SetTypeFilling(GetFillingType());

   g_lastBarTime = 0;

   if(InpEndHour*60+InpEndMinute <= InpStartHour*60+InpStartMinute)
      Print("Advertencia: la hora de fin de ventana operativa es <= a la hora de inicio.");
   Print("EMA9_TrendBot inicializado. Ventana: ", InpStartHour, ":", InpStartMinute,
         " - ", InpEndHour, ":", InpEndMinute, " | Cierre forzoso: ",
         InpForceCloseHour, ":", InpForceCloseMinute);

   return(INIT_SUCCEEDED);
}

void OnDeinit(const int reason)
{
   if(g_emaHandle != INVALID_HANDLE)
      IndicatorRelease(g_emaHandle);
}

//+------------------------------------------------------------------+
void OnTick()
{
   ManageDailyLimits();
   if(IsDailyLimitReached())
      return;

   ForceCloseCheck();

   datetime curBarTime = iTime(_Symbol, InpTimeframe, 0);
   if(curBarTime != g_lastBarTime)
   {
      g_lastBarTime = curBarTime;
      ProcessNewBar();
   }
}

//+------------------------------------------------------------------+
ENUM_ORDER_TYPE_FILLING GetFillingType()
{
   long filling = SymbolInfoInteger(_Symbol, SYMBOL_FILLING_MODE);
   if((filling & SYMBOL_FILLING_FOK) != 0) return ORDER_FILLING_FOK;
   if((filling & SYMBOL_FILLING_IOC) != 0) return ORDER_FILLING_IOC;
   return ORDER_FILLING_RETURN;
}

double GetEMA(int shift)
{
   double buf[];
   ArraySetAsSeries(buf, true);
   if(CopyBuffer(g_emaHandle, 0, shift, 1, buf) <= 0)
      return 0.0;
   return buf[0];
}

//+------------------------------------------------------------------+
//| Inicio (00:00) del dia de servidor actual                        |
//+------------------------------------------------------------------+
datetime TodayStart()
{
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   dt.hour = 0; dt.min = 0; dt.sec = 0;
   return StructToTime(dt);
}

bool IsWithinTradingWindow()
{
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   int nowMin   = dt.hour*60 + dt.min;
   int startMin = InpStartHour*60 + InpStartMinute;
   int endMin   = InpEndHour*60 + InpEndMinute;
   return (nowMin >= startMin && nowMin < endMin);
}

bool IsForceCloseTimeReached()
{
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   int nowMin   = dt.hour*60 + dt.min;
   int forceMin = InpForceCloseHour*60 + InpForceCloseMinute;
   return (nowMin >= forceMin);
}

void ForceCloseCheck()
{
   if(!IsForceCloseTimeReached())
      return;
   ulong ticket; ENUM_POSITION_TYPE type;
   if(HasOpenPosition(ticket, type))
      ClosePosition("Cierre forzoso por horario");
}

//+------------------------------------------------------------------+
//| Profit realizado hoy (deals cerrados, symbol+magic)               |
//+------------------------------------------------------------------+
double GetTodayRealizedProfit()
{
   double sum = 0.0;
   datetime todayStart = TodayStart();
   if(!HistorySelect(todayStart, TimeCurrent()))
      return 0.0;
   int total = HistoryDealsTotal();
   for(int i = 0; i < total; i++)
   {
      ulong ticket = HistoryDealGetTicket(i);
      if(ticket == 0) continue;
      if(HistoryDealGetString(ticket, DEAL_SYMBOL) != _Symbol) continue;
      if((long)HistoryDealGetInteger(ticket, DEAL_MAGIC) != InpMagicNumber) continue;
      sum += HistoryDealGetDouble(ticket, DEAL_PROFIT)
           + HistoryDealGetDouble(ticket, DEAL_SWAP)
           + HistoryDealGetDouble(ticket, DEAL_COMMISSION);
   }
   return sum;
}

double GetOpenFloatingProfit()
{
   double sum = 0.0;
   for(int i = PositionsTotal()-1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(!PositionSelectByTicket(ticket)) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((long)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      sum += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
   }
   return sum;
}

int GetTodayTradeCount()
{
   int count = 0;
   datetime todayStart = TodayStart();
   if(!HistorySelect(todayStart, TimeCurrent()))
      return 0;
   int total = HistoryDealsTotal();
   for(int i = 0; i < total; i++)
   {
      ulong ticket = HistoryDealGetTicket(i);
      if(ticket == 0) continue;
      if(HistoryDealGetString(ticket, DEAL_SYMBOL) != _Symbol) continue;
      if((long)HistoryDealGetInteger(ticket, DEAL_MAGIC) != InpMagicNumber) continue;
      if((ENUM_DEAL_ENTRY)HistoryDealGetInteger(ticket, DEAL_ENTRY) != DEAL_ENTRY_IN) continue;
      count++;
   }
   return count;
}

bool IsDailyLimitReached()
{
   double todayTotal = GetTodayRealizedProfit() + GetOpenFloatingProfit();
   if(InpDailyProfitTarget > 0 && todayTotal >= InpDailyProfitTarget) return true;
   if(InpUseDailyLossLimit && InpDailyLossLimit > 0 && todayTotal <= -InpDailyLossLimit) return true;
   return false;
}

void ManageDailyLimits()
{
   ulong ticket; ENUM_POSITION_TYPE type;
   if(IsDailyLimitReached() && HasOpenPosition(ticket, type))
      ClosePosition("Objetivo/limite diario alcanzado");
}

//+------------------------------------------------------------------+
bool HasOpenPosition(ulong &outTicket, ENUM_POSITION_TYPE &outType)
{
   for(int i = PositionsTotal()-1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(!PositionSelectByTicket(ticket)) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((long)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      outTicket = ticket;
      outType   = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      return true;
   }
   return false;
}

bool HasOpenPosition()
{
   ulong ticket; ENUM_POSITION_TYPE type;
   return HasOpenPosition(ticket, type);
}

void ClosePosition(string reason)
{
   ulong ticket; ENUM_POSITION_TYPE type;
   while(HasOpenPosition(ticket, type))
   {
      if(!trade.PositionClose(ticket, InpSlippage))
      {
         Print("Error al cerrar posicion #", ticket, ": ", trade.ResultRetcodeDescription());
         break;
      }
      Print("Posicion cerrada. Motivo: ", reason);
   }
}

//+------------------------------------------------------------------+
double NormalizeLot(double lot)
{
   double minLot  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxLot  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double lotStep = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(lotStep <= 0) lotStep = 0.01;
   lot = MathFloor(lot / lotStep) * lotStep;
   if(lot < minLot) lot = minLot;
   if(lot > maxLot) lot = maxLot;
   return NormalizeDouble(lot, 2);
}

double CalcLotSize(double slDistancePrice)
{
   if(!InpUseRiskPercent)
      return NormalizeLot(InpFixedLot);

   double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double tickSize  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tickSize <= 0 || tickValue <= 0 || slDistancePrice <= 0)
      return NormalizeLot(InpFixedLot);

   double riskMoney = AccountInfoDouble(ACCOUNT_EQUITY) * (InpRiskPercent / 100.0);
   double lot = riskMoney / (slDistancePrice / tickSize * tickValue);
   return NormalizeLot(lot);
}

//+------------------------------------------------------------------+
void ProcessNewBar()
{
   double emaSignal   = GetEMA(1);
   double closeSignal = iClose(_Symbol, InpTimeframe, 1);

   // 1) Gestion de salida por cruce de EMA (solo al cierre de vela)
   ulong ticket; ENUM_POSITION_TYPE type;
   if(HasOpenPosition(ticket, type))
   {
      if(type == POSITION_TYPE_BUY && closeSignal < emaSignal)
         ClosePosition("Cierre de vela por debajo de la EMA");
      else if(type == POSITION_TYPE_SELL && closeSignal > emaSignal)
         ClosePosition("Cierre de vela por encima de la EMA");
   }

   // 2) Si quedamos planos, evaluar nueva entrada en la MISMA vela
   if(HasOpenPosition(ticket, type)) return;
   if(!IsWithinTradingWindow()) return;
   if(IsDailyLimitReached()) return;
   if(GetTodayTradeCount() >= InpMaxTradesPerDay) return;

   double lowPrev  = iLow(_Symbol, InpTimeframe, 2);
   double highPrev = iHigh(_Symbol, InpTimeframe, 2);

   if(closeSignal > emaSignal)
      TryOpen(POSITION_TYPE_BUY, emaSignal, closeSignal, lowPrev);
   else if(closeSignal < emaSignal)
      TryOpen(POSITION_TYPE_SELL, emaSignal, closeSignal, highPrev);
}

void TryOpen(ENUM_POSITION_TYPE type, double emaSignal, double closeSignal, double slPrice)
{
   if(InpUseEMASeparationFilter)
   {
      double sep = MathAbs(closeSignal - emaSignal) / _Point;
      if(sep < InpMinEMASeparationPoints) return;
   }

   double entryPrice = (type == POSITION_TYPE_BUY)
                        ? SymbolInfoDouble(_Symbol, SYMBOL_ASK)
                        : SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double slDistance = MathAbs(entryPrice - slPrice);

   if(InpUseSLDistanceFilter)
   {
      double slPoints = slDistance / _Point;
      if(slPoints < InpMinSLDistancePoints || slPoints > InpMaxSLDistancePoints) return;
   }

   double stopLevel = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
   if(type == POSITION_TYPE_BUY  && (entryPrice - slPrice) < stopLevel) return;
   if(type == POSITION_TYPE_SELL && (slPrice - entryPrice) < stopLevel) return;

   double lot = CalcLotSize(slDistance);
   if(lot <= 0) return;

   bool ok;
   if(type == POSITION_TYPE_BUY)
      ok = trade.Buy(lot, _Symbol, entryPrice, slPrice, 0.0, InpTradeComment);
   else
      ok = trade.Sell(lot, _Symbol, entryPrice, slPrice, 0.0, InpTradeComment);

   if(!ok)
      Print("Error al abrir orden ", (type==POSITION_TYPE_BUY?"BUY":"SELL"), ": ", trade.ResultRetcodeDescription());
   else
      Print("Orden abierta. Tipo=", (type==POSITION_TYPE_BUY?"BUY":"SELL"),
            " Precio=", entryPrice, " SL=", slPrice, " Lote=", lot);
}
