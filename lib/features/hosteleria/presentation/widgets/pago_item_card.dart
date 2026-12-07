import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formato_moneda.dart';
import '../../data/cuenta_models.dart';
import '../../data/metodo_pago_models.dart';

/// Operación de pago contada como un asiento completo del libro:
/// cuánto se debía, cuánto entró, qué cubrió y cómo quedó la cuenta.
class PagoItemCard extends StatefulWidget {
  const PagoItemCard({
    super.key,
    required this.pago,
    this.cuentasPorId = const {},
    this.saldoTrasPago = const {},
  });

  final PagoItem pago;

  /// Cuentas actuales indexadas por id, para conocer el total original.
  final Map<int, CuentaItem> cuentasPorId;

  /// Saldo pendiente de cada cuenta después de esta operación.
  final Map<int, double> saldoTrasPago;

  @override
  State<PagoItemCard> createState() => _PagoItemCardState();
}

class _PagoItemCardState extends State<PagoItemCard> {
  bool _detalleExpandido = false;

  @override
  Widget build(BuildContext context) {
    final pago = widget.pago;
    final cuentasPorId = widget.cuentasPorId;
    final saldoTrasPago = widget.saldoTrasPago;
    final scheme = Theme.of(context).colorScheme;
    final verde = appColor(context, 'success');
    final azul = appColor(context, 'info');
    final warning = appColor(context, 'warning');
    final fecha = pago.creadoEn == null
        ? ''
        : DateFormat('dd/MM HH:mm').format(pago.creadoEn!);
    final esDevolucion =
        (pago.referencia ?? '').toUpperCase().startsWith('DEVOLUCION');
    final titulo = esDevolucion
        ? 'Devolución de saldo a favor'
        : 'Pago #${pago.id} · ${MetodoPago.nombreDe(pago.metodo)}';
    final deudas = pago.aplicaciones.where((x) => x.esDeuda).toList();
    final favores = pago.aplicaciones.where((x) => x.esFavor).toList();

    final totalDebido = esDevolucion
        ? favores.fold<double>(0, (sum, a) {
            final cuenta = cuentasPorId[a.cuentaId];
            return sum + (cuenta?.total ?? a.monto);
          })
        : deudas.fold<double>(0, (sum, a) {
            final cuenta = cuentasPorId[a.cuentaId];
            return sum + (cuenta?.total ?? a.monto);
          });
    final totalPagado = esDevolucion
        ? pago.montoEfectivo
        : (pago.montoEfectivo + pago.montoFavor);
    final saldoDeudas = deudas.fold<double>(0, (sum, a) {
      final despues = saldoTrasPago[a.cuentaId];
      return sum + (despues ?? 0);
    });
    final saldoAFavor = pago.totalGenerado;
    final saldoFinalColor = esDevolucion
        ? azul
        : (saldoDeudas > 0.005
            ? warning
            : (saldoAFavor > 0.005 ? azul : verde));
    final saldoFinalTexto = esDevolucion
        ? 'Entregado al cliente'
        : (saldoDeudas > 0.005
            ? 'Queda por pagar ${formatoMoneda(saldoDeudas)}'
            : saldoAFavor > 0.005
                ? 'Quedó a favor ${formatoMoneda(saldoAFavor)}'
                : 'Cuenta saldada');

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 15,
                  backgroundColor:
                      (esDevolucion ? azul : verde).withValues(alpha: 0.16),
                  child: Icon(
                    esDevolucion
                        ? Icons.account_balance_wallet_outlined
                        : Icons.payments_outlined,
                    size: 16,
                    color: esDevolucion ? azul : verde,
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(titulo,
                          style: const TextStyle(
                              fontSize: 12.5, fontWeight: FontWeight.w700)),
                      Text(
                        '${MetodoPago.nombreDe(pago.metodo)}'
                        '${fecha.isEmpty ? '' : ' · $fecha'}',
                        style: TextStyle(
                            fontSize: 10.5, color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                Text(formatoMoneda(totalPagado),
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: esDevolucion ? azul : verde)),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _ResumenChip(
                  label: esDevolucion ? 'Saldo a favor' : 'Monto debido',
                  valor: formatoMoneda(totalDebido),
                  color: scheme.onSurfaceVariant,
                ),
                _ResumenChip(
                  label: esDevolucion ? 'Entregado' : 'Pagado',
                  valor: formatoMoneda(totalPagado),
                  color: esDevolucion ? azul : verde,
                ),
                _ResumenChip(
                  label: 'Estado final',
                  valor: saldoFinalTexto,
                  color: saldoFinalColor,
                ),
              ],
            ),
            if (!esDevolucion && pago.montoFavor > 0.005) ...[
              const SizedBox(height: 6),
              Text(
                'Incluye ${formatoMoneda(pago.montoEfectivo)} en efectivo + '
                '${formatoMoneda(pago.montoFavor)} de saldo a favor.',
                style:
                    TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant),
              ),
            ],
            if ((pago.notas ?? '').trim().isNotEmpty) ...[
              const SizedBox(height: 6),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.notes_outlined,
                      size: 13, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      pago.notas!.trim(),
                      style: TextStyle(
                        fontSize: 10.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            if (esDevolucion) ...[
              const SizedBox(height: 6),
              Text(
                'Se entregó ${formatoMoneda(pago.montoEfectivo)} en efectivo al cliente.',
                style:
                    TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant),
              ),
            ],
            if (deudas.isNotEmpty) ...[
              const SizedBox(height: 4),
              InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: () =>
                    setState(() => _detalleExpandido = !_detalleExpandido),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Icon(Icons.receipt_long_outlined,
                          size: 14, color: scheme.onSurfaceVariant),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          'Detalle por deuda (${deudas.length})',
                          style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: scheme.onSurfaceVariant),
                        ),
                      ),
                      Icon(
                        _detalleExpandido
                            ? Icons.expand_less
                            : Icons.expand_more,
                        size: 18,
                        color: scheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
              AnimatedCrossFade(
                firstChild: const SizedBox(width: double.infinity),
                secondChild: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final a in deudas)
                      _LineaDeuda(
                        aplicacion: a,
                        cuenta: cuentasPorId[a.cuentaId],
                        saldoDespues: saldoTrasPago[a.cuentaId],
                      ),
                  ],
                ),
                crossFadeState: _detalleExpandido
                    ? CrossFadeState.showSecond
                    : CrossFadeState.showFirst,
                duration: const Duration(milliseconds: 180),
                sizeCurve: Curves.easeOut,
              ),
            ],
            if (esDevolucion && favores.isNotEmpty) ...[
              const SizedBox(height: 4),
              InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: () =>
                    setState(() => _detalleExpandido = !_detalleExpandido),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Icon(Icons.account_balance_wallet_outlined,
                          size: 14, color: scheme.onSurfaceVariant),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          'Detalle de saldo entregado (${favores.length})',
                          style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: scheme.onSurfaceVariant),
                        ),
                      ),
                      Icon(
                        _detalleExpandido
                            ? Icons.expand_less
                            : Icons.expand_more,
                        size: 18,
                        color: scheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
              AnimatedCrossFade(
                firstChild: const SizedBox(width: double.infinity),
                secondChild: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final a in favores)
                      _LineaDeuda(
                        aplicacion: a,
                        cuenta: cuentasPorId[a.cuentaId],
                        saldoDespues: saldoTrasPago[a.cuentaId],
                        esDevolucion: true,
                      ),
                  ],
                ),
                crossFadeState: _detalleExpandido
                    ? CrossFadeState.showSecond
                    : CrossFadeState.showFirst,
                duration: const Duration(milliseconds: 180),
                sizeCurve: Curves.easeOut,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ResumenChip extends StatelessWidget {
  const _ResumenChip({
    required this.label,
    required this.valor,
    required this.color,
  });

  final String label;
  final String valor;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label,
              style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w600,
                  color: Theme.of(context).colorScheme.onSurfaceVariant)),
          Text(valor,
              style: TextStyle(
                  fontSize: 11, fontWeight: FontWeight.w800, color: color)),
        ],
      ),
    );
  }
}

class _LineaDeuda extends StatelessWidget {
  const _LineaDeuda({
    required this.aplicacion,
    required this.cuenta,
    required this.saldoDespues,
    this.esDevolucion = false,
  });

  final AplicacionPago aplicacion;
  final CuentaItem? cuenta;
  final double? saldoDespues;
  final bool esDevolucion;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final verde = appColor(context, 'success');
    final warning = appColor(context, 'warning');
    final total = cuenta?.total ?? aplicacion.monto;
    final queda = saldoDespues ?? cuenta?.saldoPendiente ?? 0;
    final saldada = queda <= 0.005;
    final estado = esDevolucion
        ? (saldada
            ? 'Entregado completo'
            : 'Queda a favor ${formatoMoneda(queda)}')
        : (saldada ? 'Saldada' : 'Queda por pagar ${formatoMoneda(queda)}');
    final estadoColor = esDevolucion
        ? (saldada ? verde : appColor(context, 'info'))
        : (saldada ? verde : warning);

    return Padding(
      padding: const EdgeInsets.only(left: 23, top: 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            aplicacion.descripcion,
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 1),
          Wrap(
            spacing: 8,
            runSpacing: 2,
            children: [
              Text(
                  '${esDevolucion ? 'A favor' : 'Debía'}: ${formatoMoneda(total)}',
                  style: TextStyle(
                      fontSize: 10.5, color: scheme.onSurfaceVariant)),
              Text(
                  '${esDevolucion ? 'Entregado' : 'Pagó'}: ${formatoMoneda(aplicacion.monto)}',
                  style: TextStyle(
                      fontSize: 10.5,
                      color: verde,
                      fontWeight: FontWeight.w600)),
              Text(estado,
                  style: TextStyle(
                      fontSize: 10.5,
                      color: estadoColor,
                      fontWeight: FontWeight.w700)),
            ],
          ),
        ],
      ),
    );
  }
}
