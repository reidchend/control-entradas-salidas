import 'package:flutter/material.dart';

import '../../../../core/models/pos_models.dart';

/// Contenedor con borde para una columna del diálogo de check-in.
class CheckinPanelSeccion extends StatelessWidget {
  const CheckinPanelSeccion({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.28),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.75),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }
}

/// Título de sección dentro del diálogo de check-in.
class SeccionTitulo extends StatelessWidget {
  const SeccionTitulo({super.key, required this.titulo});

  final String titulo;

  @override
  Widget build(BuildContext context) {
    return Text(
      titulo,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context)
          .textTheme
          .titleSmall
          ?.copyWith(fontWeight: FontWeight.w600),
    );
  }
}

/// Encabezado compacto con la habitación fija (cuando viene de una tarjeta).
class ResumenHabitacionFila extends StatelessWidget {
  const ResumenHabitacionFila({super.key, required this.habitacion});

  final Habitacion habitacion;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final h = habitacion;
    return Row(
      children: [
        Icon(Icons.meeting_room_outlined, size: 18, color: scheme.primary),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            'Habitación ${h.numero}'
            '${h.tipo != null ? ' · ${h.tipo}' : ''} '
            '(cap. ${h.maxPersonas})',
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: scheme.onSurface,
            ),
          ),
        ),
      ],
    );
  }
}
