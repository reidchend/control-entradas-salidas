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
    // El alto se fija explícitamente (no derivado del ancho): en teléfonos la
    // tarjeta quedaba más baja que su contenido cuando se sumaban la etiqueta
    // "por pagar", la deuda y la ocupación, y la última fila desbordaba.
    // Además se escala con el tamaño de texto del sistema para no recortar.
    final escalaTexto = MediaQuery.textScalerOf(context).scale(1);
    final altoTarjeta = (168.0 * escalaTexto).clamp(168.0, 340.0);
    return GridView.builder(
      padding: const EdgeInsets.all(16),
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 180,
        mainAxisExtent: altoTarjeta,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
      ),
      itemCount: widget.habitaciones.length,
      itemBuilder: (context, index) {
        final hab = widget.habitaciones[index];
        final reserva = widget.reservasPorHabitacion[hab.id];
        return HabitacionTile(
          habitacion: hab,
          reserva: reserva,
          onTap: () => widget.onTap(hab),
          onCambiarEstado: widget.onCambiarEstado,
          onVerCuentas: () => widget.onVerCuentas(reserva),
          deudaPendiente:
              reserva == null ? null : widget.deudaPorReserva[reserva.id],
        );
      },
    );
  }
}
