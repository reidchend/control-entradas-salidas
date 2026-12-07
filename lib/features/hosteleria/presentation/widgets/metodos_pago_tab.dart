import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/hosteleria_providers.dart';
import '../../data/metodo_pago_models.dart';
import 'metodo_pago_visual.dart';

/// Configuración de métodos de pago.
///
/// El catálogo se siembra en la base local y aquí se muestra qué requisitos
/// pide cada método al cobrar. La tasa USD -> Bs se administra desde el modal
/// de pago, que es donde se necesita.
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
              'Estos métodos se ofrecen al cobrar deudas y en el paso de pago '
              'del check-in. Se pueden combinar varios en una misma operación.',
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
                      texto: 'Los montos del libro se guardan en dólares. Los '
                          'métodos en bolívares usan la tasa configurada en el '
                          'modal de pago y muestran su equivalente en USD.',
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
    final color = MetodoPagoVisual.color(metodo.codigo);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: color.withValues(alpha: 0.16),
                  child: Icon(
                    MetodoPagoVisual.icono(metodo.codigo),
                    color: color,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(metodo.nombre,
                          style: const TextStyle(
                              fontWeight: FontWeight.w600, fontSize: 15)),
                      Text(
                        MetodoPagoVisual.descripcion(metodo.codigo),
                        style: TextStyle(
                            fontSize: 11, color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                Chip(
                  avatar: Icon(
                    metodo.esBs ? Icons.currency_exchange : Icons.attach_money,
                    size: 15,
                  ),
                  label: Text(metodo.esBs ? 'Bolívares' : 'Dólares'),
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
