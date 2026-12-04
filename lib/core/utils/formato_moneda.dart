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
