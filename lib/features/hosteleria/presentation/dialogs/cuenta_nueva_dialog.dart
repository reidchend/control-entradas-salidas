import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/models/hosteleria_models.dart';
import '../../data/cuenta_models.dart';
import '../../data/hosteleria_providers.dart';
import '../../data/hosteleria_repository.dart';

enum AccionCargo {
  pendiente,
  pagarAhora,
  usarFavor,
}

class CuentaNuevaResultado {
  const CuentaNuevaResultado({
    required this.cuentaId,
    required this.huespedId,
    required this.accion,
  });

  final int cuentaId;
  final int huespedId;
  final AccionCargo accion;
}

/// Alta manual de una deuda pendiente o de un saldo a favor.
/// Devuelve el resultado para que el caller pueda abrir el pago si corresponde.
Future<CuentaNuevaResultado?> showCuentaNuevaDialog(
  BuildContext context, {
  required HosteleriaRepository repo,
  int? huespedId,
  int? reservaId,
  String tipoInicial = CuentaTipo.deuda,
}) async {
  return showDialog<CuentaNuevaResultado>(
    context: context,
    builder: (_) => CuentaNuevaDialog(
      repo: repo,
      huespedId: huespedId,
      reservaId: reservaId,
      tipoInicial: tipoInicial,
    ),
  );
}

class CuentaNuevaDialog extends ConsumerStatefulWidget {
  const CuentaNuevaDialog({
    super.key,
    required this.repo,
    this.huespedId,
    this.reservaId,
    this.tipoInicial = CuentaTipo.deuda,
  });

  final HosteleriaRepository repo;
  final int? huespedId;
  final int? reservaId;
  final String tipoInicial;

  @override
  ConsumerState<CuentaNuevaDialog> createState() => _CuentaNuevaDialogState();
}

class _CuentaNuevaDialogState extends ConsumerState<CuentaNuevaDialog> {
  final _docCtrl = TextEditingController();
  final _montoCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _docFocus = FocusNode();

  HostelHuesped? _huesped;
  CuentaResumen? _resumenCliente;
  late String _tipo;
  AccionCargo _accion = AccionCargo.pendiente;
  bool _buscando = false;
  bool _guardando = false;
  String _error = '';

  bool get _clienteFijo => widget.huespedId != null;

  @override
  void initState() {
    super.initState();
    _tipo = widget.tipoInicial;
    if (_clienteFijo) _cargarClienteFijo();
  }

  Future<void> _cargarClienteFijo() async {
    _huesped = await widget.repo.getHuespedById(widget.huespedId!);
    await _cargarResumen();
    if (mounted) setState(() {});
  }

  Future<void> _cargarResumen() async {
    final id = _huesped?.id;
    if (id == null) return;
    try {
      final resumen = await widget.repo.cuentas.resumen(id);
      if (!mounted) return;
      setState(() => _resumenCliente = resumen);
    } catch (_) {
      // No bloquear el alta si falla el resumen.
    }
  }

  @override
  void dispose() {
    _docCtrl.dispose();
    _montoCtrl.dispose();
    _descCtrl.dispose();
    _docFocus.dispose();
    super.dispose();
  }

  Future<void> _buscar() async {
    final doc = _docCtrl.text.trim();
    if (doc.isEmpty) {
      setState(() => _error = 'Escriba el documento del cliente.');
      _docFocus.requestFocus();
      return;
    }
    setState(() {
      _buscando = true;
      _error = '';
    });
    try {
      final huesped = await widget.repo.buscarHuespedPorDocumento(doc);
      if (!mounted) return;
      setState(() {
        _buscando = false;
        _huesped = huesped;
        _resumenCliente = null;
        if (huesped == null) {
          _error =
              'No hay cliente con ese documento. Regístrelo en el check-in.';
        }
      });
      if (huesped != null) await _cargarResumen();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _buscando = false;
        _error = 'Error al buscar: $e';
      });
    }
  }

  Future<void> _guardar() async {
    if (_huesped == null) {
      setState(() => _error = 'Seleccione un cliente.');
      return;
    }
    final monto = double.tryParse(
          _montoCtrl.text.trim().replaceFirst(',', '.'),
        ) ??
        0;
    if (monto <= 0) {
      setState(() => _error = 'El monto debe ser mayor que 0.');
      return;
    }
    final descripcion = _descCtrl.text.trim().isEmpty
        ? (_tipo == CuentaTipo.favor ? 'Saldo a favor' : 'Cargo manual')
        : _descCtrl.text.trim();
    setState(() {
      _guardando = true;
      _error = '';
    });
    try {
      final cuentaId = await widget.repo.cuentas.agregar(
        huespedId: _huesped!.id,
        reservaId: widget.reservaId,
        tipo: _tipo,
        monto: monto,
        descripcion: descripcion,
      );
      ref.invalidate(hostelResumenesCuentasProvider);
      ref.invalidate(hostelEstadoProvider);
      if (mounted) {
        Navigator.pop(
          context,
          CuentaNuevaResultado(
            cuentaId: cuentaId,
            huespedId: _huesped!.id,
            accion: _accion,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _guardando = false;
        _error = 'Error al guardar: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final monto = double.tryParse(
          _montoCtrl.text.trim().replaceFirst(',', '.'),
        ) ??
        0;
    final favorDisponible = _resumenCliente?.favor ?? 0;
    final deudaActual = _resumenCliente?.deuda ?? 0;
    final tieneFavor = favorDisponible > 0.005;
    final puedeUsarFavor = _tipo == CuentaTipo.deuda && tieneFavor && monto > 0;

    return AlertDialog(
      title: const Text('Nuevo cargo'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!_clienteFijo) ...[
                TextField(
                  controller: _docCtrl,
                  focusNode: _docFocus,
                  autofocus: true,
                  onSubmitted: (_) => _buscar(),
                  decoration: InputDecoration(
                    labelText: 'Documento del cliente',
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      tooltip: 'Buscar',
                      icon: const Icon(Icons.search),
                      onPressed: _buscando ? null : _buscar,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (_huesped != null)
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Cliente: ${_huesped!.nombreCompleto}',
                        style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: scheme.onPrimaryContainer),
                      ),
                      if (_resumenCliente != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          'Deuda actual: \$${deudaActual.toStringAsFixed(2)} · '
                          'A favor: \$${favorDisponible.toStringAsFixed(2)}',
                          style: TextStyle(
                              fontSize: 11,
                              color: scheme.onPrimaryContainer
                                  .withValues(alpha: 0.85)),
                        ),
                      ],
                    ],
                  ),
                ),
              if (_clienteFijo && _huesped == null)
                const Text('Cargando cliente…'),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _tipo,
                decoration: const InputDecoration(
                  labelText: 'Tipo',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final tipo in CuentaTipo.opciones)
                    DropdownMenuItem(
                      value: tipo,
                      child: Text(CuentaTipo.label(tipo)),
                    ),
                ],
                onChanged: (v) => setState(() {
                  _tipo = v ?? CuentaTipo.deuda;
                  if (_tipo != CuentaTipo.deuda) {
                    _accion = AccionCargo.pendiente;
                  }
                }),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _montoCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Monto',
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _descCtrl,
                decoration: const InputDecoration(
                  labelText: 'Descripción (opcional)',
                  hintText: 'Ej: Lavandería, minibar...',
                  border: OutlineInputBorder(),
                ),
              ),
              if (_tipo == CuentaTipo.deuda) ...[
                const SizedBox(height: 14),
                Text('¿Cómo se va a cobrar?',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurfaceVariant)),
                const SizedBox(height: 4),
                RadioListTile<AccionCargo>(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Dejar pendiente',
                      style: TextStyle(fontSize: 13)),
                  subtitle: const Text('Se suma a la deuda del cliente',
                      style: TextStyle(fontSize: 11)),
                  value: AccionCargo.pendiente,
                  groupValue: _accion,
                  onChanged: (v) => setState(() => _accion = v!),
                ),
                RadioListTile<AccionCargo>(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Cobrar ahora',
                      style: TextStyle(fontSize: 13)),
                  subtitle: const Text('Abrir pago al guardar el cargo',
                      style: TextStyle(fontSize: 11)),
                  value: AccionCargo.pagarAhora,
                  groupValue: _accion,
                  onChanged: (v) => setState(() => _accion = v!),
                ),
                RadioListTile<AccionCargo>(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    'Usar saldo a favor'
                    '${tieneFavor ? ' (\$${favorDisponible.toStringAsFixed(2)} disp.)' : ''}',
                    style: TextStyle(
                        fontSize: 13,
                        color: tieneFavor ? null : scheme.onSurfaceVariant),
                  ),
                  subtitle: Text(
                    tieneFavor
                        ? 'Descontar de su saldo a favor al guardar'
                        : 'El cliente no tiene saldo a favor',
                    style: TextStyle(
                        fontSize: 11,
                        color: tieneFavor ? null : scheme.onSurfaceVariant),
                  ),
                  value: AccionCargo.usarFavor,
                  groupValue: _accion,
                  onChanged:
                      tieneFavor ? (v) => setState(() => _accion = v!) : null,
                ),
                if (_accion == AccionCargo.usarFavor && puedeUsarFavor)
                  Padding(
                    padding: const EdgeInsets.only(left: 12, top: 2),
                    child: Text(
                      monto <= favorDisponible + 0.005
                          ? 'Se cubrirá completo con saldo a favor.'
                          : 'Se usarán \$${favorDisponible.toStringAsFixed(2)} del saldo a favor y quedarán \$${(monto - favorDisponible).toStringAsFixed(2)} pendientes.',
                      style: TextStyle(
                          fontSize: 11,
                          color: scheme.primary,
                          fontStyle: FontStyle.italic),
                    ),
                  ),
              ],
              if (_error.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(_error, style: TextStyle(color: scheme.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _guardando ? null : () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _guardando ? null : _guardar,
          child: Text(_guardando ? 'Guardando…' : 'Guardar'),
        ),
      ],
    );
  }
}
