import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/formato_moneda.dart';
import '../../data/grupo_models.dart';
import '../../data/hosteleria_providers.dart';
import '../dialogs/grupo_detalle_dialog.dart';
import '../dialogs/grupo_form_dialog.dart';

/// Tercera vista de Hostelería: grupos de habitaciones (empresas / eventos).
class GruposPanel extends ConsumerStatefulWidget {
  const GruposPanel({super.key});

  @override
  ConsumerState<GruposPanel> createState() => _GruposPanelState();
}

class _GruposPanelState extends ConsumerState<GruposPanel> {
  final _buscarCtrl = TextEditingController();
  String _q = '';

  @override
  void dispose() {
    _buscarCtrl.dispose();
    super.dispose();
  }

  Future<void> _nuevo() async {
    final repo = ref.read(hosteleriaRepoProvider);
    if (repo == null) return;
    final grupo = await showGrupoFormDialog(context, repo: repo);
    if (grupo == null || !mounted) return;
    ref.invalidate(hostelGruposResumenProvider);
    await showGrupoDetalleDialog(
      context,
      repo: repo,
      grupoId: grupo.id,
    );
    ref.invalidate(hostelGruposResumenProvider);
    ref.invalidate(hostelEstadoProvider);
  }

  Future<void> _abrir(GrupoResumen resumen) async {
    final repo = ref.read(hosteleriaRepoProvider);
    if (repo == null) return;
    await showGrupoDetalleDialog(
      context,
      repo: repo,
      grupoId: resumen.grupo.id,
    );
    ref.invalidate(hostelGruposResumenProvider);
    ref.invalidate(hostelEstadoProvider);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final grupoAsync = ref.watch(hostelGruposResumenProvider);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _buscarCtrl,
                  onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
                  decoration: const InputDecoration(
                    labelText: 'Buscar grupo o empresa',
                    prefixIcon: Icon(Icons.search),
                    border: OutlineInputBorder(),
                    contentPadding: EdgeInsets.symmetric(vertical: 8),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              FilledButton.icon(
                onPressed: _nuevo,
                icon: const Icon(Icons.add),
                label: const Text('Nuevo grupo'),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Empresas o eventos con varias habitaciones · cobro conjunto o individual',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          ),
        ),
        Expanded(
          child: grupoAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.error_outline, size: 48, color: scheme.error),
                  const SizedBox(height: 8),
                  Text('Error al cargar grupos: $e'),
                ],
              ),
            ),
            data: (lista) {
              final filtrados = _q.isEmpty
                  ? lista
                  : lista
                      .where((g) => g.grupo.nombre.toLowerCase().contains(_q))
                      .toList();
              if (filtrados.isEmpty) {
                return Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.groups_2_outlined,
                          size: 56, color: scheme.onSurfaceVariant),
                      const SizedBox(height: 12),
                      Text(lista.isEmpty
                          ? 'No hay grupos registrados'
                          : 'Ningún grupo coincide con la búsqueda'),
                      const SizedBox(height: 6),
                      Text(
                        'Cree un grupo para hospedar a varios empleados de una empresa.',
                        style: TextStyle(
                            fontSize: 12, color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                );
              }
              return ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: filtrados.length,
                itemBuilder: (context, i) => _GrupoCard(
                  resumen: filtrados[i],
                  onTap: () => _abrir(filtrados[i]),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _GrupoCard extends StatelessWidget {
  const _GrupoCard({required this.resumen, required this.onTap});

  final GrupoResumen resumen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final grupo = resumen.grupo;
    final notas = (grupo.notas ?? '').trim();
    final lider = resumen.liderNombre;
    final detalles = [
      if (lider != null) 'Líder: $lider',
      if (notas.isNotEmpty) notas,
    ];

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: scheme.primaryContainer,
                child: Icon(Icons.groups_2_outlined,
                    color: scheme.onPrimaryContainer),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      grupo.nombre,
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.bold),
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${resumen.habitaciones} habitación'
                      '${resumen.habitaciones == 1 ? '' : 'es'}'
                      '${detalles.isEmpty ? '' : ' · ${detalles.join(' · ')}'}',
                      style: TextStyle(
                          fontSize: 12, color: scheme.onSurfaceVariant),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    formatoMoneda(resumen.deudaTotal),
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: resumen.tieneDeuda
                          ? scheme.error
                          : scheme.onSurfaceVariant,
                    ),
                  ),
                  Text(
                    resumen.tieneDeuda ? 'pendiente' : 'al día',
                    style:
                        TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
              const SizedBox(width: 6),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}
