import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formato_moneda.dart';

/// Aviso con la tasa vigente (o su ausencia) y acceso rápido para editarla.
class PagoTasaBanner extends StatelessWidget {
  const PagoTasaBanner({
    super.key,
    required this.tasa,
    required this.tasaActualizadaEn,
    this.onEditarTasa,
  });

  /// Tasa Bs por dólar (0 si todavía no se configuró).
  final double tasa;
  final String tasaActualizadaEn;

  /// Abre el diálogo para cambiar la tasa. Si es null no se muestra el botón.
  final VoidCallback? onEditarTasa;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sinTasa = tasa <= 0;
    final color =
        sinTasa ? appColor(context, 'warning') : scheme.onSurfaceVariant;
    final fecha = DateTime.tryParse(tasaActualizadaEn);
    final fechaTexto = fecha == null
        ? ''
        : ' · ${fecha.day.toString().padLeft(2, '0')}/'
            '${fecha.month.toString().padLeft(2, '0')} '
            '${fecha.hour.toString().padLeft(2, '0')}:'
            '${fecha.minute.toString().padLeft(2, '0')}';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.30)),
      ),
      child: Row(
        children: [
          Icon(Icons.currency_exchange, size: 17, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              sinTasa
                  ? 'Tasa sin configurar: los métodos en Bs están bloqueados.'
                  : 'Tasa: Bs ${formatoTasa(tasa)} por \$$fechaTexto · '
                      'los montos se muestran en USD y Bs.',
              style: TextStyle(fontSize: 11.5, color: color),
            ),
          ),
          if (onEditarTasa != null)
            TextButton(
              onPressed: onEditarTasa,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              child: Text(sinTasa ? 'Configurar' : 'Cambiar'),
            ),
        ],
      ),
    );
  }
}
