import 'package:flutter/material.dart';

import '../../../../core/models/hosteleria_models.dart';
import '../../../../core/utils/formato_moneda.dart';
import '../../data/grupo_models.dart';
import '../../data/hosteleria_repository.dart';
import 'grupo_form_dialog.dart';
import 'pagar_grupo_dialog.dart';

/// Detalle de un grupo: habitaciones, clientes y deuda pendiente.
///
/// Permite cobrar todo el grupo de una vez o cada habitación por separado.
Future<bool> showGrupoDetalleDialog(
  BuildContext context, {
  required HosteleriaRepository repo,
  required int grupoId,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => _GrupoDetalleDialog(repo: repo, grupoId: grupoId),
  );
  return ok ?? false;
}

class _GrupoDetalleDialog extends StatefulWidget {
  const _GrupoDetalleDialog({required this.repo, required this.grupoId});

  final HosteleriaRepository repo;
  final int grupoId;

  @override
  State<_GrupoDetalleDialog> createState() => _GrupoDetalleDialogState();
}

class _GrupoDetalleDialogState extends State<_GrupoDetalleDialog> {
  GrupoResumen? _resumen;
  bool _cargando = true;
  bool _huboCambios = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() => _cargando = true);
    try {
      final resumen = await widget.repo.getGrupoResumen(widget.grupoId);
      if (!mounted) return;
      setState(() {
        _resumen = resumen;
        _cargando = false;
        _error = '';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _cargando = false;
        _error = 'No se pudo cargar el grupo: $e';
      });
    }
  }

  Future<void> _editar() async {
    final resumen = _resumen;
    if (resumen == null) return;
    final grupo = await showGrupoFormDialog(
      context,
      repo: widget.repo,
      grupo: resumen.grupo,
    );
    if (grupo == null || !mounted) return;
    _huboCambios = true;
    await _cargar();
  }

  Future<void> _cobrarTodo() async {
    final resumen = _resumen;
    if (resumen == null) return;
    final ok = await showPagarGrupoDialog(
      context,
      repo: widget.repo,
      resumen: resumen,
    );
    if (ok && mounted) {
      _huboCambios = true;
      await _cargar();
    }
  }

  Future<void> _cobrarEstancia(GrupoEstancia estancia) async {
    final resumen = _resumen;
    if (resumen == null) return;
    final ok = await showPagarGrupoDialog(
      context,
      repo: widget.repo,
      resumen: resumen,
      soloReservaId: estancia.reserva.id,
    );
    if (ok && mounted) {
      _huboCambios = true;
      await _cargar();
    }
  }

  /// Nombra a [estancia] como líder del grupo (su titular responde por él).
  Future<void> _asignarLider(GrupoEstancia estancia) async {
    try {
      await widget.repo.asignarLiderGrupo(
        grupoId: widget.grupoId,
        huespedId: estancia.reserva.huespedId,
      );
      if (!mounted) return;
      _huboCambios = true;
      await _cargar();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'No se pudo asignar el líder: $e');
    }
  }

  Future<void> _archivar() async {
    final resumen = _resumen;
    if (resumen == null) return;
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Archivar grupo'),
        content: Text(
          'Se archivará "${resumen.grupo.nombre}". Sus habitaciones seguirán '
          'visibles y podrán cobrarse de forma individual, pero ya no '
          'aparecerán dentro del grupo.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Archivar'),
          ),
        ],
      ),
    );
    if (confirmar != true) return;
    await widget.repo.archivarGrupo(resumen.grupo.id);
    if (!mounted) return;
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final resumen = _resumen;

    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.groups_2_outlined, size: 22),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              resumen?.grupo.nombre ?? 'Grupo',
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (resumen?.tieneDeuda ?? false)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: scheme.errorContainer,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                formatoMoneda(resumen!.deudaTotal),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: scheme.onErrorContainer,
                ),
              ),
            ),
        ],
      ),
      content: SizedBox(
        width: 720,
        child: _cargando
            ? const SizedBox(
                height: 120,
                child: Center(child: CircularProgressIndicator()),
              )
            : resumen == null
                ? Text(_error.isEmpty ? 'Grupo no encontrado' : _error)
                : _contenido(resumen, scheme),
      ),
      actions: [
        if (resumen != null) ...[
          TextButton(
            onPressed: _cargando ? null : _editar,
            child: const Text('Editar'),
          ),
          TextButton(
            onPressed: _cargando ? null : _archivar,
            child: const Text('Archivar'),
          ),
        ],
        TextButton(
          onPressed: () => Navigator.pop(context, _huboCambios),
          child: const Text('Cerrar'),
        ),
        FilledButton.icon(
          onPressed:
              _cargando || (resumen?.tieneDeuda != true) ? null : _cobrarTodo,
          icon: const Icon(Icons.payments_outlined, size: 18),
          label: const Text('Cobrar grupo'),
        ),
      ],
    );
  }

  Widget _contenido(GrupoResumen resumen, ColorScheme scheme) {
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if ((resumen.grupo.notas ?? '').trim().isNotEmpty) ...[
            Text(
              resumen.grupo.notas!,
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 10),
          ],
          Row(
            children: [
              _dato('Habitaciones', '${resumen.habitaciones}'),
              const SizedBox(width: 24),
              _dato('Pendiente', formatoMoneda(resumen.deudaTotal)),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(
                resumen.tieneLider ? Icons.star : Icons.star_border,
                size: 16,
                color: resumen.tieneLider
                    ? scheme.primary
                    : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  resumen.tieneLider
                      ? 'Líder: ${resumen.liderNombre}'
                          '${resumen.liderEstancia != null ? ' · Hab. ${resumen.liderEstancia!.habitacion}' : ''}'
                      : 'Sin líder asignado · toque la estrella de una habitación',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: resumen.tieneLider
                        ? scheme.onSurface
                        : scheme.onSurfaceVariant,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (resumen.estancias.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: Text(
                  'Este grupo todavía no tiene habitaciones asignadas.',
                  style:
                      TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
                ),
              ),
            )
          else
            Container(
              decoration: BoxDecoration(
                border: Border.all(color: scheme.outlineVariant),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                children: [
                  for (var i = 0; i < resumen.estancias.length; i++) ...[
                    if (i > 0) Divider(height: 1, color: scheme.outlineVariant),
                    _filaEstancia(resumen.estancias[i], scheme),
                  ],
                ],
              ),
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
    );
  }

  Widget _dato(String etiqueta, String valor) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(etiqueta, style: const TextStyle(fontSize: 11)),
        Text(
          valor,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
        ),
      ],
    );
  }

  Widget _filaEstancia(GrupoEstancia estancia, ColorScheme scheme) {
    final r = estancia.reserva;
    final ocupada = r.estado == HostelReservaEstado.ocupada;
    final esLider =
        estancia.reserva.huespedId == _resumen?.grupo.liderHuespedId;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      child: Row(
        children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: ocupada
                ? scheme.primaryContainer
                : scheme.surfaceContainerHighest,
            child: Text(
              estancia.habitacion,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: ocupada
                    ? scheme.onPrimaryContainer
                    : scheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        estancia.huesped,
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w600),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (esLider) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(
                          color: scheme.primaryContainer,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          'Líder',
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.bold,
                            color: scheme.onPrimaryContainer,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                Text(
                  '${ocupada ? 'Ocupada' : 'Reservada'} · '
                  '${_fecha(r.fechaIngreso)} → ${_fecha(r.fechaSalida)}',
                  style:
                      TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip:
                esLider ? 'Líder actual del grupo' : 'Nombrar líder del grupo',
            onPressed: esLider ? null : () => _asignarLider(estancia),
            icon: Icon(
              esLider ? Icons.star : Icons.star_border,
              size: 18,
              color: esLider ? scheme.primary : scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 4),
          Text(
            formatoMoneda(estancia.deuda),
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color:
                  estancia.tieneDeuda ? scheme.error : scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 6),
          TextButton(
            onPressed:
                estancia.tieneDeuda ? () => _cobrarEstancia(estancia) : null,
            child: const Text('Cobrar'),
          ),
        ],
      ),
    );
  }

  static String _fecha(DateTime d) => '${d.day.toString().padLeft(2, '0')}/'
      '${d.month.toString().padLeft(2, '0')}';
}
