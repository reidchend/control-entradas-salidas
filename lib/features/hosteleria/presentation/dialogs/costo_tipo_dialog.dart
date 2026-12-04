import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/models/pos_models.dart';
import '../../data/hosteleria_providers.dart';
import '../../data/hosteleria_repository.dart';

/// Edita el costo que se cargará al hacer check-in en un tipo de habitación.
Future<bool> showCostoTipoDialog(
  BuildContext context, {
  required HosteleriaRepository repo,
  required TipoHabitacion tipo,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => CostoTipoDialog(repo: repo, tipo: tipo),
  );
  return ok ?? false;
}

class CostoTipoDialog extends ConsumerStatefulWidget {
  const CostoTipoDialog({
    super.key,
    required this.repo,
    required this.tipo,
  });

  final HosteleriaRepository repo;
  final TipoHabitacion tipo;

  @override
  ConsumerState<CostoTipoDialog> createState() => _CostoTipoDialogState();
}

class _CostoTipoDialogState extends ConsumerState<CostoTipoDialog> {
  late final TextEditingController _ctrl;
  bool _guardando = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.tipo.costo.toStringAsFixed(2));
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _guardar() async {
    final costo = double.tryParse(_ctrl.text.trim().replaceFirst(',', '.'));
    if (costo == null || costo < 0) {
      setState(() => _error = 'Ingrese un monto válido (0 o mayor).');
      return;
    }
    setState(() {
      _guardando = true;
      _error = '';
    });
    try {
      await widget.repo.actualizarCostoTipo(widget.tipo.id, costo);
      ref.invalidate(hostelTiposHabitacionProvider);
      if (mounted) Navigator.pop(context, true);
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
    return AlertDialog(
      title: Text('Costo · ${widget.tipo.nombre}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Se cargará como deuda al hacer check-in en una habitación de este tipo.',
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _ctrl,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Costo por noche / OP',
              border: const OutlineInputBorder(),
            ),
          ),
          if (_error.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(_error, style: TextStyle(color: scheme.error)),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _guardando ? null : () => Navigator.pop(context, false),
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
