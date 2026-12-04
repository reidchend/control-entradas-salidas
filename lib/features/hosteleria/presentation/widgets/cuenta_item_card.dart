import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formato_moneda.dart';
import '../../data/cuenta_models.dart';

/// Movimiento individual del historial de la cuenta del cliente.
///
/// Muestra el cargo original, cuánto queda pendiente y su estado, sin tarjetas
/// auxiliares ni vínculos textuales: los pagos reales se listan aparte.
class CuentaItemCard extends StatelessWidget {
  const CuentaItemCard({
    super.key,
    required this.item,
    required this.onMarcarPagada,
  });

  final CuentaItem item;
  final VoidCallback onMarcarPagada;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final esDeuda = item.esDeuda;
    final color =
        esDeuda ? appColor(context, 'warning') : appColor(context, 'success');
    final fecha = item.creadoEn == null
        ? ''
        : DateFormat('dd/MM HH:mm').format(item.creadoEn!);
    final pendiente = item.saldoPendiente;
    final saldada = !item.pendiente || pendiente <= 0.005;
    final parcial = !saldada && pendiente + 0.005 < item.total;

    final etiquetaTipo = esDeuda ? 'Deuda' : 'Saldo a favor';
    final estado = saldada
        ? (esDeuda ? 'Saldada' : 'Aplicado')
        : parcial
            ? 'Pago parcial'
            : esDeuda
                ? 'Pendiente de pago'
                : 'Disponible';

    final montoPrincipal = saldada ? item.total : pendiente;
    final detalleMonto = saldada
        ? null
        : parcial
            ? 'de ${formatoMoneda(item.total)}'
            : null;

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 3),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            CircleAvatar(
              radius: 15,
              backgroundColor: color.withValues(alpha: 0.16),
              child: Icon(
                esDeuda
                    ? Icons.receipt_long_outlined
                    : Icons.account_balance_wallet_outlined,
                size: 16,
                color: color,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.descripcion,
                    style: const TextStyle(
                        fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 3),
                  Wrap(
                    spacing: 6,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _Chip(
                        texto: etiquetaTipo,
                        color: color,
                      ),
                      Text(
                        estado,
                        style: TextStyle(
                            fontSize: 11,
                            color: saldada
                                ? appColor(context, 'success')
                                : scheme.onSurfaceVariant,
                            fontWeight:
                                saldada ? FontWeight.w600 : FontWeight.normal),
                      ),
                      if (fecha.isNotEmpty)
                        Text(
                          '· $fecha',
                          style: TextStyle(
                              fontSize: 10.5, color: scheme.onSurfaceVariant),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  formatoMoneda(montoPrincipal),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: color,
                  ),
                ),
                if (detalleMonto != null)
                  Text(
                    detalleMonto,
                    style:
                        TextStyle(fontSize: 10, color: scheme.onSurfaceVariant),
                  ),
                if (saldada)
                  Text(
                    'total',
                    style:
                        TextStyle(fontSize: 10, color: scheme.onSurfaceVariant),
                  ),
              ],
            ),
            if (esDeuda && !saldada)
              TextButton.icon(
                onPressed: onMarcarPagada,
                icon: const Icon(Icons.payments_outlined, size: 16),
                label: const Text('Pagar'),
              ),
          ],
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.texto, required this.color});
  final String texto;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(
        texto,
        style:
            TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: color),
      ),
    );
  }
}
