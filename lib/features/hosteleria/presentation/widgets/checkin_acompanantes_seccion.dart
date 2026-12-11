import 'package:flutter/material.dart';

import '../../../../core/models/hosteleria_models.dart';
import '../forms/huesped_draft.dart';
import 'checkin_seccion_ui.dart';

/// Sección de acompañantes de la estancia, limitada por la capacidad.
class AcompanantesSeccion extends StatelessWidget {
  const AcompanantesSeccion({
    super.key,
    required this.acompanantes,
    required this.personas,
    required this.capacidad,
    required this.guardando,
    required this.onAgregar,
    required this.onEditar,
    required this.onEliminar,
  });

  final List<HuespedDraft> acompanantes;
  final int personas;
  final int capacidad;
  final bool guardando;
  final VoidCallback onAgregar;
  final ValueChanged<int> onEditar;
  final ValueChanged<int> onEliminar;

  bool get _puedeAgregar => personas < capacidad;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: SeccionTitulo(
                  titulo: 'Acompañantes ($personas/$capacidad)'),
            ),
            const SizedBox(width: 4),
            TextButton.icon(
              onPressed: guardando || !_puedeAgregar ? null : onAgregar,
              icon: const Icon(Icons.person_add_alt, size: 18),
              label: const Text('Agregar'),
            ),
          ],
        ),
        if (acompanantes.isEmpty)
          Text('Sin acompañantes.',
              style: TextStyle(color: scheme.outline, fontSize: 13)),
        for (var i = 0; i < acompanantes.length; i++)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.person_outline),
            title: Text(acompanantes[i].etiqueta),
            subtitle: acompanantes[i].numeroDocumento.isEmpty
                ? null
                : Text(acompanantes[i].numeroDocumento),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.edit_outlined, size: 20),
                  onPressed: guardando ? null : () => onEditar(i),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline, size: 20),
                  onPressed: guardando ? null : () => onEliminar(i),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Sección de vehículos asociados a la estancia.
class VehiculosSeccion extends StatelessWidget {
  const VehiculosSeccion({
    super.key,
    required this.vehiculos,
    required this.guardando,
    required this.onAgregar,
    required this.onEditar,
    required this.onEliminar,
  });

  final List<HostelVehiculoInput> vehiculos;
  final bool guardando;
  final VoidCallback onAgregar;
  final ValueChanged<int> onEditar;
  final ValueChanged<int> onEliminar;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(child: SeccionTitulo(titulo: 'Vehículos')),
            const SizedBox(width: 4),
            TextButton.icon(
              onPressed: guardando ? null : onAgregar,
              icon: const Icon(Icons.directions_car, size: 18),
              label: const Text('Agregar'),
            ),
          ],
        ),
        if (vehiculos.isEmpty)
          Text('Sin vehículos.',
              style: TextStyle(color: scheme.outline, fontSize: 13)),
        for (var i = 0; i < vehiculos.length; i++)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.directions_car_outlined),
            title: Text(vehiculos[i].placa),
            subtitle: (vehiculos[i].modelo ?? '').isEmpty
                ? null
                : Text(vehiculos[i].modelo!),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.edit_outlined, size: 20),
                  onPressed: guardando ? null : () => onEditar(i),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline, size: 20),
                  onPressed: guardando ? null : () => onEliminar(i),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
