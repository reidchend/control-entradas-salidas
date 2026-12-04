/// Observación de una estancia ocupada.
///
/// Si el check-in no registró notas, muestra un campo para agregarlas sin
/// cerrar la estancia. Si ya existen, las muestra y permite editarlas.
library;

import 'package:flutter/material.dart';

import '../../../../core/models/hosteleria_models.dart';
import '../../data/hosteleria_repository.dart';

class ObservacionEstanciaCard extends StatefulWidget {
  const ObservacionEstanciaCard({
    super.key,
    required this.reserva,
    required this.repo,
    required this.onGuardada,
  });

  final HostelReserva reserva;
  final HosteleriaRepository repo;

  /// Se llama después de guardar para que el modal refresque la pantalla.
  final VoidCallback onGuardada;

  @override
  State<ObservacionEstanciaCard> createState() =>
      _ObservacionEstanciaCardState();
}

class _ObservacionEstanciaCardState extends State<ObservacionEstanciaCard> {
  late final TextEditingController _ctrl;
  late bool _editando;
  bool _guardando = false;
  String _error = '';

  bool get _tieneNotas => (widget.reserva.notas ?? '').trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.reserva.notas?.trim() ?? '');
    _editando = !_tieneNotas;
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _guardar() async {
    final valor = _ctrl.text.trim();
    if (valor.isEmpty) {
      setState(() => _error = 'Escribí una observación antes de guardar.');
      return;
    }
    setState(() {
      _guardando = true;
      _error = '';
    });
    try {
      await widget.repo.actualizarNotasReserva(widget.reserva.id, valor);
      if (!mounted) return;
      setState(() {
        _guardando = false;
        _editando = false;
      });
      widget.onGuardada();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _guardando = false;
        _error = 'No se pudo guardar: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.primaryContainer.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.primary.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                backgroundColor: scheme.primaryContainer,
                child: Icon(Icons.notes_outlined,
                    color: scheme.onPrimaryContainer),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Observación de la estancia',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                      ),
                    ),
                    Text(
                      'Se guarda en la estancia actual',
                      style: TextStyle(
                        fontSize: 11,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (_tieneNotas && !_editando)
                TextButton(
                  onPressed: () => setState(() => _editando = true),
                  child: const Text('Editar'),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (_editando)
            TextField(
              controller: _ctrl,
              maxLines: 3,
              maxLength: 240,
              enabled: !_guardando,
              decoration: const InputDecoration(
                labelText: 'Observación',
                hintText: 'Ej. llegada tardía, solicitud especial...',
              ),
              onSubmitted: (_) => _guardar(),
            )
          else
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: scheme.surface.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: scheme.outlineVariant),
              ),
              child: Text(
                widget.reserva.notas!.trim(),
                style: TextStyle(fontSize: 13, color: scheme.onSurface),
              ),
            ),
          if (_error.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              _error,
              style: TextStyle(fontSize: 12, color: scheme.error),
            ),
          ],
          if (_editando) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                icon: _guardando
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: scheme.onPrimary,
                        ),
                      )
                    : const Icon(Icons.save_outlined),
                label:
                    Text(_guardando ? 'Guardando...' : 'Guardar observación'),
                onPressed: _guardando ? null : _guardar,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
