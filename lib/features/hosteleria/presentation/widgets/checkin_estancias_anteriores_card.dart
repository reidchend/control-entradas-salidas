import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formato_moneda.dart';
import '../../data/cuenta_models.dart';

/// Muestra deudas/saldos de estancias anteriores y permite decidir si se
/// aplican al cobro de la estancia actual.
class EstanciasAnterioresCard extends StatelessWidget {
  const EstanciasAnterioresCard({
    super.key,
    required this.pendientes,
    required this.seleccionadas,
    required this.usarSaldoFavor,
    required this.deudaSeleccionada,
    required this.favorAnterior,
    required this.onToggleDeuda,
    required this.onUsarSaldoFavorChanged,
  });

  final List<CuentaItem> pendientes;
  final Set<int> seleccionadas;
  final bool usarSaldoFavor;
  final double deudaSeleccionada;
  final double favorAnterior;
  final void Function(int cuentaId, bool? value) onToggleDeuda;
  final ValueChanged<bool> onUsarSaldoFavorChanged;

  @override
  Widget build(BuildContext context) {
    if (pendientes.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.history, size: 18, color: scheme.primary),
                const SizedBox(width: 6),
                const Text('Estancias anteriores',
                    style: TextStyle(fontWeight: FontWeight.w600)),
              ],
            ),
            const SizedBox(height: 8),
            for (final c in pendientes)
              if (c.esFavor)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.account_balance_wallet_outlined,
                      size: 20, color: appColor(context, 'success')),
                  title: Text(c.etiquetaTraslado,
                      style: const TextStyle(fontSize: 12.5)),
                  subtitle: Text(c.descripcion,
                      style: TextStyle(
                          fontSize: 11, color: scheme.onSurfaceVariant)),
                  trailing: Text(formatoMoneda(c.saldoPendiente),
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                )
              else
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: seleccionadas.contains(c.id),
                  onChanged: (v) => onToggleDeuda(c.id, v),
                  title: Text(c.etiquetaTraslado,
                      style: const TextStyle(fontSize: 12.5)),
                  subtitle: Text(c.descripcion,
                      style: TextStyle(
                          fontSize: 11, color: scheme.onSurfaceVariant)),
                  secondary: Text(formatoMoneda(c.saldoPendiente),
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
            if (favorAnterior > 0)
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                value: usarSaldoFavor,
                onChanged: (v) => onUsarSaldoFavorChanged(v ?? false),
                title: const Text('Usar saldo a favor para pagar'),
                subtitle: Text(formatoMoneda(favorAnterior)),
              ),
            if (deudaSeleccionada > 0)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Deudas anteriores seleccionadas: ${formatoMoneda(deudaSeleccionada)}',
                  style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: appColor(context, 'warning')),
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Estos saldos se reflejarán en la cuenta de esta estancia con '
                'su día o turno.',
                style:
                    TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
