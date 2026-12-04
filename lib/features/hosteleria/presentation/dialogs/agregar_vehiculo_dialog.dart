/// Captura un vehículo que llega después del check-in.
library;

import 'package:flutter/material.dart';

import '../../../../core/models/hosteleria_models.dart';
import '../../../../core/utils/modal_sizing.dart';

Future<HostelVehiculoInput?> showAgregarVehiculoDialog(BuildContext context) {
  return showDialog<HostelVehiculoInput>(
    context: context,
    builder: (_) => const _AgregarVehiculoDialog(),
  );
}

class _AgregarVehiculoDialog extends StatefulWidget {
  const _AgregarVehiculoDialog();

  @override
  State<_AgregarVehiculoDialog> createState() => _AgregarVehiculoDialogState();
}

class _AgregarVehiculoDialogState extends State<_AgregarVehiculoDialog> {
  final _placa = TextEditingController();
  final _modelo = TextEditingController();
  final _placaFocus = FocusNode();
  String _error = '';

  @override
  void dispose() {
    _placa.dispose();
    _modelo.dispose();
    _placaFocus.dispose();
    super.dispose();
  }

  void _aceptar() {
    final placa = _placa.text.trim();
    if (placa.isEmpty) {
      setState(() => _error = 'Ingrese la placa del vehículo.');
      _placaFocus.requestFocus();
      return;
    }
    Navigator.pop(
      context,
      HostelVehiculoInput(
        placa: placa,
        modelo: _modelo.text.trim().isEmpty ? null : _modelo.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('Agregar vehículo'),
      content: SizedBox(
        width: modalContentWidth(context, max: 460),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _placa,
              focusNode: _placaFocus,
              autofocus: true,
              textCapitalization: TextCapitalization.characters,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Placa',
                hintText: 'Ej: ABC-1234',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _modelo,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _aceptar(),
              decoration: const InputDecoration(
                labelText: 'Modelo (opcional)',
                hintText: 'Ej: Toyota Corolla',
                border: OutlineInputBorder(),
              ),
            ),
            if (_error.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(_error, style: TextStyle(color: scheme.error)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton.icon(
          onPressed: _aceptar,
          icon: const Icon(Icons.add),
          label: const Text('Agregar'),
        ),
      ],
    );
  }
}
