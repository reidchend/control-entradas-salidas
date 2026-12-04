import 'package:flutter/material.dart';

import '../../../../core/models/hosteleria_models.dart';
import '../../../../core/models/pos_models.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formato_moneda.dart';
import 'habitacion_estado.dart';

/// Tarjeta individual del grid de habitaciones.
class HabitacionTile extends StatelessWidget {
  const HabitacionTile({
    super.key,
    required this.habitacion,
    required this.reserva,
    required this.onTap,
    required this.onCambiarEstado,
    required this.onVerCuentas,
    this.deudaPendiente,
  });

  final Habitacion habitacion;
  final HostelReserva? reserva;
  final VoidCallback onTap;
  final ValueChanged<({Habitacion habitacion, String estado})> onCambiarEstado;

  /// Clic derecho (o mantener presionado): abre la cuenta del titular.
  final VoidCallback onVerCuentas;

  /// Monto pendiente de cobro, si la estancia tiene una deuda abierta.
  final double? deudaPendiente;

  String _personasLabel() {
    final ocupada =
        reserva != null && reserva!.estado == HostelReservaEstado.ocupada;
    if (ocupada) {
      final alojadas = reserva!.personasAlojadas;
      if (alojadas != null && alojadas > 0) {
        return '$alojadas ${alojadas == 1 ? 'hospedado' : 'hospedados'}';
      }
      return 'Ocupada';
    }
    final cap = habitacion.maxPersonas;
    return '$cap ${cap == 1 ? 'persona' : 'personas'}';
  }

  bool get _saleHoy {
    final r = reserva;
    if (r == null || r.estado != HostelReservaEstado.ocupada) return false;
    if (r.esPorHoras) return false;
    final ahora = DateTime.now();
    final salida =
        DateTime(r.fechaSalida.year, r.fechaSalida.month, r.fechaSalida.day);
    final hoy = DateTime(ahora.year, ahora.month, ahora.day);
    return !salida.isAfter(hoy);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final visual = estadoVisualHabitacion(
      context,
      habitacion,
      reserva,
      deudaPendiente: deudaPendiente != null,
    );
    final label = visual.label;
    final color = visual.color;
    final restantes = visual.minutosRestantes;
    final info =
        [habitacion.piso, habitacion.tipo].whereType<String>().join(' · ');

    // Con deuda pendiente toda la tarjeta se pinta de amarillo intenso para
    // no confundirse con el naranja de "reservada". El texto usa una tinta
    // oscura para mantener contraste sobre el amarillo.
    final tieneDeuda = deudaPendiente != null;
    final amarillo = appColor(context, 'deuda');
    final tinta = tieneDeuda ? appColor(context, 'on_deuda') : scheme.onSurface;
    final tintaSuave = tieneDeuda
        ? appColor(context, 'on_deuda').withValues(alpha: 0.75)
        : scheme.onSurfaceVariant;
    final colorEtiqueta = tieneDeuda ? appColor(context, 'deuda_borde') : color;
    final borde = tieneDeuda
        ? appColor(context, 'deuda_borde').withValues(alpha: 0.75)
        : color.withValues(alpha: 0.60);

    return Material(
      color: tieneDeuda
          ? Color.alphaBlend(
              amarillo.withValues(alpha: 0.82),
              scheme.surfaceContainer,
            )
          : Color.alphaBlend(
              color.withValues(alpha: 0.10),
              scheme.surfaceContainer,
            ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: borde, width: 1.3),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          InkWell(
            onTap: onTap,
            onSecondaryTap: onVerCuentas,
            onLongPress: onVerCuentas,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 9,
                        height: 9,
                        decoration: BoxDecoration(
                          color: tieneDeuda
                              ? appColor(context, 'deuda_borde')
                              : color,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'HAB ${habitacion.numero}',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: tinta,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: tieneDeuda
                          ? appColor(context, 'on_deuda')
                              .withValues(alpha: 0.10)
                          : color.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: colorEtiqueta,
                      ),
                    ),
                  ),
                  if (restantes != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      restantes < 0 ? 'OP vencida' : 'OP · $restantes min',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: restantes < 0
                            ? scheme.error
                            : (tieneDeuda ? tinta : color),
                      ),
                    ),
                  ],
                  if (info.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      info.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: tintaSuave),
                    ),
                  ],
                  if (deudaPendiente != null) ...[
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        Icon(Icons.receipt_long_outlined,
                            size: 13, color: colorEtiqueta),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            'Deuda ${formatoMoneda(deudaPendiente!)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: colorEtiqueta,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (_saleHoy) ...[
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        Icon(Icons.logout,
                            size: 13,
                            color: tieneDeuda
                                ? colorEtiqueta
                                : appColor(context, 'info')),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            'Sale hoy',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: tieneDeuda
                                  ? colorEtiqueta
                                  : appColor(context, 'info'),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const Spacer(),
                  Row(
                    children: [
                      Icon(
                        Icons.people_outline,
                        size: 13,
                        color: tintaSuave,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          _personasLabel(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: tintaSuave,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            top: 6,
            right: 6,
            child: PopupMenuButton<String>(
              tooltip: 'Cambiar estado de la habitación',
              icon: Icon(
                Icons.more_vert,
                size: 20,
                color: tieneDeuda ? tinta : null,
              ),
              onSelected: (estado) {
                if (estado == habitacion.estado) return;
                onCambiarEstado((habitacion: habitacion, estado: estado));
              },
              itemBuilder: (_) => [
                const PopupMenuItem<String>(
                  enabled: false,
                  height: 34,
                  child: Text(
                    'ESTADO DE LA HABITACIÓN',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
                _itemEstado(context, EstadoHabitacion.libre, 'Disponible',
                    Icons.check_circle_outline),
                _itemEstado(context, EstadoHabitacion.aseo, 'Aseo / limpieza',
                    Icons.cleaning_services_outlined),
                _itemEstado(context, EstadoHabitacion.mantenimiento,
                    'Mantenimiento', Icons.build_outlined),
              ],
            ),
          ),
        ],
      ),
    );
  }

  PopupMenuItem<String> _itemEstado(
      BuildContext context, String value, String label, IconData icon) {
    final activo = habitacion.estado == value;
    final scheme = Theme.of(context).colorScheme;
    return PopupMenuItem<String>(
      value: value,
      child: Row(
        children: [
          Icon(
            icon,
            size: 18,
            color: activo ? scheme.primary : scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontWeight: activo ? FontWeight.w600 : FontWeight.normal,
                color: activo ? scheme.primary : scheme.onSurface,
              ),
            ),
          ),
          if (activo) Icon(Icons.check, size: 16, color: scheme.primary),
        ],
      ),
    );
  }
}
