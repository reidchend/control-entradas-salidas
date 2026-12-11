import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/metodo_pago_models.dart';
import 'metodo_pago_visual.dart';

/// Tarjeta de un método de pago dentro del grid del panel de cobro.
class MetodoTile extends StatelessWidget {
  const MetodoTile({
    super.key,
    required this.metodo,
    required this.seleccionado,
    required this.tasa,
    required this.onTap,
  });

  final MetodoPago metodo;
  final bool seleccionado;

  /// Tasa Bs por dólar (0 si no está configurada: bloquea los métodos en Bs).
  final double tasa;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = MetodoPagoVisual.color(metodo.codigo);
    final bloqueado = metodo.esBs && tasa <= 0;
    return Material(
      color: seleccionado
          ? color.withValues(alpha: 0.16)
          : scheme.surfaceContainerHighest.withValues(alpha: 0.28),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: seleccionado
                  ? color
                  : scheme.outlineVariant.withValues(alpha: 0.7),
              width: seleccionado ? 1.6 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 14,
                    backgroundColor: color.withValues(alpha: 0.18),
                    child: Icon(
                      MetodoPagoVisual.icono(metodo.codigo),
                      size: 16,
                      color: color,
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: (metodo.esBs
                              ? appColor(context, 'info')
                              : appColor(context, 'success'))
                          .withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      metodo.esBs ? 'Bs' : 'USD',
                      style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                        color: metodo.esBs
                            ? appColor(context, 'info')
                            : appColor(context, 'success'),
                      ),
                    ),
                  ),
                ],
              ),
              const Spacer(),
              Text(
                metodo.nombre,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.1,
                  fontWeight: FontWeight.w700,
                  color: bloqueado ? scheme.onSurfaceVariant : scheme.onSurface,
                ),
              ),
              if (bloqueado)
                Text(
                  'Falta la tasa',
                  style: TextStyle(
                    fontSize: 9,
                    color: appColor(context, 'warning'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
