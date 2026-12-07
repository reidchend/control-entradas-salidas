import 'package:flutter/material.dart';

import '../../../../core/utils/formato_moneda.dart';
import '../../data/cuenta_models.dart';
import '../../data/hosteleria_repository.dart';
import '../../data/metodo_pago_models.dart';
import '../widgets/pago_multi_form.dart';
import 'tasa_cambio_dialog.dart';

/// Abre el modal de pago con una o varias deudas seleccionables.
/// Mantiene una firma de compatibilidad para una sola cuenta.
Future<bool> showPagarCuentaDialog(
  BuildContext context, {
  required HosteleriaRepository repo,
  required CuentaItem cuenta,
  CuentaResumen? resumen,
}) =>
    showPagarCuentasDialog(
      context,
      repo: repo,
      cuentas: [cuenta],
      resumen: resumen,
    );

Future<bool> showPagarCuentasDialog(
  BuildContext context, {
  required HosteleriaRepository repo,
  required List<CuentaItem> cuentas,
  CuentaResumen? resumen,
}) async {
  final deudas = cuentas.where((c) => c.esDeuda && c.pendiente).toList();
  if (deudas.isEmpty) return false;
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => PagarCuentasDialog(
      repo: repo,
      cuentas: deudas,
      favorDisponible: resumen?.favor ?? 0,
    ),
  );
  return ok ?? false;
}

/// Modal de pago: elige qué deudas paga, aplica saldo a favor si quiere y
/// arma el cobro con uno o varios métodos antes de confirmar.
class PagarCuentasDialog extends StatefulWidget {
  const PagarCuentasDialog({
    super.key,
    required this.repo,
    required this.cuentas,
    required this.favorDisponible,
  });

  final HosteleriaRepository repo;
  final List<CuentaItem> cuentas;
  final double favorDisponible;

  @override
  State<PagarCuentasDialog> createState() => _PagarCuentasDialogState();
}

class _PagarCuentasDialogState extends State<PagarCuentasDialog> {
  late final Set<int> _seleccionadas = {
    for (final c in widget.cuentas) c.id,
  };
  List<MetodoPago> _metodos = const [MetodoPago.efectivoPorDefecto];
  List<LineaPago> _lineas = const [];
  double _tasa = 0;
  String _tasaActualizadaEn = '';
  bool _usarFavor = false;
  bool _cargando = true;
  bool _guardando = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    try {
      final metodos = await widget.repo.cuentas.metodosPago();
      final tasa = await widget.repo.cuentas.tasaCambio();
      final tasaFecha = await widget.repo.cuentas.tasaCambioActualizadaEn();
      if (!mounted) return;
      setState(() {
        _metodos = metodos.where((m) => m.activo).toList();
        if (_metodos.isEmpty) {
          _metodos = const [MetodoPago.efectivoPorDefecto];
        }
        _tasa = tasa;
        _tasaActualizadaEn = tasaFecha;
        _cargando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'No se pudieron cargar los métodos de pago: $e';
        _cargando = false;
      });
    }
  }

  double get _totalSeleccionado => widget.cuentas
      .where((c) => _seleccionadas.contains(c.id))
      .fold(0.0, (sum, c) => sum + c.saldoPendiente);

  double get _totalLineas =>
      _lineas.fold<double>(0, (sum, linea) => sum + linea.montoUsd);

  double get _favorAplicado {
    if (!_usarFavor || widget.favorDisponible <= 0) return 0;
    final falta = _totalSeleccionado - _totalLineas;
    if (falta <= 0.005) return 0;
    return widget.favorDisponible < falta ? widget.favorDisponible : falta;
  }

  Future<void> _editarTasa() async {
    final nueva = await showTasaCambioDialog(
      context,
      inicial: _tasa,
      actualizadaEn: _tasaActualizadaEn,
    );
    if (nueva == null || nueva <= 0 || !mounted) return;
    try {
      await widget.repo.cuentas.guardarTasaCambio(nueva);
      final fecha = await widget.repo.cuentas.tasaCambioActualizadaEn();
      if (!mounted) return;
      setState(() {
        _tasa = nueva;
        _tasaActualizadaEn = fecha;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'No se pudo guardar la tasa: $e');
    }
  }

  Future<void> _confirmar() async {
    if (_seleccionadas.isEmpty) {
      setState(() => _error = 'Seleccione al menos una deuda.');
      return;
    }
    if (_totalLineas <= 0.005 && _favorAplicado <= 0.005) {
      setState(() => _error = 'Agregue un cobro o use saldo a favor.');
      return;
    }
    setState(() {
      _guardando = true;
      _error = '';
    });
    try {
      final resultado = await widget.repo.cuentas.registrarPago(
        pago: PagoCheckin(
          metodo:
              _lineas.isNotEmpty ? _lineas.first.metodo : MetodoPago.efectivo,
          montoRecibido: _totalLineas,
          usarSaldoFavor: _favorAplicado > 0.005,
          cuentaIds: _seleccionadas.toList(),
          lineas: _lineas,
        ),
        huespedId: widget.cuentas.first.huespedId,
      );
      if (!mounted) return;
      final mensaje = resultado.exceso > 0.005
          ? 'Pago registrado. Quedó ${formatoMoneda(resultado.exceso)} a favor.'
          : resultado.aplicado + 0.005 < _totalSeleccionado
              ? 'Pago incompleto. Quedan '
                  '${formatoMoneda(_totalSeleccionado - resultado.aplicado)} '
                  'pendientes.'
              : 'Deudas seleccionadas saldadas correctamente.';
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context, true);
      messenger.showSnackBar(SnackBar(content: Text(mensaje)));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _guardando = false;
        _error = 'No se pudo registrar el pago: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final total = _totalSeleccionado;

    return AlertDialog(
      title: const Text('Pagar deudas'),
      content: SizedBox(
        width: 560,
        child: _cargando
            ? const SizedBox(
                height: 120, child: Center(child: CircularProgressIndicator()))
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Seleccione las deudas que va a pagar:',
                      style: TextStyle(
                          fontSize: 12, color: scheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 6),
                    ...widget.cuentas.map(
                      (c) => CheckboxListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        value: _seleccionadas.contains(c.id),
                        onChanged: (v) => setState(() {
                          if (v ?? false) {
                            _seleccionadas.add(c.id);
                          } else {
                            _seleccionadas.remove(c.id);
                          }
                        }),
                        title: Text(c.descripcion,
                            style: const TextStyle(fontSize: 12.5)),
                        secondary: Text(
                          formatoMoneda(c.saldoPendiente),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Total seleccionado',
                              style: TextStyle(fontSize: 12)),
                          Text(formatoMoneda(total),
                              style: const TextStyle(
                                  fontSize: 15, fontWeight: FontWeight.bold)),
                        ],
                      ),
                    ),
                    if (widget.favorDisponible > 0.005) ...[
                      const SizedBox(height: 8),
                      CheckboxListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        value: _usarFavor,
                        onChanged: (v) =>
                            setState(() => _usarFavor = v ?? false),
                        title: Text(
                          'Usar saldo a favor (${formatoMoneda(widget.favorDisponible)})',
                          style: const TextStyle(fontSize: 12.5),
                        ),
                        subtitle: const Text(
                          'Se aplica después de los cobros, sin descontarlo automáticamente.',
                          style: TextStyle(fontSize: 10.5),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    PagoMultiForm(
                      metodos: _metodos,
                      total: total,
                      credito: _favorAplicado,
                      tasa: _tasa,
                      tasaActualizadaEn: _tasaActualizadaEn,
                      onLineasChanged: (lineas) =>
                          setState(() => _lineas = lineas),
                      onEditarTasa: _editarTasa,
                    ),
                    if (_error.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      SelectableText(
                        _error,
                        style: TextStyle(color: scheme.error, fontSize: 12.5),
                      ),
                    ],
                  ],
                ),
              ),
      ),
      actions: [
        TextButton(
          onPressed: _guardando ? null : () => Navigator.pop(context, false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _guardando || _cargando ? null : _confirmar,
          child: Text(_guardando ? 'Guardando…' : 'Confirmar pago'),
        ),
      ],
    );
  }
}
