import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/hosteleria_providers.dart';
import '../../data/metodo_pago_models.dart';

/// Configuración de métodos de pago del check-in.
///
/// Por ahora Efectivo es el único método habilitado y solo pide el monto
/// recibido. La tabla ya guarda requisitos para agregar otros métodos después.
class MetodosPagoTab extends ConsumerWidget {
  const MetodosPagoTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final metodosAsync = ref.watch(hostelMetodosPagoProvider);

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.payments_outlined, color: scheme.primary),
                const SizedBox(width: 10),
                const Text(
                  'Métodos de pago',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Estos métodos se ofrecen al pagar la habitación durante el check-in.',
              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5),
            ),
            const SizedBox(height: 16),
            metodosAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => _Mensaje(
                icono: Icons.error_outline,
                texto: 'No se pudieron cargar los métodos: $e',
                color: scheme.error,
              ),
              data: (metodos) {
                if (metodos.isEmpty) {
                  return const _Mensaje(
                    icono: Icons.info_outline,
                    texto: 'No hay métodos de pago activos.',
                  );
                }
                return Column(
                  children: [
                    for (final m in metodos) _MetodoCard(metodo: m),
                    const SizedBox(height: 16),
                    _Mensaje(
                      icono: Icons.info_outline,
                      texto:
                          'Por ahora solo Efectivo está habilitado para cobrar. '
                          'Los demás métodos se agregarán más adelante.',
                      color: scheme.onSurfaceVariant,
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _MetodoCard extends StatelessWidget {
  const _MetodoCard({required this.metodo});

  final MetodoPago metodo;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: scheme.primaryContainer,
                  child: Icon(Icons.money, color: scheme.onPrimaryContainer),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(metodo.nombre,
                          style: const TextStyle(
                              fontWeight: FontWeight.w600, fontSize: 15)),
                      Text('Código: ${metodo.codigo}',
                          style: TextStyle(
                              fontSize: 11, color: scheme.onSurfaceVariant)),
                    ],
                  ),
                ),
                Chip(
                  avatar: const Icon(Icons.check_circle_outline, size: 16),
                  label: const Text('Activo'),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text('Requisitos al cobrar',
                style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurfaceVariant)),
            const SizedBox(height: 8),
            if (metodo.requisitos.isEmpty)
              Text('Ninguno', style: TextStyle(color: scheme.onSurfaceVariant))
            else
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final r in metodo.requisitos)
                    Chip(
                      label: Text(MetodoPagoRequisito.etiqueta(r)),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _Mensaje extends StatelessWidget {
  const _Mensaje({
    required this.icono,
    required this.texto,
    this.color,
  });

  final IconData icono;
  final String texto;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final c = color ?? scheme.onSurfaceVariant;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icono, size: 18, color: c),
        const SizedBox(width: 8),
        Expanded(
          child: Text(texto, style: TextStyle(color: c, fontSize: 12.5)),
        ),
      ],
    );
  }
}
