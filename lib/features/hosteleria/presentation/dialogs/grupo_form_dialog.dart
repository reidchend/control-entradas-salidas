import 'package:flutter/material.dart';

import '../../../../core/models/hosteleria_models.dart';
import '../../data/hosteleria_repository.dart';

/// Crea o edita un grupo de habitaciones (empresa / evento).
///
/// Retorna el grupo guardado, o `null` si se canceló.
Future<HostelGrupo?> showGrupoFormDialog(
  BuildContext context, {
  required HosteleriaRepository repo,
  HostelGrupo? grupo,
}) async {
  return showDialog<HostelGrupo>(
    context: context,
    builder: (_) => _GrupoFormDialog(repo: repo, grupo: grupo),
  );
}

class _GrupoFormDialog extends StatefulWidget {
  const _GrupoFormDialog({required this.repo, this.grupo});

  final HosteleriaRepository repo;
  final HostelGrupo? grupo;

  @override
  State<_GrupoFormDialog> createState() => _GrupoFormDialogState();
}

class _GrupoFormDialogState extends State<_GrupoFormDialog> {
  late final TextEditingController _nombre =
      TextEditingController(text: widget.grupo?.nombre ?? '');
  late final TextEditingController _notas =
      TextEditingController(text: widget.grupo?.notas ?? '');
  late String _colorSeleccionado =
      widget.grupo?.color ?? _coloresDisponibles.first.key;
  bool _guardando = false;
  String _error = '';

  /// Colores disponibles para la franja visual del grupo en el grid.
  static const List<MapEntry<String, Color>> _coloresDisponibles = [
    MapEntry('#4CAF50', Colors.green),
    MapEntry('#2196F3', Colors.blue),
    MapEntry('#9C27B0', Colors.purple),
    MapEntry('#FF9800', Colors.orange),
    MapEntry('#009688', Colors.teal),
    MapEntry('#795548', Colors.brown),
    MapEntry('#607D8B', Colors.blueGrey),
    MapEntry('#E91E63', Colors.pink),
  ];

  bool get _esEdicion => widget.grupo != null;

  @override
  void dispose() {
    _nombre.dispose();
    _notas.dispose();
    super.dispose();
  }

  Future<void> _guardar() async {
    final nombre = _nombre.text.trim();
    if (nombre.isEmpty) {
      setState(() => _error = 'Escriba un nombre para el grupo.');
      return;
    }
    setState(() {
      _guardando = true;
      _error = '';
    });
    try {
      final HostelGrupo grupo;
      if (_esEdicion) {
        await widget.repo.actualizarGrupo(
          widget.grupo!.id,
          nombre: nombre,
          notas: _notas.text,
          color: _colorSeleccionado,
        );
        grupo = (await widget.repo.getGrupo(widget.grupo!.id))!;
      } else {
        grupo = await widget.repo.crearGrupo(
          nombre: nombre,
          notas: _notas.text,
          color: _colorSeleccionado,
        );
      }
      if (!mounted) return;
      Navigator.pop(context, grupo);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _guardando = false;
        _error = 'No se pudo guardar el grupo: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text(_esEdicion ? 'Editar grupo' : 'Nuevo grupo'),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _nombre,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Nombre o empresa',
                hintText: 'Ej. Empresa XYZ, Congreso médico',
                border: OutlineInputBorder(),
              ),
              onSubmitted: (_) => _guardando ? null : _guardar(),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _notas,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'Notas (opcional)',
                hintText: 'Contacto, facturación, observaciones…',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Las habitaciones se cobran juntas por defecto, pero también '
              'puede cobrar cada una por separado.',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            Text(
              'Color del grupo',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final entry in _coloresDisponibles)
                  GestureDetector(
                    onTap: () => setState(() => _colorSeleccionado = entry.key),
                    child: CircleAvatar(
                      backgroundColor: entry.value,
                      radius: 14,
                      child: _colorSeleccionado == entry.key
                          ? const Icon(
                              Icons.check,
                              color: Colors.white,
                              size: 16,
                            )
                          : null,
                    ),
                  ),
              ],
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
