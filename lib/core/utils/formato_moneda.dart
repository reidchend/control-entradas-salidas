/// Formato de dinero simple para las cuentas de hostelería.
///
/// Se mantiene aparte para no repetir el `NumberFormat` en cada widget.
library;

import 'package:intl/intl.dart';

final NumberFormat _formato = NumberFormat.currency(
  locale: 'es_VE',
  symbol: '\$',
  decimalDigits: 2,
);

String formatoMoneda(double valor) => _formato.format(valor);

/// Formato venezolano 1.234,56 para montos en bolívares.
///
/// Se usa la misma representación que el POS de restaurante (`formatearBs`)
/// para que la tasa y los importes en Bs se lean igual en toda la app.
String formatoBolivares(double monto) {
  final m = monto.abs();
  final entero = m.truncate();
  var decimales = ((m - entero) * 100).round();
  var enteroAjustado = entero;
  if (decimales >= 100) {
    enteroAjustado += 1;
    decimales -= 100;
  }
  final s = enteroAjustado.toString().replaceAllMapped(
        RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
        (m) => '${m[1]}.',
      );
  return '${monto < 0 ? '-' : ''}$s,${decimales.toString().padLeft(2, '0')}';
}

/// Tasa con 4 decimales, igual que el POS: `835,9482`.
String formatoTasa(double tasa) {
  final t = tasa.abs();
  final entero = t.truncate();
  var dec = ((t - entero) * 10000).round();
  var enteroAjustado = entero;
  if (dec >= 10000) {
    enteroAjustado += 1;
    dec -= 10000;
  }
  final s = enteroAjustado.toString().replaceAllMapped(
        RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
        (m) => '${m[1]}.',
      );
  return '${tasa < 0 ? '-' : ''}$s,${dec.toString().padLeft(4, '0')}';
}
