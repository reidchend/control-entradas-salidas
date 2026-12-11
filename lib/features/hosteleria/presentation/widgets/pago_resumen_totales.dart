import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formato_moneda.dart';

/// Totales del panel de cobro: a cubrir, saldo a favor aplicado, cobros
/// agregados y restante/sobra, con el mensaje de estado del cobro.
class PagoResumenTotales extends StatelessWidget {
  const PagoResumenTotales({
    super.key,
    required this.total,
    required this.credito,
    required this.totalCobros,
    required this.restante,
    required this.sobra,
  });

  /// Total de la deuda que se está cobrando (en USD).
  final double total;

  /// Saldo a favor que se aplica además de los cobros.
  final double credito;

  /// Suma de los cobros agregados por el usuario.
  final double totalCobros;

  /// `total - credito - totalCobros` (negativo si sobra).
  final double restante;
  final double sobra;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final cubierto = restante <= 0.005;
    late final IconData icono;
    late final Color color;
    late final String texto;
    if (total <= 0.005) {
      (icono, color, texto) = (
        Icons.check_circle_outline,
        appColor(context, 'success'),
        'No se necesita cobro: el saldo a favor cubre la deuda.',
      );
    } else if (cubierto && sobra > 0.005) {
      (icono, color, texto) = (
        Icons.account_balance_wallet_outlined,
        appColor(context, 'info'),
        'Sobra ${formatoMoneda(sobra)}. Quedará como saldo a favor.',
      );
    } else if (cubierto) {
      (icono, color, texto) = (
        Icons.check_circle_outline,
        appColor(context, 'success'),
        'Cobro completo. La deuda seleccionada queda saldada.',
      );
    } else if (totalCobros <= 0.005) {
      (icono, color, texto) = (
        Icons.info_outline,
        scheme.onSurfaceVariant,
        'Agregue uno o varios cobros para cubrir la deuda.',
      );
    } else {
      (icono, color, texto) = (
        Icons.warning_amber_outlined,
        appColor(context, 'warning'),
        'Faltan ${formatoMoneda(restante)}. Quedarán como deuda.',
      );
    }

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            children: [
              _filaTotal(context, 'Total a cubrir', formatoMoneda(total)),
              if (credito > 0.005)
                _filaTotal(
                  context,
                  'Saldo a favor aplicado',
                  '- ${formatoMoneda(credito)}',
                  color: appColor(context, 'success'),
                ),
              if (totalCobros > 0)
                _filaTotal(
                    context, 'Cobros agregados', formatoMoneda(totalCobros)),
              _filaTotal(
                context,
                restante < 0 ? 'Sobra' : 'Restante',
                formatoMoneda(restante.abs()),
                color: cubierto ? appColor(context, 'success') : scheme.error,
                bold: true,
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: color.withValues(alpha: 0.35)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icono, size: 18, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  texto,
                  style: TextStyle(color: color, fontSize: 12.5),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _filaTotal(
    BuildContext context,
    String label,
    String valor, {
    Color? color,
    bool bold = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: scheme.onSurfaceVariant,
                fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
          Text(
            valor,
            style: TextStyle(
              fontSize: bold ? 14 : 12.5,
              fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
              color: color ?? scheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }
}
