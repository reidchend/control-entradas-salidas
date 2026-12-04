import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/models/hosteleria_models.dart';
import '../../../../core/models/pos_models.dart';
import 'habitacion_tile.dart';

/// Grid de habitaciones con estado ocupada/reservada/aseo/mantenimiento.
class HabitacionGrid extends StatefulWidget {
  const HabitacionGrid({
    super.key,
    required this.habitaciones,
    required this.reservasPorHabitacion,
    required this.onTap,
    required this.onCambiarEstado,
    required this.onVerCuentas,
    this.deudaPorReserva = const {},
  });

  final List<Habitacion> habitaciones;
  final Map<int, HostelReserva> reservasPorHabitacion;
  final ValueChanged<Habitacion> onTap;
  final ValueChanged<({Habitacion habitacion, String estado})> onCambiarEstado;

  /// Abre la cuenta del titular de la estancia (clic derecho en la tarjeta).
  final ValueChanged<HostelReserva?> onVerCuentas;

  /// Deuda pendiente por reserva, para resaltar la tarjeta en amarillo.
  final Map<int, double> deudaPorReserva;

  @override
  State<HabitacionGrid> createState() => _HabitacionGridState();
}

class _HabitacionGridState extends State<HabitacionGrid> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(
      const Duration(minutes: 1),
      (_) => mounted ? setState(() {}) : null,
    );
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GridView.extent(
      padding: const EdgeInsets.all(16),
      maxCrossAxisExtent: 150,
      childAspectRatio: 0.9,
      crossAxisSpacing: 10,
      mainAxisSpacing: 10,
      children: [
        for (final hab in widget.habitaciones)
          HabitacionTile(
            habitacion: hab,
            reserva: widget.reservasPorHabitacion[hab.id],
            onTap: () => widget.onTap(hab),
            onCambiarEstado: widget.onCambiarEstado,
            onVerCuentas: () =>
                widget.onVerCuentas(widget.reservasPorHabitacion[hab.id]),
            deudaPendiente: widget.reservasPorHabitacion[hab.id] == null
                ? null
                : widget
                    .deudaPorReserva[widget.reservasPorHabitacion[hab.id]!.id],
          ),
      ],
    );
  }
}
