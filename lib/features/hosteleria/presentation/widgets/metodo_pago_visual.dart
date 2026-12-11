/// Presentación de los métodos de pago: icono, color y descripción breve.
///
/// Se mantiene aparte del modelo para que `metodo_pago_models.dart` siga
/// siendo código de datos (sin `material.dart`) y para reutilizar la misma
/// tarjeta en el modal de pago y en Configuración.
library;

import 'package:flutter/material.dart';

import '../../data/metodo_pago_models.dart';

abstract final class MetodoPagoVisual {
  static IconData icono(String codigo) => switch (codigo) {
        MetodoPago.efectivo => Icons.payments_outlined,
        MetodoPago.zelle => Icons.alternate_email,
        MetodoPago.binance => Icons.currency_bitcoin,
        MetodoPago.efectivoBs => Icons.money_outlined,
        MetodoPago.pagoMovilBs => Icons.phone_android_outlined,
        MetodoPago.puntoVentaBs => Icons.point_of_sale_outlined,
        MetodoPago.transferenciaBs => Icons.account_balance_outlined,
        _ => Icons.paid_outlined,
      };

  static Color color(String codigo) => switch (codigo) {
        MetodoPago.efectivo => const Color(0xFF6FCF97),
        MetodoPago.zelle => const Color(0xFF7C6CFF),
        MetodoPago.binance => const Color(0xFFF0B90B),
        MetodoPago.efectivoBs => const Color(0xFF26A69A),
        MetodoPago.pagoMovilBs => const Color(0xFF4DD0E1),
        MetodoPago.puntoVentaBs => const Color(0xFFFFB74D),
        MetodoPago.transferenciaBs => const Color(0xFF5B9BFF),
        _ => const Color(0xFFBB86FC),
      };

  /// Texto corto que explica cómo se usa el método.
  static String descripcion(String codigo) => switch (codigo) {
        MetodoPago.efectivo =>
          'Dólares en efectivo. Se registra lo que entrega el cliente.',
        MetodoPago.zelle =>
          'Transferencia Zelle en dólares. Pide referencia y correo.',
        MetodoPago.binance =>
          'Pago por Binance en dólares. Pide referencia de la operación.',
        MetodoPago.efectivoBs =>
          'Bolívares en efectivo. Se convierte a dólares con la tasa.',
        MetodoPago.pagoMovilBs =>
          'Pago Móvil en bolívares. Pide referencia, teléfono y banco.',
        MetodoPago.puntoVentaBs =>
          'Punto de venta en bolívares. Solo se registra el monto cobrado.',
        MetodoPago.transferenciaBs =>
          'Transferencia en bolívares. Pide referencia, titular y banco.',
        _ => 'Cobro con este método.',
      };
}
