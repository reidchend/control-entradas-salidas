/// Traduce el estado operativo/reserva de una habitación a etiqueta y color.
///
/// Se mantiene fuera del grid para que la regla de prioridad de estados sea
/// única y fácil de ajustar:
///   reservada (naranja) → OP por horas (azul claro) → ocupada (verde)
///   → aseo (morado chillón) → mantenimiento (gris) → disponible (morado theme).
/// Una estancia con deuda pendiente se destaca en amarillo intenso ("por pagar").
library;

import 'package:flutter/material.dart';

import '../../../../core/models/hosteleria_models.dart';
import '../../../../core/models/pos_models.dart';
import '../../../../core/theme/app_theme.dart';

typedef EstadoVisualHabitacion = ({
  String label,
  Color color,
  int? minutosRestantes,
});

EstadoVisualHabitacion estadoVisualHabitacion(
  BuildContext context,
  Habitacion habitacion,
  HostelReserva? reserva, {
  bool deudaPendiente = false,
}) {
  final scheme = Theme.of(context).colorScheme;

  final EstadoVisualHabitacion visual;
  if (reserva != null && reserva.estado == HostelReservaEstado.reservada) {
    visual = (
      label: 'Reservada',
      color: appColor(context, 'warning'),
      minutosRestantes: null,
    );
  } else if (reserva != null && reserva.estado == HostelReservaEstado.ocupada) {
    final esOp = reserva.esPorHoras;
    visual = (
      label: esOp ? 'OP' : 'Ocupada',
      color: appColor(context, esOp ? 'light_blue' : 'success'),
      minutosRestantes: reserva.minutosRestantes(),
    );
  } else {
    visual = switch (habitacion.estado) {
      EstadoHabitacion.aseo => (
          label: 'Aseo',
          color: appColor(context, 'aseo'),
          minutosRestantes: null,
        ),
      EstadoHabitacion.mantenimiento => (
          label: 'Mantenimiento',
          color: scheme.onSurfaceVariant,
          minutosRestantes: null,
        ),
      _ => (
          label: 'Disponible',
          color: scheme.primary,
          minutosRestantes: null,
        ),
    };
  }

  if (!deudaPendiente || reserva == null) return visual;
  return (
    label: '${visual.label} · por pagar',
    color: appColor(context, 'deuda_borde'),
    minutosRestantes: visual.minutosRestantes,
  );
}
