import 'package:flutter/material.dart';

import '../../../../core/utils/formato_moneda.dart';
import '../../data/metodo_pago_models.dart';
import 'metodo_pago_visual.dart';

/// Lista de cobros agregados a la operación, con su total.
class PagoLineasLista extends StatelessWidget {
  const PagoLineasLista({
    super.key,
    required this.lineas,
    required this.tasa,
    required this.onQuitar,
  });

  final List<LineaPago> lineas;

  /// Tasa Bs por dólar para mostrar el equivalente de los cobros en USD.
  final double tasa;
  final ValueChanged<int> onQuitar;

  double get _totalLineas =>
      lineas.fold<double>(0, (sum, linea) => sum + linea.montoUsd);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.25),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 4),
            child: Text(
              'Cobros de esta operación (${lineas.length})',
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
            ),
          ),
          for (var i = 0; i < lineas.length; i++) _lineaCobro(context, i),
          const Divider(height: 12),
          Row(
            children: [
              const SizedBox(width: 2),
              const Expanded(
                child: Text(
                  'Total en cobros',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
                ),
              ),
              Text(
                formatoMoneda(_totalLineas),
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 13.5,
                ),
              ),
              const SizedBox(width: 40),
            ],
          ),
        ],
      ),
    );
  }

  Widget _lineaCobro(BuildContext context, int index) {
    final scheme = Theme.of(context).colorScheme;
    final linea = lineas[index];
    final color = MetodoPagoVisual.color(linea.metodo);
    final detalle = linea.esBs
        ? 'Bs ${formatoBolivares(linea.montoOriginal)}'
            '${linea.montoUsd > 0 ? ' ≈ ${formatoMoneda(linea.montoUsd)}' : ''}'
        : formatoMoneda(linea.montoOriginal) +
            (tasa > 0 && linea.montoOriginal > 0
                ? ' ≈ Bs ${formatoBolivares(linea.montoOriginal * tasa)}'
                : '');
    final extras = linea.datos.values.where((v) => v.trim().isNotEmpty);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Icon(
            MetodoPagoVisual.icono(linea.metodo),
            size: 17,
            color: color,
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  linea.catalogo.nombre,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  extras.isEmpty ? detalle : '$detalle · ${extras.join(' · ')}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          Text(
            formatoMoneda(linea.montoUsd),
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
          IconButton(
            tooltip: 'Quitar cobro',
            visualDensity: VisualDensity.compact,
            onPressed: () => onQuitar(index),
            icon: Icon(Icons.close, size: 16, color: scheme.error),
          ),
        ],
      ),
    );
  }
}
