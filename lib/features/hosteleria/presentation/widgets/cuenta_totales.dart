import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formato_moneda.dart';
import '../../data/cuenta_models.dart';

/// Totales de una cuenta: deuda pendiente, saldo a favor y saldo neto.
/// Se usa tanto en el historial completo como dentro de la estancia.
class CuentaTotales extends StatelessWidget {
  const CuentaTotales({super.key, required this.resumen});

  final CuentaResumen resumen;

  @override
  Widget build(BuildContext context) {
    final warning = appColor(context, 'warning');
    final success = appColor(context, 'success');
    final saldo = resumen.saldo;
    return Row(
      children: [
        Expanded(
          child:
              _dato('Deuda pendiente', formatoMoneda(resumen.deuda), warning),
        ),
        Expanded(
          child: _dato('A favor', formatoMoneda(resumen.favor), success),
        ),
        Expanded(
          child: _dato(
            saldo >= 0 ? 'Saldo a pagar' : 'Saldo a favor',
            formatoMoneda(saldo.abs()),
            saldo >= 0 ? warning : success,
          ),
        ),
      ],
    );
  }

  Widget _dato(String label, String valor, Color color) {
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style:
                  const TextStyle(fontSize: 10, fontWeight: FontWeight.w600)),
          const SizedBox(height: 3),
          Text(valor,
              style: TextStyle(
                  fontSize: 14, fontWeight: FontWeight.w700, color: color)),
        ],
      ),
    );
  }
}
