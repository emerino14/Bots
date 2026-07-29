# EMA9 TrendBot

Expert Advisor de tendencia para MetaTrader 4 y MetaTrader 5, basado en el cruce de cierre de vela (M5 por defecto) contra la EMA de 9 periodos. Ambas versiones (`MT4/EMA9_TrendBot.mq4` y `MT5/EMA9_TrendBot.mq5`) implementan **exactamente la misma lógica**; están separadas porque MQL4 y MQL5 no comparten código fuente.

## Instalación

- **MT4:** copiar `MT4/EMA9_TrendBot.mq4` a `MQL4/Experts/`, compilar en MetaEditor y adjuntar a un gráfico.
- **MT5:** copiar `MT5/EMA9_TrendBot.mq5` a `MQL5/Experts/`, compilar en MetaEditor y adjuntar a un gráfico.

El EA analiza siempre el timeframe configurado en `InpTimeframe` (M5 por defecto), sin importar el timeframe del gráfico donde se adjunte.

## Lógica de la estrategia

- **Entrada:** al cierre de una vela que cierra por encima de la EMA9 → compra. Cierra por debajo → venta. Entrada inmediata al cierre de esa vela, sin retesteo.
- **Stop Loss:** low de la vela **previa** a la vela de señal (compra) / high de la vela previa a la señal (venta).
- **Salida** (lo que ocurra primero): SL, cierre de vela en el lado contrario de la EMA, objetivo/límite diario alcanzado, u hora de cierre forzoso.
- **Reversión inmediata:** si una posición se cierra por cruce de EMA y seguimos dentro de la ventana operativa con cupo de operaciones, se abre la operación contraria en la misma vela.
- **Una sola posición abierta a la vez.**
- El objetivo/límite diario se monitorea en tiempo real (incluye la flotante de la posición abierta), no solo al cierre de vela.
- El conteo de operaciones y la ganancia/pérdida del día se recalculan desde el historial del bróker en cada tick (no se guardan contadores en memoria), por lo que el EA es resistente a reinicios de la terminal.

## Parámetros

| Sección | Parámetro | Descripción |
|---|---|---|
| Horario Operativo | `InpStartHour/Minute`, `InpEndHour/Minute` | Ventana en la que se permiten nuevas entradas (hora de servidor). |
| Cierre Forzoso | `InpForceCloseHour/Minute` | Hora a partir de la cual se cierra cualquier posición abierta. |
| Lotaje | `InpUseRiskPercent`, `InpFixedLot`, `InpRiskPercent` | Lote fijo, o tamaño calculado por % de riesgo sobre la distancia al SL. |
| Objetivo y Límite Diario | `InpDailyProfitTarget`, `InpUseDailyLossLimit`, `InpDailyLossLimit` | Objetivo de ganancia diaria (obligatorio en la especificación original) y límite de pérdida diaria (opcional). Al cumplirse cualquiera, se cierra todo y se espera al día siguiente. |
| Control de Operaciones | `InpMaxTradesPerDay` | Máximo de entradas por día. |
| Indicador | `InpEMAPeriod`, `InpTimeframe` | Periodo de la EMA (9 por defecto) y timeframe de análisis (M5 por defecto). |
| Filtros Anti-Ruido (opcionales, desactivados por defecto) | `InpUseSLDistanceFilter`, `InpMinSLDistancePoints`, `InpMaxSLDistancePoints`, `InpUseEMASeparationFilter`, `InpMinEMASeparationPoints` | Evitan operar con SL demasiado ajustado/amplio o cruces marginales de la EMA. |
| Otros | `InpMagicNumber`, `InpTradeComment`, `InpSlippage` | Identificación de las órdenes del EA y deslizamiento máximo permitido. |

## Pruebas recomendadas

Usar el Probador de Estrategias con modelo **"Todos los ticks" / "Every tick based on real ticks"**, ya que el monitoreo del objetivo/límite diario es en tiempo real y no solo al cierre de vela.
