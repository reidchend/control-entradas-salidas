import 'package:flutter/material.dart';

import '../../../../core/models/hosteleria_models.dart';
import '../../../../core/models/pos_models.dart';
import '../../../../core/utils/formato_moneda.dart';
import '../../data/hosteleria_repository.dart';
import '../widgets/cuentas_estancia_card.dart';
import '../widgets/habitacion_detalle_cards.dart';
import '../widgets/observacion_estancia_card.dart';
import '../widgets/personas_estancia_card.dart';
import 'checkin_reserva_dialog.dart';
import 'editar_huesped_dialog.dart';
import 'pagar_cuenta_dialog.dart';

/// Detalle/acciones de una habitación: reservar, check-in (directo o desde
/// reserva), check-out, cancelar y estados de aseo/mantenimiento.
class HabitacionDetalleDialog extends StatefulWidget {
  const HabitacionDetalleDialog({
    super.key,
    required this.habitacion,
    required this.repo,
    required this.habitaciones,
    this.reserva,
  });

  final Habitacion habitacion;
  final HosteleriaRepository repo;
  final List<Habitacion> habitaciones;
  final HostelReserva? reserva;

  @override
  State<HabitacionDetalleDialog> createState() =>
      _HabitacionDetalleDialogState();
}

class _HabitacionDetalleDialogState extends State<HabitacionDetalleDialog> {
  bool _cargando = false;

  /// Marca si se agregaron personas/vehículos para refrescar el grid al cerrar.
  bool _cambios = false;

  /// El panel de cuentas arranca abierto y se pliega desde la esquina superior
  /// derecha del modal.
  bool _cuentasExpandidas = true;

  Future<void> _abrir(CheckinModo modo) async {
    setState(() => _cargando = true);
    final ok = await showCheckinReservaDialog(
      context,
      repo: widget.repo,
      habitaciones: widget.habitaciones,
      modo: modo,
      habitacionFija: widget.habitacion,
      reservaExistente: widget.reserva,
    );
    if (!mounted) return;
    setState(() => _cargando = false);
    if (ok) Navigator.pop(context, true);
  }

  Future<void> _ejecutar(Future<void> Function() accion) async {
    setState(() => _cargando = true);
    await accion();
    if (!mounted) return;
    setState(() => _cargando = false);
    Navigator.pop(context, true);
  }

  Future<void> _editarTitular() async {
    final r = widget.reserva;
    if (r == null) return;
    try {
      final huesped = await widget.repo.getHuespedById(r.huespedId);
      if (!mounted) return;
      if (huesped == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se encontró la ficha del titular.')),
        );
        return;
      }
      final guardado = await showEditarHuespedDialog(
        context,
        repo: widget.repo,
        huesped: huesped,
      );
      // Se cierra el modal para que la tarjeta del grid tome el nombre nuevo.
      if (guardado && mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo editar la ficha: $e')),
      );
    }
  }

  Future<void> _renovarEstancia() async {
    final r = widget.reserva;
    if (r == null) return;
    final costoNoche = widget.habitacion.costo ?? 0;
    final resultado = await showDialog<_RenovacionResultado>(
      context: context,
      builder: (_) => _RenovarEstanciaDialog(
        habitacionNumero: widget.habitacion.numero,
        costoNoche: costoNoche,
        salidaActual: r.fechaSalida,
      ),
    );
    if (resultado == null || !mounted) return;
    setState(() => _cargando = true);
    try {
      final renovacion = await widget.repo.renovarEstancia(
        reservaId: r.id,
        noches: resultado.noches,
      );
      if (!mounted) return;
      var pagado = !resultado.cobrarAhora;
      if (resultado.cobrarAhora) {
        final resumen = await widget.repo.cuentas.resumen(r.huespedId);
        final deudas = resumen.cuentas
            .where((c) => c.esDeuda && c.pendiente && c.saldoPendiente > 0.005)
            .toList();
        if (deudas.isNotEmpty && mounted) {
          pagado = await showPagarCuentasDialog(
            context,
            repo: widget.repo,
            cuentas: deudas,
            resumen: resumen,
          );
        } else {
          pagado = true;
        }
      }
      if (!pagado) {
        await widget.repo.revertirRenovacion(
          reservaId: r.id,
          fechaSalidaAnterior: renovacion.fechaSalidaAnterior,
          cuentaId: renovacion.cuentaId,
        );
        if (!mounted) return;
        setState(() => _cargando = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Renovación cancelada: no se registró el pago.'),
          ),
        );
        return;
      }
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _cargando = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error al renovar: $e')),
      );
    }
  }

  String _fmt(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  @override
  Widget build(BuildContext context) {
    final hab = widget.habitacion;
    final r = widget.reserva;
    final scheme = Theme.of(context).colorScheme;
    final enAseo = hab.enAseo;
    final enMantenimiento = hab.enMantenimiento;
    final bloqueada = enAseo || enMantenimiento;
    final titulo = switch (r?.estado) {
      HostelReservaEstado.ocupada => 'Estancia en curso',
      HostelReservaEstado.reservada => 'Reserva de habitación',
      _ => 'Detalle de habitación',
    };
    final ocupada = r != null && r.estado == HostelReservaEstado.ocupada;

    // Lado izquierdo: datos de la habitación/reserva y observación. El panel de
    // cuentas va aparte, a la derecha, y se puede plegar.
    final detalles = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (r != null) ...[
          ReservaDetalleCard(
            habitacion: hab,
            reserva: r,
            onEditarTitular: _editarTitular,
          ),
          const SizedBox(height: 12),
          PersonasEstanciaCard(
            reserva: r,
            repo: widget.repo,
            capacidadMax: hab.maxPersonas,
            onChanged: () => _cambios = true,
          ),
        ] else
          EstadoDetalleCard(habitacion: hab),
        if (ocupada) ...[
          const SizedBox(height: 12),
          ObservacionEstanciaCard(
            reserva: r,
            repo: widget.repo,
            onGuardada: () => Navigator.pop(context, true),
          ),
        ],
        if (_cargando) const LinearProgressIndicator(),
      ],
    );

    return AlertDialog(
      title: Row(
        children: [
          Expanded(child: Text(titulo)),
          if (ocupada)
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip:
                  _cuentasExpandidas ? 'Ocultar cuentas' : 'Mostrar cuentas',
              icon: Icon(
                _cuentasExpandidas
                    ? Icons.visibility_off_outlined
                    : Icons.receipt_long_outlined,
                size: 20,
              ),
              onPressed: () =>
                  setState(() => _cuentasExpandidas = !_cuentasExpandidas),
            ),
        ],
      ),
      content: ocupada
          ? SizedBox(
              width: 900,
              height: 520,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.only(right: 12),
                      child: detalles,
                    ),
                  ),
                  AnimatedSize(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOut,
                    alignment: Alignment.centerRight,
                    child: _cuentasExpandidas
                        ? SizedBox(
                            width: 372,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                border: Border(
                                  left: BorderSide(
                                    color: scheme.outlineVariant,
                                  ),
                                ),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.only(left: 12),
                                child: SingleChildScrollView(
                                  child: CuentasEstanciaCard(
                                    reserva: r,
                                    repo: widget.repo,
                                  ),
                                ),
                              ),
                            ),
                          )
                        : const SizedBox(width: 0),
                  ),
                ],
              ),
            )
          : SizedBox(
              width: 520,
              child: SingleChildScrollView(child: detalles),
            ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, _cambios),
          child: const Text('Cerrar'),
        ),
        if (bloqueada)
          FilledButton.icon(
            icon: const Icon(Icons.cleaning_services_outlined),
            label: const Text('Marcar limpia'),
            onPressed: _cargando
                ? null
                : () => _ejecutar(() => widget.repo.marcarLimpia(hab.id)),
          )
        else if (r == null) ...[
          OutlinedButton.icon(
            icon: const Icon(Icons.event_available),
            label: const Text('Reservar'),
            onPressed: _cargando ? null : () => _abrir(CheckinModo.reserva),
          ),
          FilledButton.icon(
            icon: const Icon(Icons.login),
            label: const Text('Check-in directo'),
            onPressed:
                _cargando ? null : () => _abrir(CheckinModo.checkinDirecto),
          ),
          TextButton.icon(
            icon: const Icon(Icons.cleaning_services_outlined, size: 18),
            label: const Text('Aseo'),
            onPressed: _cargando
                ? null
                : () => _ejecutar(() => widget.repo.enviarAAseo(hab.id)),
          ),
          TextButton.icon(
            icon: const Icon(Icons.build_outlined, size: 18),
            label: const Text('Mantenimiento'),
            onPressed: _cargando
                ? null
                : () =>
                    _ejecutar(() => widget.repo.ponerEnMantenimiento(hab.id)),
          ),
        ] else ...[
          if (r.estado == HostelReservaEstado.reservada)
            FilledButton.icon(
              icon: const Icon(Icons.login),
              label: const Text('Check-in'),
              onPressed: _cargando
                  ? null
                  : () => _abrir(CheckinModo.checkinDesdeReserva),
            )
          else if (r.estado == HostelReservaEstado.ocupada) ...[
            if (r.modalidad == ModalidadEstancia.noche)
              OutlinedButton.icon(
                icon: const Icon(Icons.event_repeat_outlined),
                label: const Text('Renovar'),
                onPressed: _cargando ? null : _renovarEstancia,
              ),
            FilledButton.icon(
              icon: const Icon(Icons.logout),
              label: const Text('Check-out'),
              onPressed: _cargando
                  ? null
                  : () => _ejecutar(() =>
                      widget.repo.realizarCheckOut(r.id, habitacionId: hab.id)),
            ),
          ],
          if (r.estado == HostelReservaEstado.reservada)
            TextButton.icon(
              icon: const Icon(Icons.cancel_outlined),
              label: const Text('Cancelar reserva'),
              style: TextButton.styleFrom(foregroundColor: scheme.error),
              onPressed: _cargando
                  ? null
                  : () => _ejecutar(() => widget.repo.cancelarReserva(r.id)),
            ),
        ],
      ],
    );
  }
}

class _RenovacionResultado {
  const _RenovacionResultado({
    required this.noches,
    required this.cobrarAhora,
  });
  final int noches;
  final bool cobrarAhora;
}

class _RenovarEstanciaDialog extends StatefulWidget {
  const _RenovarEstanciaDialog({
    required this.habitacionNumero,
    required this.costoNoche,
    required this.salidaActual,
  });

  final String habitacionNumero;
  final double costoNoche;
  final DateTime salidaActual;

  @override
  State<_RenovarEstanciaDialog> createState() => _RenovarEstanciaDialogState();
}

class _RenovarEstanciaDialogState extends State<_RenovarEstanciaDialog> {
  int _noches = 1;
  bool _cobrarAhora = true;

  double get _total => widget.costoNoche * _noches;

  DateTime get _nuevaSalida => DateTime(
        widget.salidaActual.year,
        widget.salidaActual.month,
        widget.salidaActual.day,
      ).add(Duration(days: _noches));

  String _fmt(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  void _confirmar() {
    Navigator.pop(
      context,
      _RenovacionResultado(
        noches: _noches,
        cobrarAhora: _cobrarAhora,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text('Renovar Hab. ${widget.habitacionNumero}'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Salida actual: ${_fmt(widget.salidaActual)}',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                const Expanded(child: Text('Noches a agregar')),
                IconButton(
                  icon: const Icon(Icons.remove_circle_outline),
                  onPressed: _noches <= 1
                      ? null
                      : () => setState(() {
                            _noches--;
                          }),
                ),
                Text('$_noches',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                IconButton(
                  icon: const Icon(Icons.add_circle_outline),
                  onPressed: () => setState(() {
                    _noches++;
                  }),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Nueva salida',
                          style: TextStyle(
                              fontSize: 11, color: scheme.onSurfaceVariant)),
                      Text(_fmt(_nuevaSalida),
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text('Total',
                          style: TextStyle(
                              fontSize: 11, color: scheme.onSurfaceVariant)),
                      Text(formatoMoneda(_total),
                          style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: scheme.primary)),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              value: _cobrarAhora,
              title: const Text('Cobrar ahora'),
              subtitle: Text(_cobrarAhora
                  ? 'Registrar pago en efectivo'
                  : 'Dejar como deuda pendiente'),
              onChanged: (v) => setState(() => _cobrarAhora = v),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _confirmar,
          child: Text(_cobrarAhora ? 'Renovar y cobrar' : 'Renovar'),
        ),
      ],
    );
  }
}
