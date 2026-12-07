/// Diálogo para fijar la tasa de cambio USD -> Bs de Hostelería.
///
/// La tasa se guarda en la base local (`hosteleria_settings`) para que el
/// cajero pueda cobrar en bolívares aunque el POS de restaurante no esté
/// conectado. Se puede escribir a mano o consultar la tasa oficial del BCV.
library;

import 'package:flutter/material.dart';

import '../../../../core/utils/formato_moneda.dart';
import '../../../pos/data/tasa_bcv_service.dart';

Future<double?> showTasaCambioDialog(
  BuildContext context, {
  double inicial = 0,
  String actualizadaEn = '',
}) =>
    showDialog<double>(
      context: context,
      builder: (_) => _TasaCambioDialog(
        inicial: inicial,
        actualizadaEn: actualizadaEn,
      ),
    );

class _TasaCambioDialog extends StatefulWidget {
  const _TasaCambioDialog({required this.inicial, required this.actualizadaEn});

  final double inicial;
  final String actualizadaEn;

  @override
  State<_TasaCambioDialog> createState() => _TasaCambioDialogState();
}

class _TasaCambioDialogState extends State<_TasaCambioDialog> {
  late final TextEditingController _ctrl = TextEditingController(
    text: widget.inicial > 0 ? widget.inicial.toStringAsFixed(4) : '',
  );
  bool _consultando = false;
  String? _error;

  double get _valor =>
      double.tryParse(_ctrl.text.trim().replaceAll(',', '.')) ?? 0;

  String get _fecha {
    final fecha = DateTime.tryParse(widget.actualizadaEn);
    if (fecha == null) return '';
    return '${fecha.day.toString().padLeft(2, '0')}/'
        '${fecha.month.toString().padLeft(2, '0')}/${fecha.year} '
        '${fecha.hour.toString().padLeft(2, '0')}:'
        '${fecha.minute.toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _consultarBcv() async {
    setState(() {
      _consultando = true;
      _error = null;
    });
    try {
      final tasa = await TasaBcvService().obtenerTasaBcv();
      if (!mounted) return;
      setState(() {
        _ctrl.text = tasa.toStringAsFixed(4);
        _consultando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _consultando = false;
        _error = 'No se pudo consultar el BCV: $e';
      });
    }
  }

  void _guardar() {
    if (_valor <= 0) {
      setState(() => _error = 'Escriba una tasa mayor que 0.');
      return;
    }
    Navigator.pop(context, _valor);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('Tasa de cambio'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Se usa para mostrar y cobrar los métodos en bolívares. '
              'Los montos del libro se siguen guardando en dólares.',
              style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _ctrl,
              autofocus: true,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Bolívares por 1 dólar',
                hintText: 'Ej: 36.5000',
                prefixText: 'Bs ',
                border: OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _guardar(),
            ),
            if (_valor > 0) ...[
              const SizedBox(height: 8),
              Text(
                'Tasa: ${formatoTasa(_valor)} Bs / \$',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: scheme.primary,
                ),
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                OutlinedButton.icon(
                  onPressed: _consultando ? null : _consultarBcv,
                  icon: _consultando
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh, size: 17),
                  label: Text(_consultando ? 'Consultando…' : 'Consultar BCV'),
                ),
                const SizedBox(width: 10),
                if (_fecha.isNotEmpty)
                  Expanded(
                    child: Text(
                      'Última: $_fecha',
                      style: TextStyle(
                        fontSize: 11,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              SelectableText(
                _error!,
                style: TextStyle(color: scheme.error, fontSize: 12),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(onPressed: _guardar, child: const Text('Guardar tasa')),
      ],
    );
  }
}
