import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/models/pos_models.dart';
import '../../../../core/utils/formato_moneda.dart';
import '../../data/hosteleria_providers.dart';
import '../dialogs/costo_tipo_dialog.dart';

/// Tarifas por tipo de habitación usadas en el check-in (modo local).
class TarifasTiposTab extends ConsumerWidget {
  const TarifasTiposTab({super.key});

  Future<void> _editar(
    BuildContext context,
    WidgetRef ref,
    TipoHabitacion tipo,
  ) async {
    final repo = ref.read(hosteleriaRepoProvider);
    if (repo == null) return;
    final ok = await showCostoTipoDialog(context, repo: repo, tipo: tipo);
    if (ok) ref.invalidate(hostelTiposHabitacionProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tipos = ref.watch(hostelTiposHabitacionProvider);
    final scheme = Theme.of(context).colorScheme;

    return tipos.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('Error al cargar tarifas: $e')),
      data: (lista) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(
              'El costo se agrega como deuda pendiente al hacer check-in.',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          ),
          Expanded(
            child: lista.isEmpty
                ? const Center(child: Text('No hay tipos de habitación'))
                : ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: lista.length,
                    itemBuilder: (context, i) {
                      final tipo = lista[i];
                      return Card(
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: scheme.primaryContainer,
                            child: Icon(Icons.hotel_outlined,
                                color: scheme.primary),
                          ),
                          title: Text(tipo.nombre,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w600)),
                          subtitle:
                              Text('Capacidad: ${tipo.capacidad} persona(s)'),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                formatoMoneda(tipo.costo),
                                style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: scheme.primary),
                              ),
                              const SizedBox(width: 8),
                              IconButton(
                                tooltip: 'Editar costo',
                                icon: const Icon(Icons.edit_outlined),
                                color: scheme.primary,
                                onPressed: () => _editar(context, ref, tipo),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
