import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/state/theme_controller.dart';
import '../../../../core/theme/app_theme.dart';

/// Barra superior de Hostelería con el mismo estilo (gradiente) que el header
/// del resto de módulos: icono, título, operador y acciones.
class HostelTopBar extends ConsumerWidget {
  const HostelTopBar({
    super.key,
    required this.nombreOperador,
    required this.onSync,
    required this.onLogout,
    this.onConfig,
    this.onCerrarTurno,
    this.turnoId,
    this.aperturistaNombre,
    this.seccion = 0,
    this.onSeccionChanged,
  });

  final String nombreOperador;
  final VoidCallback onSync;
  final VoidCallback onLogout;

  /// Si no es nulo, muestra el botón de Configuración (solo administradores).
  final VoidCallback? onConfig;

  /// Si no es nulo, muestra el botón para cerrar el turno (solo aperturista).
  final VoidCallback? onCerrarTurno;

  /// Turno compartido activo (0 o null = modo legado sin turno).
  final int? turnoId;

  /// Quién abrió el turno, para mostrarlo en el subtítulo.
  final String? aperturistaNombre;

  /// Selector compacto de sección (0 = habitaciones, 1 = cuentas,
  /// 2 = grupos). Se integra en la barra para no quitarle altura al grid.
  final int seccion;
  final ValueChanged<int>? onSeccionChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final modo = ref.watch(themeControllerProvider);
    final subtitulo = [
      nombreOperador.isEmpty ? 'Recepción' : 'Recepción · $nombreOperador',
      if (turnoId != null && turnoId! > 0) 'Turno #$turnoId',
    ].join(' · ');

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            appColor(context, 'header_bg'),
            appColor(context, 'header_bg_2'),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border(
          bottom: BorderSide(color: appColor(context, 'border')),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Icon(
            Icons.hotel_outlined,
            size: 26,
            color: appColor(context, 'header_icon'),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Hostelería',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: appColor(context, 'header_title'),
                  ),
                ),
                Text(
                  subtitulo,
                  style: TextStyle(
                    fontSize: 12,
                    color: appColor(context, 'header_subtitle'),
                  ),
                ),
              ],
            ),
          ),
          if (onSeccionChanged != null) ...[
            ToggleButtons(
              isSelected: [seccion == 0, seccion == 1, seccion == 2],
              onPressed: (i) => onSeccionChanged!(i),
              constraints: const BoxConstraints(minWidth: 34, minHeight: 32),
              borderRadius: BorderRadius.circular(8),
              renderBorder: false,
              color:
                  appColor(context, 'header_subtitle').withValues(alpha: 0.7),
              selectedColor: appColor(context, 'header_title'),
              fillColor:
                  appColor(context, 'header_title').withValues(alpha: 0.12),
              children: const [
                Tooltip(
                  message: 'Habitaciones',
                  child: Icon(Icons.grid_view_outlined, size: 20),
                ),
                Tooltip(
                  message: 'Cuentas',
                  child: Icon(Icons.receipt_long_outlined, size: 20),
                ),
                Tooltip(
                  message: 'Grupos',
                  child: Icon(Icons.groups_2_outlined, size: 20),
                ),
              ],
            ),
            const SizedBox(width: 4),
          ],
          IconButton(
            icon: const Icon(Icons.sync),
            color: appColor(context, 'header_subtitle'),
            tooltip: 'Sincronizar',
            onPressed: onSync,
          ),
          IconButton(
            icon: Icon(modo == ThemeMode.dark
                ? Icons.light_mode_outlined
                : Icons.dark_mode_outlined),
            color: appColor(context, 'header_subtitle'),
            tooltip: 'Tema',
            onPressed: () =>
                ref.read(themeControllerProvider.notifier).toggle(),
          ),
          if (onConfig != null)
            IconButton(
              icon: const Icon(Icons.settings_outlined),
              color: appColor(context, 'header_subtitle'),
              tooltip: 'Configuración',
              onPressed: onConfig,
            ),
          if (onCerrarTurno != null)
            IconButton(
              icon: const Icon(Icons.lock_clock),
              color: appColor(context, 'header_subtitle'),
              tooltip: aperturistaNombre == null || aperturistaNombre!.isEmpty
                  ? 'Cerrar turno'
                  : 'Cerrar turno (abrió $aperturistaNombre)',
              onPressed: onCerrarTurno,
            ),
          IconButton(
            icon: const Icon(Icons.logout),
            color: appColor(context, 'header_subtitle'),
            tooltip: 'Salir / cambiar usuario',
            onPressed: onLogout,
          ),
        ],
      ),
    );
  }
}
