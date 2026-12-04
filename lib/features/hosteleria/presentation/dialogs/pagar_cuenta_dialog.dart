import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formato_moneda.dart';
import '../../data/cuenta_models.dart';
import '../../data/hosteleria_repository.dart';
import '../../data/metodo_pago_models.dart';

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
/// muestra el resultado antes de confirmar.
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
  final TextEditingController _montoCtrl = TextEditingController();
  late final Set<int> _seleccionadas = {
    for (final c in widget.cuentas) c.id,
  };
  List<MetodoPago> _metodos = const [MetodoPago.efectivoPorDefecto];
  String _metodo = MetodoPago.efectivo;
  bool _usarFavor = false;
  bool _cargando = true;
  bool _guardando = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _montoCtrl.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    try {
      final metodos = await widget.repo.cuentas.metodosPago();
      if (!mounted) return;
      setState(() {
        _metodos = metodos.where((m) => m.activo).toList();
        if (_metodos.isEmpty) {
          _metodos = const [MetodoPago.efectivoPorDefecto];
        }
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

  MetodoPago get _seleccionado => _metodos.firstWhere(
        (m) => m.codigo == _metodo,
        orElse: () => MetodoPago.efectivoPorDefecto,
      );

  double get _recibido =>
      double.tryParse(_montoCtrl.text.trim().replaceAll(',', '.')) ?? 0;

  double get _totalSeleccionado => widget.cuentas
      .where((c) => _seleccionadas.contains(c.id))
      .fold(0.0, (sum, c) => sum + c.saldoPendiente);

  double get _favorAplicado {
    if (!_usarFavor || widget.favorDisponible <= 0) return 0;
    // El repositorio consume saldo a favor solo hasta cubrir la deuda
    // seleccionada; el aviso debe mostrar el mismo número.
    final falta = _totalSeleccionado - _recibido;
    if (falta <= 0) return 0;
    return widget.favorDisponible < falta ? widget.favorDisponible : falta;
  }

  Future<void> _confirmar() async {
    if (_seleccionadas.isEmpty) {
      setState(() => _error = 'Seleccione al menos una deuda.');
      return;
    }
    if (_recibido <= 0 && _favorAplicado <= 0) {
      setState(() => _error = 'Ingrese el monto recibido o use saldo a favor.');
      return;
    }
    setState(() {
      _guardando = true;
      _error = '';
    });
    try {
      final resultado = await widget.repo.cuentas.registrarPago(
        pago: PagoCheckin(
          metodo: _metodo,
          montoRecibido: _recibido,
          usarSaldoFavor: _usarFavor,
          cuentaIds: _seleccionadas.toList(),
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
    final metodo = _seleccionado;
    final total = _totalSeleccionado;

    return AlertDialog(
      title: const Text('Pagar deudas'),
      content: SizedBox(
        width: 430,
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
                      ),
                    ],
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: _metodo,
                      decoration: const InputDecoration(
                        labelText: 'Método de pago',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        for (final m in _metodos)
                          DropdownMenuItem(
                              value: m.codigo, child: Text(m.nombre)),
                      ],
                      onChanged: (v) =>
                          setState(() => _metodo = v ?? MetodoPago.efectivo),
                    ),
                    if (metodo.requiereMontoRecibido) ...[
                      const SizedBox(height: 12),
                      TextField(
                        controller: _montoCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: InputDecoration(
                          labelText: _usarFavor
                              ? 'Monto recibido (opcional)'
                              : 'Monto recibido',
                          hintText: 'Ej: 25.00',
                          border: const OutlineInputBorder(),
                          helperText: 'Cantidad entregada por el cliente',
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ],
                    const SizedBox(height: 14),
                    _resultado(_recibido + _favorAplicado, total),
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

  Widget _resultado(double pagando, double deuda) {
    final scheme = Theme.of(context).colorScheme;
    final diff = pagando - deuda;
    late final IconData icono;
    late final Color color;
    late final String texto;
    if (pagando <= 0) {
      (icono, color, texto) = (
        Icons.info_outline,
        scheme.onSurfaceVariant,
        'Ingrese el monto recibido para calcular el resultado.',
      );
    } else if (diff.abs() < 0.005) {
      (icono, color, texto) = (
        Icons.check_circle_outline,
        appColor(context, 'success'),
        'Pago exacto. Las deudas seleccionadas quedan saldadas.',
      );
    } else if (diff < 0) {
      (icono, color, texto) = (
        Icons.warning_amber_outlined,
        appColor(context, 'warning'),
        'Faltan ${formatoMoneda(-diff)}. Quedarán pendientes.',
      );
    } else {
      (icono, color, texto) = (
        Icons.account_balance_wallet_outlined,
        appColor(context, 'info'),
        'Sobra ${formatoMoneda(diff)}. Quedará como saldo a favor.',
      );
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icono, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(texto, style: TextStyle(color: color, fontSize: 12.5)),
          ),
        ],
      ),
    );
  }
}
