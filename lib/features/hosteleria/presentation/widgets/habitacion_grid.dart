import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../../core/models/hosteleria_models.dart';
import '../../../../core/models/pos_models.dart';
import 'habitacion_estado.dart';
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
    this.onMoverReserva,
    this.deudaPorReserva = const {},
    this.habitacionesConConsumo = const <int>{},
  });

  final List<Habitacion> habitaciones;
  final Map<int, HostelReserva> reservasPorHabitacion;
  final ValueChanged<Habitacion> onTap;
  final ValueChanged<({Habitacion habitacion, String estado})> onCambiarEstado;

  /// Abre la cuenta del titular de la estancia (clic derecho en la tarjeta).
  final ValueChanged<HostelReserva?> onVerCuentas;

  /// Mueve una reserva a otra habitación al soltarla sobre su tarjeta.
  final void Function(HostelReserva reserva, Habitacion destino)?
      onMoverReserva;

  /// Deuda pendiente por reserva, para resaltar la tarjeta en amarillo.
  final Map<int, double> deudaPorReserva;

  /// IDs de habitaciones con una comanda POS abierta (huésped consumiendo en
  /// el restaurante). Se muestra un icono en la tarjeta.
  final Set<int> habitacionesConConsumo;

  @override
  State<HabitacionGrid> createState() => _HabitacionGridState();
}

class _HabitacionGridState extends State<HabitacionGrid> {
  Timer? _ticker;
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(
      const Duration(minutes: 1),
      (_) {
        if (_disposed) return;
        if (mounted) setState(() {});
      },
    );
  }

  @override
  void dispose() {
    _disposed = true;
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
        return _celda(context, hab, widget.reservasPorHabitacion[hab.id]);
      },
    );
  }

  Widget _celda(BuildContext context, Habitacion hab, HostelReserva? reserva) {
    final tile = HabitacionTile(
      habitacion: hab,
      reserva: reserva,
      onTap: () => widget.onTap(hab),
      onCambiarEstado: widget.onCambiarEstado,
      onVerCuentas: () => widget.onVerCuentas(reserva),
      deudaPendiente:
          reserva == null ? null : widget.deudaPorReserva[reserva.id],
      consumoPos: widget.habitacionesConConsumo.contains(hab.id),
    );

    final mover = widget.onMoverReserva;
    if (mover == null) return tile;

    return DragTarget<HostelReserva>(
      onWillAcceptWithDetails: (details) =>
          details.data.habitacionId != hab.id && reserva == null,
      onAcceptWithDetails: (details) => mover(details.data, hab),
      builder: (context, candidatas, _) {
        final activa = candidatas.isNotEmpty;
        return Container(
          foregroundDecoration: activa
              ? BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: Theme.of(context).colorScheme.primary,
                    width: 2.5,
                  ),
                )
              : null,
          child: _arrastrable(context, hab, reserva, tile),
        );
      },
    );
  }

  Widget _arrastrable(
    BuildContext context,
    Habitacion hab,
    HostelReserva? reserva,
    Widget tile,
  ) {
    if (reserva == null) return tile;
    // En escritorio el arrastre empieza con el ratón; en móvil se exige una
    // pulsación larga para no bloquear el desplazamiento del grid.
    final esMovil = defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
    if (esMovil) {
      return LongPressDraggable<HostelReserva>(
        data: reserva,
        feedback: _feedback(context, hab, reserva),
        childWhenDragging: Opacity(opacity: 0.35, child: tile),
        child: tile,
      );
    }
    return Draggable<HostelReserva>(
      data: reserva,
      feedback: _feedback(context, hab, reserva),
      childWhenDragging: Opacity(opacity: 0.35, child: tile),
      child: tile,
    );
  }

  Widget _feedback(
      BuildContext context, Habitacion hab, HostelReserva reserva) {
    final scheme = Theme.of(context).colorScheme;
    final color = estadoVisualHabitacion(context, hab, reserva).color;
    return Material(
      color: Colors.transparent,
      child: Container(
        width: 180,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color, width: 1.6),
          boxShadow: [
            BoxShadow(
              color: scheme.shadow.withValues(alpha: 0.28),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.drag_indicator, size: 16, color: color),
                const SizedBox(width: 4),
                Text(
                  'HAB ${hab.numero}',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              reserva.huespedNombre ?? 'Reserva',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}
