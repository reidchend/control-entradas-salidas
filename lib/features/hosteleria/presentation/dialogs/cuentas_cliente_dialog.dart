import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formato_moneda.dart';
import '../../data/cuenta_models.dart';
import '../../data/hosteleria_providers.dart';
import '../../data/hosteleria_repository.dart';
import '../../data/metodo_pago_models.dart';
import '../widgets/cuenta_item_card.dart';
import '../widgets/pago_item_card.dart';
import 'cuenta_nueva_dialog.dart';
import 'pagar_cuenta_dialog.dart';

/// Libro del cliente: un saldo claro (`debe − haber`) y la historia de cada
/// operación, con sus asientos vinculados por `pago_id` y `referencia`.
Future<void> showCuentasClienteDialog(
  BuildContext context, {
  required HosteleriaRepository repo,
  required int huespedId,
}) async {
  await showDialog<void>(
    context: context,
    builder: (_) => CuentasClienteDialog(repo: repo, huespedId: huespedId),
  );
}

class CuentasClienteDialog extends ConsumerStatefulWidget {
  const CuentasClienteDialog({
    super.key,
    required this.repo,
    required this.huespedId,
  });

  final HosteleriaRepository repo;
  final int huespedId;

  @override
  ConsumerState<CuentasClienteDialog> createState() =>
      _CuentasClienteDialogState();
}

class _CuentasClienteDialogState extends ConsumerState<CuentasClienteDialog> {
  CuentaResumen? _resumen;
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
      final resumen = await widget.repo.cuentas.resumen(widget.huespedId);
      final pagos = await widget.repo.cuentas.historialPagos(widget.huespedId);
      if (!mounted) return;
      setState(() {
        _resumen = resumen;
        _pagos = pagos;
        _cargando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _cargando = false;
        _error = 'Error al cargar la cuenta: $e';
      });
    }
  }

  Future<void> _nueva(String tipo) async {
    final resultado = await showCuentaNuevaDialog(
      context,
      repo: widget.repo,
      huespedId: widget.huespedId,
      tipoInicial: tipo,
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
          huespedId: widget.huespedId,
        );
        if (mounted) {
          final msg = res.aplicado > 0.005
              ? 'Se aplicó ${formatoMoneda(res.aplicado)} del saldo a favor.'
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
      final cuenta = _resumen?.cuentas
          .where((c) => c.id == resultado.cuentaId && c.saldoPendiente > 0.005)
          .firstOrNull;
      if (cuenta != null) {
        final ok = await showPagarCuentasDialog(
          context,
          repo: widget.repo,
          cuentas: [cuenta],
          resumen: _resumen,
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
    final ok = await showPagarCuentasDialog(
      context,
      repo: widget.repo,
      cuentas: deudas,
      resumen: resumen,
    );
    if (!ok || !mounted) return;
    ref.invalidate(hostelEstadoProvider);
    ref.invalidate(hostelResumenesCuentasProvider);
    await _cargar();
  }

  Future<void> _entregarSaldo() async {
    final resumen = _resumen;
    if (resumen == null || !resumen.tieneFavor) return;
    final monto = await showDialog<double>(
      context: context,
      builder: (_) => _EntregarSaldoDialog(favorDisponible: resumen.favor),
    );
    if (monto == null || !mounted) return;
    try {
      await widget.repo.cuentas.entregarSaldoAFavor(
        huespedId: widget.huespedId,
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

  Map<int, CuentaItem> get _cuentasPorId => {
        for (final c in _resumen?.cuentas ?? const <CuentaItem>[]) c.id: c,
      };

  /// Reconstruye cuánto quedaba pendiente de cada cuenta después de cada pago,
  /// recorriendo los pagos del más antiguo al más nuevo.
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

  /// Los asientos ya contados dentro de un pago se muestran en la tarjeta del
  /// pago. Solo quedan sueltos los cargos/créditos independientes y las deudas
  /// parciales que todavía tienen saldo pendiente.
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

  @override
  Widget build(BuildContext context) {
    final resumen = _resumen;
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text(
        resumen == null ? 'Cuenta del cliente' : 'Cuenta de ${resumen.nombre}',
      ),
      content: SizedBox(
        width: 480,
        height: 500,
        child: _cargando
            ? const Center(child: CircularProgressIndicator())
            : _error.isNotEmpty
                ? Center(
                    child: Text(_error, style: TextStyle(color: scheme.error)))
                : resumen == null
                    ? const Center(child: Text('Sin datos de cuenta'))
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _SaldoPrincipal(resumen: resumen),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: FilledButton.icon(
                                  onPressed: resumen.tieneDeuda ? _pagar : null,
                                  icon: const Icon(Icons.payments_outlined),
                                  label: const Text('Pagar deudas'),
                                ),
                              ),
                              if (resumen.tieneFavor) ...[
                                const SizedBox(width: 8),
                                FilledButton.tonalIcon(
                                  onPressed: _entregarSaldo,
                                  icon: const Icon(
                                      Icons.account_balance_wallet_outlined),
                                  label: const Text('Entregar saldo'),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 10),
                          Expanded(
                            child: DefaultTextStyle(
                              style: const TextStyle(fontSize: 12),
                              child: ListView(
                                children: [
                                  Text('Asientos del libro · debe / haber',
                                      style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: scheme.onSurfaceVariant)),
                                  const SizedBox(height: 4),
                                  if (_asientosSueltos.isEmpty &&
                                      _pagos.isEmpty)
                                    const Text('Sin movimientos todavía')
                                  else
                                    ..._asientosSueltos.map(
                                      (c) => CuentaItemCard(
                                        item: c,
                                        onMarcarPagada: _pagar,
                                      ),
                                    ),
                                  if (_pagos.isNotEmpty) ...[
                                    const SizedBox(height: 12),
                                    Text('Operaciones de pago',
                                        style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: scheme.onSurfaceVariant)),
                                    const SizedBox(height: 4),
                                    ..._pagos.map((p) => PagoItemCard(
                                          pago: p,
                                          cuentasPorId: _cuentasPorId,
                                          saldoTrasPago:
                                              _saldoTrasPagoPorPagoId[p.id] ??
                                                  const {},
                                        )),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cerrar'),
        ),
        FilledButton.tonal(
          onPressed: () => _nueva(CuentaTipo.favor),
          child: const Text('Agregar a favor'),
        ),
        FilledButton.icon(
          onPressed: () => _nueva(CuentaTipo.deuda),
          icon: const Icon(Icons.add),
          label: const Text('Nueva deuda'),
        ),
      ],
    );
  }
}

class _SaldoPrincipal extends StatelessWidget {
  const _SaldoPrincipal({required this.resumen});

  final CuentaResumen resumen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final deuda = resumen.deuda;
    final favor = resumen.favor;
    final tieneDeuda = deuda > 0.005;
    final tieneFavor = favor > 0.005;
    final color = tieneDeuda
        ? appColor(context, 'warning')
        : appColor(context, 'success');

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tieneDeuda
                ? 'Cuenta con deudas pendientes'
                : tieneFavor
                    ? 'Cuenta con saldo a favor'
                    : 'Cuenta saldada',
            style: TextStyle(
                fontSize: 13, fontWeight: FontWeight.w700, color: color),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 20,
            runSpacing: 8,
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
                monto: formatoMoneda(favor),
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
                fontSize: 18, fontWeight: FontWeight.w800, color: color)),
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
