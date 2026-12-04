/// Acompañantes y vehículos registrados en una estancia.
///
/// [PersonasEstanciaCard] los carga desde `hosteleria_reserva_personas` y
/// `hosteleria_vehiculos`; [PersonasEstanciaContenido] es la parte visual y
/// recibe los datos ya cargados (también se usa en pruebas de widget).
library;

import 'package:flutter/material.dart';

import '../../../../core/models/hosteleria_models.dart';
import '../../data/hosteleria_repository.dart';

class PersonasEstanciaCard extends StatefulWidget {
  const PersonasEstanciaCard({
    super.key,
    required this.reserva,
    required this.repo,
  });

  final HostelReserva reserva;
  final HosteleriaRepository repo;

  @override
  State<PersonasEstanciaCard> createState() => _PersonasEstanciaCardState();
}

class _PersonasEstanciaCardState extends State<PersonasEstanciaCard> {
  bool _cargando = true;
  String? _error;
  List<HostelPersona> _personas = const [];
  List<HostelVehiculo> _vehiculos = const [];

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    try {
      final personas =
          await widget.repo.getPersonasDeReserva(widget.reserva.id);
      final vehiculos =
          await widget.repo.getVehiculosDeReserva(widget.reserva.id);
      if (!mounted) return;
      setState(() {
        _personas = personas;
        _vehiculos = vehiculos;
        _cargando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'No se pudieron cargar los acompañantes: $e';
        _cargando = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PersonasEstanciaContenido(
      personas: _personas,
      vehiculos: _vehiculos,
      cargando: _cargando,
      error: _error,
    );
  }
}

class PersonasEstanciaContenido extends StatelessWidget {
  const PersonasEstanciaContenido({
    super.key,
    required this.personas,
    this.vehiculos = const [],
    this.cargando = false,
    this.error,
  });

  final List<HostelPersona> personas;
  final List<HostelVehiculo> vehiculos;
  final bool cargando;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final texto = Theme.of(context).textTheme;
    final acompanantes = personas
        .where((p) => !p.esTitular && p.huesped != null)
        .toList(growable: false);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.28),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.groups_outlined, size: 20, color: scheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Acompañantes',
                  style: texto.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
              ),
              if (!cargando && error == null)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                  decoration: BoxDecoration(
                    color: scheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${acompanantes.length}',
                    style: texto.labelSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: scheme.onSecondaryContainer,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (cargando)
            Row(
              children: [
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 10),
                Text(
                  'Cargando acompañantes…',
                  style: texto.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            )
          else if (error != null)
            Text(
              error!,
              style: texto.bodySmall?.copyWith(color: scheme.error),
            )
          else if (acompanantes.isEmpty)
            Text(
              'Sin acompañantes registrados.',
              style: texto.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            )
          else
            for (final persona in acompanantes) _PersonaRow(persona: persona),
          if (!cargando && error == null && vehiculos.isNotEmpty) ...[
            Divider(height: 22, color: scheme.outlineVariant),
            Row(
              children: [
                Icon(Icons.directions_car_outlined,
                    size: 18, color: scheme.primary),
                const SizedBox(width: 8),
                Text(
                  vehiculos.length == 1
                      ? 'Vehículo'
                      : 'Vehículos (${vehiculos.length})',
                  style: texto.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            for (final v in vehiculos)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Text(
                  (v.modelo == null || v.modelo!.trim().isEmpty)
                      ? v.placa
                      : '${v.placa} · ${v.modelo}',
                  style: texto.bodyMedium?.copyWith(
                    color: scheme.onSurface,
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _PersonaRow extends StatelessWidget {
  const _PersonaRow({required this.persona});

  final HostelPersona persona;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final texto = Theme.of(context).textTheme;
    final h = persona.huesped;
    final nombre = h?.nombreCompleto ?? '';
    final doc = h?.documento;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          CircleAvatar(
            radius: 15,
            backgroundColor: scheme.primaryContainer,
            child: Text(
              _iniciales(nombre),
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: scheme.onPrimaryContainer,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  nombre.isEmpty ? 'Acompañante sin nombre' : nombre,
                  style: texto.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
                  ),
                ),
                if (doc != null && doc.trim().isNotEmpty)
                  Text(
                    'Documento: $doc',
                    style: texto.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _iniciales(String nombre) {
  final partes =
      nombre.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (partes.isEmpty) return '?';
  return partes.take(2).map((p) => p[0].toUpperCase()).join();
}
