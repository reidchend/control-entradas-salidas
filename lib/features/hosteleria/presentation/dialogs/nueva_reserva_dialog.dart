import 'package:flutter/material.dart';

import '../../../../core/models/pos_models.dart';
import '../../data/hosteleria_repository.dart';
import 'checkin_reserva_dialog.dart';

/// Tipos de habitación presentes en [habitaciones], sin repetir y ordenados.
List<String> tiposHabitacionParaReserva(List<Habitacion> habitaciones) {
  return <String>{
    for (final h in habitaciones)
      if ((h.tipo ?? '').trim().isNotEmpty) h.tipo!.trim(),
  }.toList()
    ..sort();
}

/// Habitaciones reservables: excluye las ocupadas ([idsOcupadas]) y, cuando
/// [tipo] no está vacío, deja solo las de ese tipo.
List<Habitacion> habitacionesParaReserva({
  required List<Habitacion> habitaciones,
  required Set<int> idsOcupadas,
  String? tipo,
}) {
  final filtro = (tipo ?? '').trim().toLowerCase();
  return [
    for (final h in habitaciones)
      if (!idsOcupadas.contains(h.id) &&
          (filtro.isEmpty || (h.tipo ?? '').trim().toLowerCase() == filtro))
        h,
  ];
}

/// Pregunta el tipo de habitación antes de abrir el modal de reserva.
///
/// Devuelve `null` si se cancela, `''` para todas las habitaciones o el tipo
/// elegido para filtrar el selector del modal.
Future<String?> showTipoHabitacionReservaDialog(
  BuildContext context, {
  required List<String> tipos,
}) {
  return showDialog<String>(
    context: context,
    builder: (ctx) {
      final scheme = Theme.of(ctx).colorScheme;
      return AlertDialog(
        title: const Text('Tipo de habitación'),
        content: SizedBox(
          width: 380,
          child: ListView(
            shrinkWrap: true,
            children: [
              Text(
                'Elija el tipo para filtrar las habitaciones disponibles.',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 8),
              ListTile(
                leading: const Icon(Icons.meeting_room_outlined),
                title: const Text('Todas'),
                onTap: () => Navigator.pop(ctx, ''),
              ),
              for (final tipo in tipos)
                ListTile(
                  leading: const Icon(Icons.meeting_room_outlined),
                  title: Text(tipo),
                  onTap: () => Navigator.pop(ctx, tipo),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
        ],
      );
    },
  );
}

/// Diálogo de nueva reserva (delega en el orquestador de estancia).
/// Retorna `true` si se creó la reserva.
Future<bool> showNuevaReservaDialog(
  BuildContext context, {
  required HosteleriaRepository repo,
  required List<Habitacion> habitaciones,
}) {
  return showCheckinReservaDialog(
    context,
    repo: repo,
    habitaciones: habitaciones,
    modo: CheckinModo.reserva,
  );
}
