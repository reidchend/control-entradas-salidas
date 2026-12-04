/// Tarjetas de detalle de una habitación: estancia activa o estado operativo.
/// La estancia se compone de cabecera + datos para no concentrar toda la UI
/// en un solo archivo.
library;

import 'package:flutter/material.dart';

import '../../../../core/models/hosteleria_models.dart';
import '../../../../core/models/pos_models.dart';
import 'habitacion_detalle_datos.dart';
import 'habitacion_detalle_header.dart';
import 'habitacion_estado.dart';

class ReservaDetalleCard extends StatelessWidget {
  const ReservaDetalleCard({
    super.key,
    required this.habitacion,
    required this.reserva,
    this.onEditarTitular,
  });

  final Habitacion habitacion;
  final HostelReserva reserva;
  final VoidCallback? onEditarTitular;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HabitacionDetalleHeader(
          habitacion: habitacion,
          reserva: reserva,
          onEditarTitular: onEditarTitular,
        ),
        const SizedBox(height: 12),
        HabitacionDetalleDatos(reserva: reserva),
      ],
    );
  }
}

class EstadoDetalleCard extends StatelessWidget {
  const EstadoDetalleCard({super.key, required this.habitacion});

  final Habitacion habitacion;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final visual = estadoVisualHabitacion(context, habitacion, null);
    final icon = switch (habitacion.estado) {
      EstadoHabitacion.aseo => Icons.cleaning_services_outlined,
      EstadoHabitacion.mantenimiento => Icons.build_outlined,
      _ => Icons.check_circle_outline,
    };
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: visual.color.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 20, color: visual.color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  visual.label,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
                  ),
                ),
                if ((habitacion.estadoNotas ?? '').isNotEmpty)
                  Text(
                    habitacion.estadoNotas!,
                    style:
                        TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
