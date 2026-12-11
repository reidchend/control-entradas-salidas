import 'package:flutter/material.dart';

import '../../../../core/utils/formato_moneda.dart';
import '../../data/metodo_pago_models.dart';
import 'metodo_pago_visual.dart';

/// Formulario del método abierto en el panel de cobro.
///
/// El estado (monto escrito, moneda de entrada, datos del método) vive en el
/// padre: este widget pinta y delega los cambios por callback.
class PagoMetodoFormulario extends StatelessWidget {
  const PagoMetodoFormulario({
    super.key,
    required this.metodo,
    required this.tasa,
    required this.entradaBs,
    required this.montoCtrl,
    required this.error,
    required this.controlDato,
    required this.onCerrar,
    required this.onCambiarEntrada,
    required this.onAgregar,
  });

  final MetodoPago metodo;

  /// Tasa Bs por dólar (0 si no está configurada).
  final double tasa;
  final bool entradaBs;
  final TextEditingController montoCtrl;
  final String error;

  /// Controller del dato adicional de un requisito del método.
  final TextEditingController Function(String requisito) controlDato;
  final VoidCallback onCerrar;
  final ValueChanged<bool> onCambiarEntrada;
  final VoidCallback onAgregar;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = MetodoPagoVisual.color(metodo.codigo);
    final conversion = _conversionTexto;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.30),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 15,
                backgroundColor: color.withValues(alpha: 0.16),
                child: Icon(
                  MetodoPagoVisual.icono(metodo.codigo),
                  size: 17,
                  color: color,
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Cobrar con ${metodo.nombre}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                    Text(
                      MetodoPagoVisual.descripcion(metodo.codigo),
                      style: TextStyle(
                        fontSize: 10.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Cerrar formulario',
                visualDensity: VisualDensity.compact,
                onPressed: onCerrar,
                icon: const Icon(Icons.close, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (metodo.esBs) ...[
            Row(
              children: [
                SegmentedButton<bool>(
                  style: const ButtonStyle(
                    visualDensity: VisualDensity.compact,
                  ),
                  segments: const [
                    ButtonSegment(value: true, label: Text('Bs')),
                    ButtonSegment(value: false, label: Text(r'$')),
                  ],
                  selected: {entradaBs},
                  onSelectionChanged: (v) => onCambiarEntrada(v.first),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    entradaBs
                        ? 'Escriba el monto en bolívares'
                        : 'Escriba el monto en dólares',
                    style: TextStyle(
                      fontSize: 11,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
          ],
          TextField(
            controller: montoCtrl,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Monto recibido',
              hintText: '0.00',
              prefixText: metodo.esBs && entradaBs ? 'Bs ' : r'$ ',
              border: const OutlineInputBorder(),
              helperText: conversion,
              helperMaxLines: 2,
            ),
            onSubmitted: (_) => onAgregar(),
          ),
          for (final requisito in metodo.requisitos)
            if (MetodoPagoRequisito.esDato(requisito))
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: TextField(
                  controller: controlDato(requisito),
                  keyboardType: _teclado(requisito),
                  maxLength: requisito == MetodoPagoRequisito.ultimosDigitos
                      ? 4
                      : null,
                  decoration: InputDecoration(
                    labelText: MetodoPagoRequisito.etiqueta(requisito),
                    border: const OutlineInputBorder(),
                    counterText: '',
                  ),
                ),
              ),
          if (error.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              error,
              style: TextStyle(color: scheme.error, fontSize: 12),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: onCerrar,
                child: const Text('Cancelar'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: metodo.esBs && tasa <= 0 ? null : onAgregar,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Agregar cobro'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String get _conversionTexto {
    final monto =
        double.tryParse(montoCtrl.text.trim().replaceAll(',', '.')) ?? 0;
    if (monto <= 0) return 'El importe se verá en USD y Bs.';
    if (metodo.esBs) {
      if (tasa <= 0) return 'Falta configurar la tasa de cambio.';
      if (entradaBs) {
        return '≈ ${formatoMoneda(monto / tasa)} · '
            'tasa ${formatoTasa(tasa)} Bs/\$';
      }
      return '≈ Bs ${formatoBolivares(monto * tasa)} · '
          'tasa ${formatoTasa(tasa)} Bs/\$';
    }
    if (tasa > 0) {
      return '≈ Bs ${formatoBolivares(monto * tasa)} · '
          'tasa ${formatoTasa(tasa)} Bs/\$';
    }
    return 'Los métodos en Bs necesitan la tasa de cambio.';
  }

  TextInputType _teclado(String requisito) => switch (requisito) {
        MetodoPagoRequisito.telefono ||
        MetodoPagoRequisito.ultimosDigitos =>
          TextInputType.number,
        MetodoPagoRequisito.correo => TextInputType.emailAddress,
        _ => TextInputType.text,
      };
}
