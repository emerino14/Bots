//+------------------------------------------------------------------+
//|                                             EMA9_TrendBot.mq4    |
//|  Estrategia de tendencia basada en el cruce de cierre de vela    |
//|  M5 contra la EMA de 9 periodos, con control horario, objetivo   |
//|  diario, limite de perdida diario y maximo de entradas por dia.  |
//+------------------------------------------------------------------+
#property strict
#property copyright "EMA9 TrendBot"
#property version   "1.00"

//================= Horario Operativo (hora de servidor) =============
input string Sec1                       = "--- Horario Operativo (hora de servidor) ---";
input int    InpStartHour               = 8;     // Hora inicio analisis/entradas
input int    InpStartMinute             = 0;     // Minuto inicio
input int    InpEndHour                 = 12;    // Hora fin analisis/entradas
input int    InpEndMinute               = 0;     // Minuto fin

//================= Cierre Forzoso de Posiciones ======================
input string Sec2                       = "--- Cierre Forzoso de Posiciones ---";
input int    InpForceCloseHour          = 16;    // Hora de cierre forzoso
input int    InpForceCloseMinute        = 0;     // Minuto de cierre forzoso

//================= Gestion de Lotaje ==================================
input string Sec3                       = "--- Gestion de Lotaje ---";
input bool   InpUseRiskPercent          = false; // Usar % de riesgo en vez de lote fijo
input double InpFixedLot                = 0.10;  // Lote fijo
input double InpRiskPercent             = 1.0;   // % de riesgo por operacion (si InpUseRiskPercent=true)

//================= Objetivo y Limite Diario ===========================
input string Sec4                       = "--- Objetivo y Limite Diario ---";
input double InpDailyProfitTarget       = 50.0;  // Objetivo de ganancia diaria (0 = desactivado)
input bool   InpUseDailyLossLimit       = false; // Activar limite de perdida diaria
input double InpDailyLossLimit          = 50.0;  // Perdida maxima diaria (moneda cuenta)

//================= Control de Operaciones =============================
input string Sec5                       = "--- Control de Operaciones ---";
input int    InpMaxTradesPerDay         = 5;     // Maximo de entradas por dia

//================= Indicador ===========================================
input string Sec6                       = "--- Indicador ---";
input int    InpEMAPeriod               = 9;         // Periodo de la EMA
input ENUM_TIMEFRAMES InpTimeframe      = PERIOD_M5;  // Timeframe de analisis

//================= Filtros Anti-Ruido (opcionales) =====================
input string Sec7                       = "--- Filtros Anti-Ruido (opcionales) ---";
input bool   InpUseSLDistanceFilter     = false; // Activar filtro de distancia de SL
input double InpMinSLDistancePoints     = 50;    // Distancia minima de SL (puntos)
input double InpMaxSLDistancePoints     = 500;   // Distancia maxima de SL (puntos)
input bool   InpUseEMASeparationFilter  = false; // Activar filtro de separacion cierre-EMA
input double InpMinEMASeparationPoints  = 20;    // Separacion minima cierre-EMA (puntos)

//================= Otros =================================================
input string Sec8                       = "--- Otros ---";
input int    InpMagicNumber             = 90921;
input string InpTradeComment            = "EMA9TrendBot";
input int    InpSlippage                = 5;

datetime g_lastBarTime = 0;

//+------------------------------------------------------------------+
int OnInit()
{
   g_lastBarTime = 0;
   if(InpEndHour*60+InpEndMinute <= InpStartHour*60+InpStartMinute)
      Print("Advertencia: la hora de fin de ventana operativa es <= a la hora de inicio.");
   Print("EMA9_TrendBot inicializado. Ventana: ", InpStartHour, ":", InpStartMinute,
         " - ", InpEndHour, ":", InpEndMinute, " | Cierre forzoso: ",
         InpForceCloseHour, ":", InpForceCloseMinute);
   return(INIT_SUCCEEDED);
}

void OnDeinit(const int reason) {}

//+------------------------------------------------------------------+
void OnTick()
{
   ManageDailyLimits();
   if(IsDailyLimitReached())
      return;

   ForceCloseCheck();

   datetime curBarTime = iTime(Symbol(), InpTimeframe, 0);
   if(curBarTime != g_lastBarTime)
   {
      g_lastBarTime = curBarTime;
      ProcessNewBar();
   }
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
   if(HasOpenPosition())
      ClosePosition("Cierre forzoso por horario");
}

//+------------------------------------------------------------------+
//| Profit realizado hoy (ordenes cerradas, symbol+magic)            |
//+------------------------------------------------------------------+
double GetTodayRealizedProfit()
{
   double sum = 0.0;
   datetime todayStart = TodayStart();
   for(int i = 0; i < OrdersHistoryTotal(); i++)
   {
      if(!OrderSelect(i, SELECT_BY_POS, MODE_HISTORY)) continue;
      if(OrderSymbol() != Symbol()) continue;
      if(OrderMagicNumber() != InpMagicNumber) continue;
      if(OrderOpenTime() < todayStart) continue;
      if(OrderType() != OP_BUY && OrderType() != OP_SELL) continue;
      sum += OrderProfit() + OrderSwap() + OrderCommission();
   }
   return sum;
}

double GetOpenFloatingProfit()
{
   double sum = 0.0;
   for(int i = 0; i < OrdersTotal(); i++)
   {
      if(!OrderSelect(i, SELECT_BY_POS, MODE_TRADES)) continue;
      if(OrderSymbol() != Symbol()) continue;
      if(OrderMagicNumber() != InpMagicNumber) continue;
      if(OrderType() != OP_BUY && OrderType() != OP_SELL) continue;
      sum += OrderProfit() + OrderSwap() + OrderCommission();
   }
   return sum;
}

int GetTodayTradeCount()
{
   int count = 0;
   datetime todayStart = TodayStart();
   for(int i = 0; i < OrdersHistoryTotal(); i++)
   {
      if(!OrderSelect(i, SELECT_BY_POS, MODE_HISTORY)) continue;
      if(OrderSymbol() != Symbol()) continue;
      if(OrderMagicNumber() != InpMagicNumber) continue;
      if(OrderOpenTime() < todayStart) continue;
      if(OrderType() != OP_BUY && OrderType() != OP_SELL) continue;
      count++;
   }
   for(int i = 0; i < OrdersTotal(); i++)
   {
      if(!OrderSelect(i, SELECT_BY_POS, MODE_TRADES)) continue;
      if(OrderSymbol() != Symbol()) continue;
      if(OrderMagicNumber() != InpMagicNumber) continue;
      if(OrderOpenTime() < todayStart) continue;
      if(OrderType() != OP_BUY && OrderType() != OP_SELL) continue;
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
   if(IsDailyLimitReached() && HasOpenPosition())
      ClosePosition("Objetivo/limite diario alcanzado");
}

//+------------------------------------------------------------------+
bool HasOpenPosition()
{
   for(int i = 0; i < OrdersTotal(); i++)
   {
      if(!OrderSelect(i, SELECT_BY_POS, MODE_TRADES)) continue;
      if(OrderSymbol() != Symbol()) continue;
      if(OrderMagicNumber() != InpMagicNumber) continue;
      if(OrderType() == OP_BUY || OrderType() == OP_SELL) return true;
   }
   return false;
}

//--- -1 = ninguna posicion abierta
int GetOpenPositionType()
{
   for(int i = 0; i < OrdersTotal(); i++)
   {
      if(!OrderSelect(i, SELECT_BY_POS, MODE_TRADES)) continue;
      if(OrderSymbol() != Symbol()) continue;
      if(OrderMagicNumber() != InpMagicNumber) continue;
      if(OrderType() == OP_BUY || OrderType() == OP_SELL) return OrderType();
   }
   return -1;
}

void ClosePosition(string reason)
{
   for(int i = OrdersTotal()-1; i >= 0; i--)
   {
      if(!OrderSelect(i, SELECT_BY_POS, MODE_TRADES)) continue;
      if(OrderSymbol() != Symbol()) continue;
      if(OrderMagicNumber() != InpMagicNumber) continue;
      if(OrderType() != OP_BUY && OrderType() != OP_SELL) continue;

      double price = (OrderType() == OP_BUY) ? Bid : Ask;
      bool ok = OrderClose(OrderTicket(), OrderLots(), price, InpSlippage, clrRed);
      if(ok) Print("Posicion cerrada. Motivo: ", reason);
      else   Print("Error al cerrar posicion #", OrderTicket(), ": ", GetLastError());
   }
}

//+------------------------------------------------------------------+
double NormalizeLot(double lot)
{
   double minLot  = MarketInfo(Symbol(), MODE_MINLOT);
   double maxLot  = MarketInfo(Symbol(), MODE_MAXLOT);
   double lotStep = MarketInfo(Symbol(), MODE_LOTSTEP);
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

   double tickValue = MarketInfo(Symbol(), MODE_TICKVALUE);
   double tickSize  = MarketInfo(Symbol(), MODE_TICKSIZE);
   if(tickSize <= 0 || tickValue <= 0 || slDistancePrice <= 0)
      return NormalizeLot(InpFixedLot);

   double riskMoney = AccountEquity() * (InpRiskPercent / 100.0);
   double lot = riskMoney / (slDistancePrice / tickSize * tickValue);
   return NormalizeLot(lot);
}

//+------------------------------------------------------------------+
void ProcessNewBar()
{
   double emaSignal   = iMA(Symbol(), InpTimeframe, InpEMAPeriod, 0, MODE_EMA, PRICE_CLOSE, 1);
   double closeSignal = iClose(Symbol(), InpTimeframe, 1);

   // 1) Gestion de salida por cruce de EMA (solo al cierre de vela)
   if(HasOpenPosition())
   {
      int type = GetOpenPositionType();
      if(type == OP_BUY && closeSignal < emaSignal)
         ClosePosition("Cierre de vela por debajo de la EMA");
      else if(type == OP_SELL && closeSignal > emaSignal)
         ClosePosition("Cierre de vela por encima de la EMA");
   }

   // 2) Si quedamos planos, evaluar nueva entrada en la MISMA vela
   if(HasOpenPosition()) return;
   if(!IsWithinTradingWindow()) return;
   if(IsDailyLimitReached()) return;
   if(GetTodayTradeCount() >= InpMaxTradesPerDay) return;

   double lowPrev  = iLow(Symbol(), InpTimeframe, 2);
   double highPrev = iHigh(Symbol(), InpTimeframe, 2);

   if(closeSignal > emaSignal)
      TryOpen(OP_BUY, emaSignal, closeSignal, lowPrev);
   else if(closeSignal < emaSignal)
      TryOpen(OP_SELL, emaSignal, closeSignal, highPrev);
}

void TryOpen(int type, double emaSignal, double closeSignal, double slPrice)
{
   if(InpUseEMASeparationFilter)
   {
      double sep = MathAbs(closeSignal - emaSignal) / Point;
      if(sep < InpMinEMASeparationPoints) return;
   }

   double entryPrice = (type == OP_BUY) ? Ask : Bid;
   double slDistance  = MathAbs(entryPrice - slPrice);

   if(InpUseSLDistanceFilter)
   {
      double slPoints = slDistance / Point;
      if(slPoints < InpMinSLDistancePoints || slPoints > InpMaxSLDistancePoints) return;
   }

   double stopLevel = MarketInfo(Symbol(), MODE_STOPLEVEL) * Point;
   if(type == OP_BUY  && (entryPrice - slPrice) < stopLevel) return;
   if(type == OP_SELL && (slPrice - entryPrice) < stopLevel) return;

   double lot = CalcLotSize(slDistance);
   if(lot <= 0) return;

   int ticket = OrderSend(Symbol(), type, lot, entryPrice, InpSlippage, slPrice, 0,
                           InpTradeComment, InpMagicNumber, 0, (type == OP_BUY ? clrBlue : clrRed));
   if(ticket < 0)
      Print("Error al abrir orden ", (type==OP_BUY?"BUY":"SELL"), ": ", GetLastError());
   else
      Print("Orden abierta. Ticket=", ticket, " Tipo=", (type==OP_BUY?"BUY":"SELL"),
            " Precio=", entryPrice, " SL=", slPrice, " Lote=", lot);
}
