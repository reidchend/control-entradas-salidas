/// Bloque de datos de la estancia dentro del modal de habitación ocupada.
library;

import 'package:flutter/material.dart';

import '../../../../core/models/hosteleria_models.dart';

class HabitacionDetalleDatos extends StatelessWidget {
  const HabitacionDetalleDatos({super.key, required this.reserva});

  final HostelReserva reserva;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final restantes = reserva.minutosRestantes();
    final vencida = restantes != null && restantes < 0;
    final timerColor = vencida ? scheme.error : scheme.primary;

    final ocupada = reserva.estado == HostelReservaEstado.ocupada;
    final ingreso = reserva.horaEntrada != null
        ? _fechaHora(reserva.horaEntrada!)
        : _fecha(reserva.fechaIngreso);
    final salida = reserva.horaSalida != null
        ? _fechaHora(reserva.horaSalida!)
        : reserva.horaLimite != null
            ? _fechaHora(reserva.horaLimite!)
            : _fecha(reserva.fechaSalida);

    final datos = <Widget>[
      // En una estancia ocupada el color de la tarjeta ya distingue noche
      // (verde) de OP (azul claro); la modalidad solo se muestra en reservas.
      if (!ocupada)
        _DatoTile(
          icon: Icons.confirmation_number_outlined,
          titulo: 'Modalidad',
          valor: reserva.modalidadLabel,
        ),
      if (ocupada) ...[
        // La estancia ya comenzó: primero el check-in real y luego el check-out
        // previsto (o real si ya se registró).
        _DatoTile(
          icon: Icons.login,
          titulo: 'Ingreso (check-in)',
          valor: ingreso,
        ),
        _DatoTile(
          icon: Icons.logout,
          titulo: 'Salida (check-out)',
          valor: salida,
        ),
      ] else ...[
        _DatoTile(
          icon: Icons.event_available_outlined,
          titulo: 'Entrada prevista',
          valor: _fecha(reserva.fechaIngreso),
        ),
        if (!reserva.esPorHoras)
          _DatoTile(
            icon: Icons.event_busy_outlined,
            titulo: 'Salida prevista',
            valor: _fecha(reserva.fechaSalida),
          ),
      ],
      if (!ocupada && reserva.horaLimite != null)
        _DatoTile(
          icon: Icons.schedule_outlined,
          titulo: 'Límite OP',
          valor: _hora(reserva.horaLimite!),
        ),
      if (!ocupada && reserva.horaEntrada != null)
        _DatoTile(
          icon: Icons.login,
          titulo: 'Check-in real',
          valor: _fechaHora(reserva.horaEntrada!),
        ),
      if (!ocupada && reserva.horaSalida != null)
        _DatoTile(
          icon: Icons.logout,
          titulo: 'Check-out real',
          valor: _fechaHora(reserva.horaSalida!),
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final anchoTile = constraints.maxWidth >= 360
                ? (constraints.maxWidth - 10) / 2
                : constraints.maxWidth;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final dato in datos)
                  SizedBox(width: anchoTile, child: dato),
              ],
            );
          },
        ),
        if (reserva.estado == HostelReservaEstado.ocupada &&
            reserva.esPorHoras &&
            restantes != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: timerColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: timerColor.withValues(alpha: 0.45)),
            ),
            child: Row(
              children: [
                Icon(
                  vencida ? Icons.warning_amber_outlined : Icons.timer_outlined,
                  color: timerColor,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        vencida ? 'OP vencida' : 'Tiempo restante de OP',
                        style: TextStyle(
                          fontSize: 11,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      Text(
                        vencida
                            ? '${-restantes} min desde el límite'
                            : '$restantes min disponibles',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: timerColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _DatoTile extends StatelessWidget {
  const _DatoTile({
    required this.icon,
    required this.titulo,
    required this.valor,
  });

  final IconData icon;
  final String titulo;
  final String valor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      constraints: const BoxConstraints(minHeight: 62),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.28),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 17,
            backgroundColor: scheme.primaryContainer,
            child: Icon(icon, size: 18, color: scheme.onPrimaryContainer),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  titulo,
                  style: TextStyle(
                    fontSize: 11,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  valor,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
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

String _fecha(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

String _hora(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

String _fechaHora(DateTime d) => '${_fecha(d)} · ${_hora(d)}';
