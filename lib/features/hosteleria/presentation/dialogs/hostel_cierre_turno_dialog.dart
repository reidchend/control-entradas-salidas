import 'package:flutter/material.dart';

import '../../../../core/models/pos_cierre_models.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../pos/data/reporte_cierre_texto.dart';

/// Diálogo de cierre del turno de Hostelería.
///
/// Devuelve `true` si el usuario confirma. La persistencia (y el aviso del
/// reporte generado) los hace el flujo llamador. El envío por WhatsApp está
/// desactivado por ahora.
Future<bool> showHostelCierreTurnoDialog(
  BuildContext context,
  CierreCaja cierre,
) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _HostelCierreTurnoDialog(cierre: cierre),
  );
  return result ?? false;
}

class _HostelCierreTurnoDialog extends StatelessWidget {
  const _HostelCierreTurnoDialog({required this.cierre});

  final CierreCaja cierre;

  String _duracion() {
    final a = DateTime.tryParse(cierre.abiertaEn);
    final b = DateTime.tryParse(cierre.cerradaEn);
    if (a == null || b == null) return 'Desconocida';
    final d = b.difference(a);
    return '${d.inHours}h ${d.inMinutes % 60}m';
  }

  bool get _turnoCorto {
    final a = DateTime.tryParse(cierre.abiertaEn);
    if (a == null) return false;
    return DateTime.now().difference(a).inHours < 8;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final c = cierre;

    return AlertDialog(
      title: Row(
        children: [
          Icon(Icons.lock_clock, color: scheme.primary),
          const SizedBox(width: 8),
          const Expanded(child: Text('Cierre de turno · Hostelería')),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_turnoCorto) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  border: Border.all(color: scheme.outlineVariant),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Icon(Icons.warning_amber_rounded,
                        color: appColor(context, 'warning')),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Turno corto: ${_duracion()} (< 8h). '
                        'Verifica que el corte sea correcto antes de confirmar.',
                        style: TextStyle(
                          color: scheme.onSurfaceVariant,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],
            Text('Resumen del corte',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            _Fila('Caja inicial', '\$${fmtNumCierre(c.cajaInicial)}'),
            _Fila('Total cobrado', '\$${fmtNumCierre(c.totalVentas)}'),
            const Divider(height: 16),
            _Fila(
              'Caja final',
              '\$${fmtNumCierre(c.cajaFinal)}',
              bold: true,
              color: scheme.primary,
            ),
            if (c.reporteSimple.porUsuario.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text('Participantes',
                  style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              for (final u in c.reporteSimple.porUsuario)
                _Fila(
                  '${u.nombre}${u.esAperturista ? ' (aperturó)' : ''}',
                  '${u.ventas} cobros · \$${fmtNumCierre(u.total)}',
                ),
            ],
            const SizedBox(height: 16),
            Text('Detalles de la sesión',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            _Fila('Aperturó', c.usuarioNombre),
            if (c.cerradoPorNombre.isNotEmpty)
              _Fila('Cerró', c.cerradoPorNombre),
            _Fila('Apertura', fmtFechaCierre(c.abiertaEn)),
            _Fila('Cierre', fmtFechaCierre(c.cerradaEn)),
            _Fila('Duración', _duracion()),
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: scheme.primaryContainer.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Icon(Icons.info_outline,
                      size: 18, color: scheme.onPrimaryContainer),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Al confirmar se cierra el turno y se guarda el corte. '
                      'El reporte se genera, pero el envío por WhatsApp está '
                      'desactivado por ahora.',
                      style: TextStyle(
                          fontSize: 12, color: scheme.onPrimaryContainer),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                icon: const Icon(Icons.check_circle),
                label: const Text('Confirmar cierre'),
                onPressed: () => Navigator.pop(context, true),
              ),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancelar'),
            ),
          ],
        ),
      ),
    );
  }
}

class _Fila extends StatelessWidget {
  const _Fila(this.label, this.valor, {this.bold = false, this.color});

  final String label;
  final String valor;
  final bool bold;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: Theme.of(context).textTheme.bodyMedium),
          Text(
            valor,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontWeight: bold ? FontWeight.bold : FontWeight.normal,
                  color: color,
                ),
          ),
        ],
      ),
    );
  }
}
