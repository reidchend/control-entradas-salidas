import 'package:flutter/material.dart';

import '../../../../core/utils/formato_moneda.dart';
import '../../data/cuenta_models.dart';
import '../../data/grupo_models.dart';
import '../../data/hosteleria_repository.dart';
import '../../data/metodo_pago_models.dart';
import '../widgets/pago_multi_form.dart';
import 'tasa_cambio_dialog.dart';

/// Cobra las deudas pendientes de un grupo de habitaciones.
///
/// Si [soloReservaId] no es nulo, solo se ofrecen las deudas de esa estancia
/// (cobro individual dentro del grupo). Si se deja nulo se pueden cobrar todas
/// las habitaciones en una sola operación.
Future<bool> showPagarGrupoDialog(
  BuildContext context, {
  required HosteleriaRepository repo,
  required GrupoResumen resumen,
  int? soloReservaId,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => _PagarGrupoDialog(
      repo: repo,
      resumen: resumen,
      soloReservaId: soloReservaId,
    ),
  );
  return ok ?? false;
}

class _PagarGrupoDialog extends StatefulWidget {
  const _PagarGrupoDialog({
    required this.repo,
    required this.resumen,
    this.soloReservaId,
  });

  final HosteleriaRepository repo;
  final GrupoResumen resumen;
  final int? soloReservaId;

  @override
  State<_PagarGrupoDialog> createState() => _PagarGrupoDialogState();
}

class _PagarGrupoDialogState extends State<_PagarGrupoDialog> {
  List<CuentaItem> _deudas = const [];
  final Set<int> _seleccionadas = <int>{};
  List<MetodoPago> _metodos = const [MetodoPago.efectivoPorDefecto];
  List<LineaPago> _lineas = const [];
  double _tasa = 0;
  String _tasaActualizadaEn = '';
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
      var deudas = await widget.repo.cuentas
          .deudasPendientesGrupo(widget.resumen.grupo.id);
      final filtro = widget.soloReservaId;
      if (filtro != null) {
        deudas = deudas.where((d) => d.reservaId == filtro).toList();
      }
      final tasa = await widget.repo.cuentas.tasaCambio();
      final tasaFecha = await widget.repo.cuentas.tasaCambioActualizadaEn();
      if (!mounted) return;
      setState(() {
        _deudas = deudas;
        _seleccionadas
          ..clear()
          ..addAll(deudas.map((d) => d.id));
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
        _error = 'No se pudieron cargar las deudas: $e';
        _cargando = false;
      });
    }
  }

  double get _totalSeleccionado => _deudas
      .where((d) => _seleccionadas.contains(d.id))
      .fold(0.0, (sum, d) => sum + d.saldoPendiente);

  double get _totalLineas =>
      _lineas.fold<double>(0, (sum, linea) => sum + linea.montoUsd);

  String _habitacionDe(CuentaItem cuenta) {
    final estancia = widget.resumen.estancias
        .where((e) => e.reserva.id == cuenta.reservaId)
        .firstOrNull;
    return estancia?.habitacion ?? '';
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
    if (_totalLineas <= 0.005) {
      setState(() => _error = 'Agregue un cobro.');
      return;
    }
    setState(() {
      _guardando = true;
      _error = '';
    });
    try {
      final resultado = await widget.repo.cuentas.registrarPagoGrupo(
        pago: PagoCheckin(
          metodo:
              _lineas.isNotEmpty ? _lineas.first.metodo : MetodoPago.efectivo,
          montoRecibido: _totalLineas,
          cuentaIds: _seleccionadas.toList(),
          lineas: _lineas,
        ),
        cuentaIds: _seleccionadas.toList(),
        grupoId: widget.resumen.grupo.id,
        grupoNombre: widget.resumen.grupo.nombre,
      );
      if (!mounted) return;
      final mensaje = resultado.exceso > 0.005
          ? 'Cobro grupal registrado. Quedó '
              '${formatoMoneda(resultado.exceso)} a favor.'
          : resultado.aplicado + 0.005 < _totalSeleccionado
              ? 'Cobro parcial. Quedan '
                  '${formatoMoneda(_totalSeleccionado - resultado.aplicado)} '
                  'pendientes.'
              : 'Habitaciones seleccionadas saldadas correctamente.';
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context, true);
      messenger.showSnackBar(SnackBar(content: Text(mensaje)));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _guardando = false;
        _error = 'No se pudo registrar el cobro: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final total = _totalSeleccionado;

    return AlertDialog(
      title: Text(
        widget.soloReservaId == null
            ? 'Cobrar grupo · ${widget.resumen.grupo.nombre}'
            : 'Cobrar habitación · ${widget.resumen.grupo.nombre}',
      ),
      content: SizedBox(
        width: 600,
        child: _cargando
            ? const SizedBox(
                height: 120,
                child: Center(child: CircularProgressIndicator()),
              )
            : _deudas.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.check_circle_outline,
                            size: 48, color: scheme.primary),
                        const SizedBox(height: 10),
                        const Text('No hay deudas pendientes'),
                        const SizedBox(height: 4),
                        Text(
                          'Las habitaciones de este grupo están al día.',
                          style: TextStyle(
                              fontSize: 12, color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  )
                : SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Seleccione las habitaciones a cobrar:',
                                style: TextStyle(
                                    fontSize: 12,
                                    color: scheme.onSurfaceVariant),
                              ),
                            ),
                            TextButton(
                              onPressed: () => setState(() {
                                if (_seleccionadas.length == _deudas.length) {
                                  _seleccionadas.clear();
                                } else {
                                  _seleccionadas
                                    ..clear()
                                    ..addAll(_deudas.map((d) => d.id));
                                }
                              }),
                              child: Text(
                                _seleccionadas.length == _deudas.length
                                    ? 'Quitar todas'
                                    : 'Todas',
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        ..._deudas.map(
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
                            title: Text(
                              [
                                if (_habitacionDe(c).isNotEmpty)
                                  'Hab. ${_habitacionDe(c)}',
                                c.huespedNombre ?? 'Cliente',
                                c.descripcion,
                              ].join(' · '),
                              style: const TextStyle(fontSize: 12.5),
                            ),
                            secondary: Text(
                              formatoMoneda(c.saldoPendiente),
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700),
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
                              Text(
                                formatoMoneda(total),
                                style: const TextStyle(
                                    fontSize: 15, fontWeight: FontWeight.bold),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        PagoMultiForm(
                          metodos: _metodos,
                          total: total,
                          credito: 0,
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
                            style:
                                TextStyle(color: scheme.error, fontSize: 12.5),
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
          onPressed:
              _guardando || _cargando || _deudas.isEmpty ? null : _confirmar,
          child: Text(_guardando ? 'Guardando…' : 'Confirmar cobro'),
        ),
      ],
    );
  }
}
