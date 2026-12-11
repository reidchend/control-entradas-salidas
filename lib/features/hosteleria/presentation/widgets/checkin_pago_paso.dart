import 'package:flutter/material.dart';

import '../../../../core/models/habitacion_models.dart';
import '../../../../core/models/hosteleria_models.dart';
import '../../../../core/utils/formato_moneda.dart';
import '../../data/cuenta_models.dart';
import '../../data/metodo_pago_models.dart';
import 'checkin_seccion_ui.dart';
import 'checkin_estancias_anteriores_card.dart';
import 'pago_multi_form.dart';

/// Paso 2 del check-in: cobro con uno o varios métodos y resumen del total.
///
/// Compone el resumen de la habitación, el costo de la estancia, las deudas
/// de estancias anteriores y el formulario de pago multi-método.
class CheckinPagoPaso extends StatelessWidget {
  const CheckinPagoPaso({
    super.key,
    required this.habitacion,
    required this.modalidad,
    required this.noches,
    required this.costoEstanciaActual,
    required this.montoBase,
    required this.totalAPagar,
    required this.metodosPago,
    required this.creditoFavor,
    required this.tasaCambio,
    required this.tasaActualizadaEn,
    required this.error,
    required this.pendientesAnteriores,
    required this.deudasSeleccionadas,
    required this.usarSaldoFavor,
    required this.deudaAnteriorSeleccionada,
    required this.favorAnterior,
    required this.onLineasChanged,
    required this.onEditarTasa,
    required this.onToggleDeuda,
    required this.onUsarSaldoFavorChanged,
  });

  final Habitacion? habitacion;
  final ModalidadEstancia modalidad;
  final int noches;
  final double costoEstanciaActual;
  final double montoBase;
  final double totalAPagar;
  final List<MetodoPago> metodosPago;
  final double creditoFavor;
  final double tasaCambio;
  final String tasaActualizadaEn;
  final String error;
  final List<CuentaItem> pendientesAnteriores;
  final Set<int> deudasSeleccionadas;
  final bool usarSaldoFavor;
  final double deudaAnteriorSeleccionada;
  final double favorAnterior;
  final ValueChanged<List<LineaPago>> onLineasChanged;
  final VoidCallback onEditarTasa;
  final void Function(int cuentaId, bool? value) onToggleDeuda;
  final ValueChanged<bool> onUsarSaldoFavorChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (habitacion != null) ResumenHabitacionFila(habitacion: habitacion!),
          const SizedBox(height: 14),
          const SeccionTitulo(titulo: 'Pago de la habitación'),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(modalidad == ModalidadEstancia.noche
                          ? 'Costo de la estancia '
                              '($noches noche${noches == 1 ? '' : 's'})'
                          : 'Costo de la estancia'),
                      Text(
                        formatoMoneda(costoEstanciaActual),
                        style: const TextStyle(
                            fontSize: 17, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                  if (montoBase != costoEstanciaActual) ...[
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Total a pagar ahora',
                            style:
                                TextStyle(color: scheme.onSurfaceVariant)),
                        Text(
                          formatoMoneda(totalAPagar),
                          style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                              color: scheme.primary),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          EstanciasAnterioresCard(
            pendientes: pendientesAnteriores,
            seleccionadas: deudasSeleccionadas,
            usarSaldoFavor: usarSaldoFavor,
            deudaSeleccionada: deudaAnteriorSeleccionada,
            favorAnterior: favorAnterior,
            onToggleDeuda: onToggleDeuda,
            onUsarSaldoFavorChanged: onUsarSaldoFavorChanged,
          ),
          const SizedBox(height: 12),
          PagoMultiForm(
            metodos: metodosPago,
            total: montoBase,
            credito: creditoFavor,
            tasa: tasaCambio,
            tasaActualizadaEn: tasaActualizadaEn,
            onLineasChanged: onLineasChanged,
            onEditarTasa: onEditarTasa,
          ),
          if (error.isNotEmpty) ...[
            const SizedBox(height: 10),
            SelectableText(error,
                style: TextStyle(color: scheme.error, fontSize: 12.5)),
          ],
        ],
      ),
    );
  }
}
