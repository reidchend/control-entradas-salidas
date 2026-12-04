import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formato_moneda.dart';
import '../../data/cuenta_models.dart';

/// Resumen de la cuenta de un cliente en la vista de cuentas.
class CuentaResumenCard extends StatelessWidget {
  const CuentaResumenCard({
    super.key,
    required this.resumen,
    required this.onTap,
  });

  final CuentaResumen resumen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final warning = appColor(context, 'warning');
    final success = appColor(context, 'success');

    return Card(
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: scheme.primaryContainer,
          child: Icon(Icons.person_outline, color: scheme.primary),
        ),
        title: Text(
          resumen.nombre,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                resumen.documento?.trim().isNotEmpty == true
                    ? resumen.documento!
                    : 'Sin documento',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  _chip(
                    'Deuda ${formatoMoneda(resumen.deuda)}',
                    warning,
                    mostrar: resumen.tieneDeuda,
                  ),
                  _chip(
                    'A favor ${formatoMoneda(resumen.favor)}',
                    success,
                    mostrar: resumen.tieneFavor,
                  ),
                  if (!resumen.tieneDeuda && !resumen.tieneFavor)
                    _chip('Sin saldo', scheme.onSurfaceVariant, mostrar: true),
                ],
              ),
            ],
          ),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }

  Widget _chip(String texto, Color color, {required bool mostrar}) {
    if (!mostrar) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        texto,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}
