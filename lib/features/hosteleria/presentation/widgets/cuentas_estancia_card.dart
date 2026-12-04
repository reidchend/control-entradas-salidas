import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/models/hosteleria_models.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formato_moneda.dart';
import '../../data/cuenta_models.dart';
import '../../data/hosteleria_providers.dart';
import '../../data/hosteleria_repository.dart';
import '../../data/metodo_pago_models.dart';
import '../dialogs/cuenta_nueva_dialog.dart';
import '../dialogs/pagar_cuenta_dialog.dart';
import 'cuenta_item_card.dart';
import 'pago_item_card.dart';

/// Cuenta de una estancia: total claro y movimientos vinculados a esa reserva.
class CuentasEstanciaCard extends ConsumerStatefulWidget {
  const CuentasEstanciaCard({
    super.key,
    required this.reserva,
    required this.repo,
  });

  final HostelReserva reserva;
  final HosteleriaRepository repo;

  @override
  ConsumerState<CuentasEstanciaCard> createState() =>
      _CuentasEstanciaCardState();
}

class _CuentasEstanciaCardState extends ConsumerState<CuentasEstanciaCard> {
  CuentaResumen? _resumen;
  CuentaResumen? _resumenCliente;
  List<PagoItem> _pagos = const [];
  bool _cargando = true;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _error = '';
    });
    try {
      final resumen = await widget.repo.cuentas.resumenPorReserva(
        widget.reserva.id,
        widget.reserva.huespedId,
      );
      final resumenCliente =
          await widget.repo.cuentas.resumen(widget.reserva.huespedId);
      final pagos = await widget.repo.cuentas.historialPagos(
        widget.reserva.huespedId,
      );
      if (!mounted) return;
      setState(() {
        _resumen = resumen;
        _resumenCliente = resumenCliente;
        _pagos = pagos.where((p) => p.reservaId == widget.reserva.id).toList();
        _cargando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _cargando = false;
        _error = 'No se pudo cargar la cuenta: $e';
      });
    }
  }

  Future<void> _nueva() async {
    final resultado = await showCuentaNuevaDialog(
      context,
      repo: widget.repo,
      huespedId: widget.reserva.huespedId,
      reservaId: widget.reserva.id,
      tipoInicial: CuentaTipo.deuda,
    );
    if (resultado == null || !mounted) return;

    if (resultado.accion == AccionCargo.usarFavor) {
      try {
        final res = await widget.repo.cuentas.registrarPago(
          pago: PagoCheckin(
            metodo: MetodoPago.efectivo,
            montoRecibido: 0,
            usarSaldoFavor: true,
            cuentaIds: [resultado.cuentaId],
          ),
          huespedId: widget.reserva.huespedId,
        );
        if (mounted) {
          final msg = res.exceso <= 0.005 && res.aplicado > 0.005
              ? 'Cargo cubierto con saldo a favor.'
              : res.aplicado > 0.005
                  ? 'Se aplicó ${formatoMoneda(res.aplicado)} del saldo a favor. '
                      'Quedan ${formatoMoneda(res.exceso)} pendientes.'
                  : 'No se pudo aplicar saldo a favor.';
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(msg)));
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Error al aplicar saldo a favor: $e')),
          );
        }
      }
    }

    ref.invalidate(hostelEstadoProvider);
    ref.invalidate(hostelResumenesCuentasProvider);
    await _cargar();

    if (resultado.accion == AccionCargo.pagarAhora && mounted) {
      final resumen = _resumen;
      final cuenta = resumen?.cuentas
          .where((c) => c.id == resultado.cuentaId && c.saldoPendiente > 0.005)
          .firstOrNull;
      if (cuenta != null) {
        final cuentaCompleta =
            await widget.repo.cuentas.resumen(widget.reserva.huespedId);
        if (!mounted) return;
        final ok = await showPagarCuentasDialog(
          context,
          repo: widget.repo,
          cuentas: [cuenta],
          resumen: cuentaCompleta,
        );
        if (ok && mounted) {
          ref.invalidate(hostelEstadoProvider);
          ref.invalidate(hostelResumenesCuentasProvider);
          await _cargar();
        }
      }
    }
  }

  Future<void> _pagar() async {
    final resumen = _resumen;
    if (resumen == null) return;
    final deudas = resumen.cuentas
        .where((c) => c.esDeuda && c.pendiente && c.saldoPendiente > 0.005)
        .toList();
    if (deudas.isEmpty) return;
    final cuentaCompleta =
        await widget.repo.cuentas.resumen(widget.reserva.huespedId);
    final ok = await showPagarCuentasDialog(
      context,
      repo: widget.repo,
      cuentas: deudas,
      resumen: cuentaCompleta,
    );
    if (!ok || !mounted) return;
    ref.invalidate(hostelEstadoProvider);
    ref.invalidate(hostelResumenesCuentasProvider);
    await _cargar();
  }

  Future<void> _entregarSaldo() async {
    final favor = _resumenCliente?.favor ?? 0;
    if (favor <= 0.005) return;
    final monto = await showDialog<double>(
      context: context,
      builder: (_) => _EntregarSaldoDialog(favorDisponible: favor),
    );
    if (monto == null || !mounted) return;
    try {
      await widget.repo.cuentas.entregarSaldoAFavor(
        huespedId: widget.reserva.huespedId,
        monto: monto,
      );
      if (!mounted) return;
      ref.invalidate(hostelEstadoProvider);
      ref.invalidate(hostelResumenesCuentasProvider);
      await _cargar();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Se entregó ${formatoMoneda(monto)} al cliente.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error al entregar saldo: $e')),
        );
      }
    }
  }

  /// Evita repetir en la lista los asientos ya explicados por una operación
  /// de pago. Las deudas parciales siguen visibles con su saldo restante.
  List<CuentaItem> get _asientosSueltos {
    final resumen = _resumen;
    if (resumen == null) return const [];
    final enPago = <int>{
      for (final pago in _pagos) ...pago.aplicaciones.map((a) => a.cuentaId),
      for (final pago in _pagos) ...pago.generados.map((g) => g.cuentaId),
    };
    return resumen.cuentas.where((c) {
      if (!enPago.contains(c.id)) return true;
      return c.esDeuda && c.saldoPendiente > 0.005;
    }).toList();
  }

  Map<int, CuentaItem> get _cuentasPorId => {
        for (final c in _resumen?.cuentas ?? const <CuentaItem>[]) c.id: c,
      };

  Map<int, Map<int, double>> get _saldoTrasPagoPorPagoId {
    final pagosAsc = [..._pagos]..sort((a, b) {
        final fa = a.creadoEn ?? DateTime.fromMillisecondsSinceEpoch(0);
        final fb = b.creadoEn ?? DateTime.fromMillisecondsSinceEpoch(0);
        final cmp = fa.compareTo(fb);
        return cmp != 0 ? cmp : a.id.compareTo(b.id);
      });
    final saldoActual = <int, double>{
      for (final c in _resumen?.cuentas ?? const <CuentaItem>[])
        c.id: c.esDeuda ? c.saldoPendiente : 0.0,
    };
    final aplicadoAcumulado = <int, double>{};
    for (final pago in pagosAsc) {
      for (final a in pago.aplicaciones.where((x) => x.esDeuda)) {
        aplicadoAcumulado[a.cuentaId] =
            (aplicadoAcumulado[a.cuentaId] ?? 0) + a.monto;
      }
    }
    final saldoEnPunto = <int, double>{
      for (final c in _resumen?.cuentas ?? const <CuentaItem>[])
        if (c.esDeuda)
          c.id: (saldoActual[c.id] ?? 0) + (aplicadoAcumulado[c.id] ?? 0),
    };

    final resultado = <int, Map<int, double>>{};
    for (final pago in pagosAsc) {
      for (final a in pago.aplicaciones.where((x) => x.esDeuda)) {
        saldoEnPunto[a.cuentaId] = (saldoEnPunto[a.cuentaId] ?? 0) - a.monto;
        if (saldoEnPunto[a.cuentaId]! < 0) saldoEnPunto[a.cuentaId] = 0;
      }
      resultado[pago.id] = Map<int, double>.from(saldoEnPunto);
    }
    return resultado;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final resumen = _resumen;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.receipt_long_outlined,
                    size: 18, color: scheme.primary),
                const SizedBox(width: 6),
                const Expanded(
                  child: Text('Cuenta de la estancia',
                      style:
                          TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                ),
                TextButton.icon(
                  onPressed: _nueva,
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('Agregar cargo'),
                ),
              ],
            ),
            Text(
              'Cargos pendientes y pagos realizados en esta habitación.',
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 10),
            if (_cargando)
              const Center(child: CircularProgressIndicator())
            else if (_error.isNotEmpty)
              Text(_error, style: TextStyle(fontSize: 12, color: scheme.error))
            else if (resumen == null)
              const Text('Sin datos de cuenta')
            else ...[
              _TotalEstancia(
                resumen: resumen,
                resumenCliente: _resumenCliente,
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  if (resumen.tieneDeuda)
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _pagar,
                        icon: const Icon(Icons.payments_outlined, size: 17),
                        label: const Text('Pagar deudas'),
                      ),
                    ),
                  if (resumen.tieneDeuda &&
                      (_resumenCliente?.tieneFavor ?? false))
                    const SizedBox(width: 8),
                  if ((_resumenCliente?.tieneFavor ?? false))
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: _entregarSaldo,
                        icon: const Icon(Icons.account_balance_wallet_outlined,
                            size: 17),
                        label: const Text('Entregar saldo'),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              if (_asientosSueltos.isEmpty && _pagos.isEmpty)
                Text(
                  'Sin movimientos. El costo de la habitación se carga al hacer check-in.',
                  style:
                      TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                )
              else ...[
                if (_asientosSueltos.isNotEmpty) ...[
                  Text('Cargos y saldos',
                      style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurfaceVariant)),
                  const SizedBox(height: 4),
                  ..._asientosSueltos.map(
                    (c) => CuentaItemCard(
                      item: c,
                      onMarcarPagada: _pagar,
                    ),
                  ),
                ],
                if (_pagos.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text('Pagos realizados',
                      style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurfaceVariant)),
                  const SizedBox(height: 4),
                  ..._pagos.map((p) => PagoItemCard(
                        pago: p,
                        cuentasPorId: _cuentasPorId,
                        saldoTrasPago:
                            _saldoTrasPagoPorPagoId[p.id] ?? const {},
                      )),
                ],
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _TotalEstancia extends StatelessWidget {
  const _TotalEstancia({
    required this.resumen,
    this.resumenCliente,
  });

  final CuentaResumen resumen;
  final CuentaResumen? resumenCliente;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final deuda = resumen.deuda;
    final favorEstancia = resumen.favor;
    final favorCliente = resumenCliente?.favor ?? favorEstancia;
    final tieneDeuda = deuda > 0.005;
    final tieneFavor = favorCliente > 0.005;
    final color = tieneDeuda
        ? appColor(context, 'warning')
        : appColor(context, 'success');

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                tieneDeuda
                    ? Icons.warning_amber_rounded
                    : Icons.check_circle_outline,
                color: color,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tieneDeuda
                      ? 'Tiene deudas pendientes'
                      : tieneFavor
                          ? 'Cuenta al día'
                          : 'Cuenta saldada',
                  style: TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w700, color: color),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 6,
            children: [
              _MontoBox(
                label: 'Deuda pendiente',
                monto: formatoMoneda(deuda),
                color: tieneDeuda
                    ? appColor(context, 'warning')
                    : scheme.onSurfaceVariant,
              ),
              _MontoBox(
                label: 'Saldo a favor',
                monto: formatoMoneda(favorCliente),
                color: tieneFavor
                    ? appColor(context, 'info')
                    : scheme.onSurfaceVariant,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MontoBox extends StatelessWidget {
  const _MontoBox({
    required this.label,
    required this.monto,
    required this.color,
  });

  final String label;
  final String monto;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label,
            style: TextStyle(
                fontSize: 10.5,
                color: Theme.of(context).colorScheme.onSurfaceVariant)),
        Text(monto,
            style: TextStyle(
                fontSize: 16, fontWeight: FontWeight.w800, color: color)),
      ],
    );
  }
}

class _EntregarSaldoDialog extends StatefulWidget {
  const _EntregarSaldoDialog({required this.favorDisponible});

  final double favorDisponible;

  @override
  State<_EntregarSaldoDialog> createState() => _EntregarSaldoDialogState();
}

class _EntregarSaldoDialogState extends State<_EntregarSaldoDialog> {
  late final TextEditingController _ctrl;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _ctrl =
        TextEditingController(text: widget.favorDisponible.toStringAsFixed(2));
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _confirmar() {
    final monto =
        double.tryParse(_ctrl.text.trim().replaceFirst(',', '.')) ?? 0;
    if (monto <= 0.005) {
      setState(() => _error = 'Ingrese un monto válido.');
      return;
    }
    if (monto - widget.favorDisponible > 0.005) {
      setState(() => _error =
          'No puede entregar más de ${formatoMoneda(widget.favorDisponible)}.');
      return;
    }
    Navigator.pop(context, monto);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('Entregar saldo a favor'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Saldo disponible: ${formatoMoneda(widget.favorDisponible)}',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _ctrl,
              autofocus: true,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Monto a entregar en efectivo',
                border: OutlineInputBorder(),
              ),
              onSubmitted: (_) => _confirmar(),
            ),
            if (_error.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(_error, style: TextStyle(fontSize: 12, color: scheme.error)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _confirmar,
          child: const Text('Entregar'),
        ),
      ],
    );
  }
}
