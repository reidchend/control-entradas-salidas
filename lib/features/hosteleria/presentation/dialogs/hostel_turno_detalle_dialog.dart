import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/models/pos_cierre_models.dart';
import '../../../pos/data/reporte_cierre_texto.dart';
import '../../data/hostel_reporte_cierre_texto.dart';
import '../../data/hosteleria_providers.dart';

/// Detalle de un turno cerrado de Hostelería: caja, participantes y el texto
/// del reporte generado (envío por WhatsApp desactivado por ahora).
Future<void> showHostelTurnoDetalleDialog(
  BuildContext context, {
  required int sesionId,
  required String titulo,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _HostelTurnoDetalleDialog(
      sesionId: sesionId,
      titulo: titulo,
    ),
  );
}

class _HostelTurnoDetalleDialog extends ConsumerWidget {
  const _HostelTurnoDetalleDialog({
    required this.sesionId,
    required this.titulo,
  });

  final int sesionId;
  final String titulo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(hostelTurnosRepoProvider);
    final scheme = Theme.of(context).colorScheme;

    return AlertDialog(
      title: Text(titulo),
      content: SizedBox(
        width: 560,
        child: FutureBuilder<CierreCaja?>(
          future: repo?.getCierre(sesionId),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const SizedBox(
                height: 120,
                child: Center(child: CircularProgressIndicator()),
              );
            }
            final cierre = snapshot.data;
            if (cierre == null) {
              return const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Text(
                  'No se encontró el detalle guardado de este turno.',
                  textAlign: TextAlign.center,
                ),
              );
            }
            final texto = hostelReporteCierreTexto(cierre);
            return SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  _Fila('Aperturó', cierre.usuarioNombre),
                  if (cierre.cerradoPorNombre.isNotEmpty)
                    _Fila('Cerró', cierre.cerradoPorNombre),
                  _Fila('Apertura', fmtFechaCierre(cierre.abiertaEn)),
                  _Fila('Cierre', fmtFechaCierre(cierre.cerradaEn)),
                  _Fila('Duración', duracionCierreTexto(cierre)),
                  const Divider(height: 20),
                  _Fila('Caja inicial', '\$${fmtNumCierre(cierre.cajaInicial)}'),
                  _Fila('Total cobrado', '\$${fmtNumCierre(cierre.totalVentas)}'),
                  _Fila(
                    'Caja final',
                    '\$${fmtNumCierre(cierre.cajaFinal)}',
                    bold: true,
                    color: scheme.primary,
                  ),
                  if (cierre.reporteSimple.porUsuario.isNotEmpty) ...[
                    const Divider(height: 20),
                    Text('Participantes',
                        style: Theme.of(context).textTheme.titleSmall),
                    for (final u in cierre.reporteSimple.porUsuario)
                      _Fila(
                        '${u.nombre}${u.esAperturista ? ' (aperturó)' : ''}',
                        '${u.ventas} cobros · \$${fmtNumCierre(u.total)}',
                      ),
                  ],
                  const SizedBox(height: 16),
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: const Text('Reporte generado'),
                    subtitle: Text(
                      'El envío por WhatsApp está desactivado por ahora.',
                      style: TextStyle(
                          fontSize: 12, color: scheme.onSurfaceVariant),
                    ),
                    children: [
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: SelectableText(
                          texto,
                          style: const TextStyle(fontSize: 12, height: 1.4),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          onPressed: () async {
                            await Clipboard.setData(
                                ClipboardData(text: texto));
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Reporte copiado'),
                                duration: Duration(seconds: 2),
                              ),
                            );
                          },
                          icon: const Icon(Icons.copy, size: 18),
                          label: const Text('Copiar reporte'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cerrar'),
        ),
      ],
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
