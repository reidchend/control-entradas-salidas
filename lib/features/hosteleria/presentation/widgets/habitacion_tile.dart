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
    this.consumoPos = false,
  });

  final Habitacion habitacion;
  final HostelReserva? reserva;
  final VoidCallback onTap;
  final ValueChanged<({Habitacion habitacion, String estado})> onCambiarEstado;

  /// Clic derecho (o mantener presionado): abre la cuenta del titular.
  final VoidCallback onVerCuentas;

  /// Monto pendiente de cobro, si la estancia tiene una deuda abierta.
  final double? deudaPendiente;

  /// Hay una comanda POS abierta para esta habitación: el huésped está
  /// consumiendo en el restaurante.
  final bool consumoPos;

  /// Nombre que se muestra en la tarjeta: el huésped de la estancia (o de la
  /// reserva) para saber quién está sin abrir el modal; si no hay nombre, el
  /// número de personas/capacidad de siempre.
  String _personasLabel() {
    final r = reserva;
    if (r != null) {
      final nombre = r.huespedNombre?.trim() ?? '';
      if (nombre.isNotEmpty) return nombre;
      if (r.estado == HostelReservaEstado.ocupada) {
        final alojadas = r.personasAlojadas;
        if (alojadas != null && alojadas > 0) {
          return '$alojadas ${alojadas == 1 ? 'hospedado' : 'hospedados'}';
        }
        return 'Ocupada';
      }
    }
    final cap = habitacion.maxPersonas;
    return '$cap ${cap == 1 ? 'persona' : 'personas'}';
  }

  String? _ocupantesTooltip() {
    final r = reserva;
    if (r == null) return null;
    final alojadas = r.personasAlojadas;
    if (alojadas != null && alojadas > 0) {
      return '$alojadas ${alojadas == 1 ? 'hospedado' : 'hospedados'}';
    }
    return null;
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

    // La deuda usa el mismo estilo de tarjeta que las demás (fondo tenue y
    // borde de color), pero en amarillo para no confundirse con el naranja
    // de "reservada". El contenido mantiene los colores de texto del tema
    // para que no se confunda con el fondo.
    final tieneDeuda = deudaPendiente != null;
    final esOscuro = Theme.of(context).brightness == Brightness.dark;
    final colorDeuda = appColor(context, 'deuda');
    final tinta = scheme.onSurface;
    final tintaSuave = scheme.onSurfaceVariant;
    final borde = tieneDeuda
        ? colorDeuda.withValues(alpha: 0.90)
        : color.withValues(alpha: 0.60);

    // Grupo: la franja inferior toma el color asignado al grupo y dentro va
    // el nombre del cliente con la etiqueta del grupo al lado.
    final nombreGrupo = reserva?.grupoNombre;
    final hayGrupo = nombreGrupo != null && nombreGrupo.isNotEmpty;
    final colorHex = reserva?.grupoColor;
    final colorGrupo = colorHex != null && colorHex.isNotEmpty
        ? Color(int.parse('0xFF${colorHex.replaceFirst('#', '')}'))
        : _colorDeGrupo(nombreGrupo ?? '');

    return Material(
      color: tieneDeuda
          ? Color.alphaBlend(
              colorDeuda.withValues(alpha: esOscuro ? 0.28 : 0.50),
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
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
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
                                color: tieneDeuda ? colorDeuda : color,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            if (consumoPos) ...[
                              Tooltip(
                                message:
                                    'El huésped está consumiendo en el restaurante (POS)',
                                child: Container(
                                  width: 19,
                                  height: 19,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF00695C),
                                    borderRadius: BorderRadius.circular(5),
                                  ),
                                  child: const Icon(
                                    Icons.restaurant,
                                    size: 13,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 5),
                            ],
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
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: tieneDeuda
                                ? appColor(context, 'deuda_chip')
                                : color.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            label,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: tieneDeuda ? colorDeuda : color,
                            ),
                          ),
                        ),
                        if (restantes != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            restantes < 0
                                ? 'OP vencida'
                                : 'OP · $restantes min',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: restantes < 0 ? scheme.error : color,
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
                                  size: 13, color: scheme.error),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  'Deuda ${formatoMoneda(deudaPendiente!)}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: scheme.error,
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
                                  size: 13, color: appColor(context, 'info')),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  'Sale hoy',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: appColor(context, 'info'),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                        if (!hayGrupo) ...[
                          const Spacer(),
                          Tooltip(
                            message: _ocupantesTooltip() ?? '',
                            child: Row(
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
                                      fontWeight: reserva != null
                                          ? FontWeight.w600
                                          : null,
                                      color: tinta,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                // Franja inferior de borde a borde con el color del grupo:
                // nombre del cliente a la izquierda y etiqueta del grupo a la
                // derecha. Sin grupo la tarjeta conserva su layout de siempre.
                if (hayGrupo)
                  Container(
                    height: 30,
                    color: colorGrupo,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Tooltip(
                      message: _ocupantesTooltip() ?? '',
                      child: Row(
                        children: [
                          const Icon(
                            Icons.people_outline,
                            size: 13,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              _personasLabel(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.25),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                nombreGrupo,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Positioned(
            top: 6,
            right: 6,
            child: PopupMenuButton<String>(
              tooltip: 'Cambiar estado de la habitación',
              icon: const Icon(Icons.more_vert, size: 20),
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

  /// Color determinístico y diferenciable por grupo. Dos grupos distintos
  /// usan colores distintos para que se distingan visualmente en el grid.
  static Color _colorDeGrupo(String nombre) {
    final colores = <Color>[
      const Color(0xFF4CAF50),
      const Color(0xFF2196F3),
      const Color(0xFF9C27B0),
      const Color(0xFFFF9800),
      const Color(0xFF009688),
      const Color(0xFF795548),
      const Color(0xFF607D8B),
      const Color(0xFFE91E63),
      const Color(0xFF9C27B0),
      const Color(0xFF00BCD4),
    ];
    return colores[nombre.hashCode.abs() % colores.length];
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
