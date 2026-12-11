import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/hosteleria_models.dart';
import '../../../core/models/pos_models.dart';
import '../data/hostel_reporte_cierre_texto.dart';
import '../data/hostel_session.dart';
import '../data/hostel_db_notifier.dart';
import '../data/hostel_timeline_providers.dart';
import '../data/hosteleria_providers.dart';
import 'dialogs/habitacion_detalle_dialog.dart';
import 'dialogs/cuenta_nueva_dialog.dart';
import 'dialogs/cuentas_cliente_dialog.dart';
import 'dialogs/checkin_reserva_dialog.dart';
import 'dialogs/hostel_cierre_turno_dialog.dart';
import 'dialogs/hostel_reporte_generado_dialog.dart';
import 'dialogs/nueva_reserva_dialog.dart';
import 'hosteleria_config_screen.dart';
import 'widgets/cuentas_panel.dart';
import 'widgets/grupos_panel.dart';
import 'widgets/habitacion_grid.dart';
import 'widgets/habitaciones_timeline.dart';
import 'widgets/hostel_rango_nav.dart';
import 'widgets/hostel_top_bar.dart';
import 'widgets/hostel_vista_selector.dart';

/// Pantalla principal de Lycoris Hosteleria: grid de habitaciones con estado y
/// panel de reservas. Orquesta widgets y diálogos (separación por
/// responsabilidad).
class HosteleriaScreen extends ConsumerStatefulWidget {
  const HosteleriaScreen({super.key});

  @override
  ConsumerState<HosteleriaScreen> createState() => _HosteleriaScreenState();
}

class _HosteleriaScreenState extends ConsumerState<HosteleriaScreen> {
  /// La pestaña va en la barra superior: no consume altura del grid.
  int _seccion = 0;

  /// Fuerza un rebuild al cambiar el día para que una reserva futura pase a
  /// naranja cuando llega su fecha, sin necesidad de refrescar a mano.
  Timer? _relojDia;
  DateTime _hoy = DateTime.now();

  /// Revalida el turno abierto y manda el heartbeat del participante.
  Timer? _relojTurno;

  /// Refresca el indicador de consumo POS (comandas abiertas) del grid.
  Timer? _relojPos;

  /// Evita usar [ref] después de que el widget empiece a disponerse.
  /// Se marca true al inicio de [dispose], antes de cancelar timers.
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    _relojDia = Timer.periodic(const Duration(minutes: 1), (_) {
      if (_disposed) return;
      final ahora = DateTime.now();
      if (ahora.year != _hoy.year ||
          ahora.month != _hoy.month ||
          ahora.day != _hoy.day) {
        _hoy = ahora;
        if (mounted) setState(() {});
      }
    });
    _relojTurno = Timer.periodic(const Duration(minutes: 1), (_) async {
      if (_disposed || !mounted) return;
      await ref.read(hostelSessionProvider.notifier).revalidarSesion();
    });
    _relojPos = Timer.periodic(const Duration(seconds: 30), (_) {
      if (_disposed || !mounted) return;
      ref.invalidate(hostelComandasPosProvider);
    });
  }

  @override
  void dispose() {
    _disposed = true; // Marcar ANTES de cancelar timers para evitar race conditions
    _relojDia?.cancel();
    _relojTurno?.cancel();
    _relojPos?.cancel();
    super.dispose();
  }

  Future<void> _abrirHabitacion(
      BuildContext context, WidgetRef ref, Habitacion hab,
      {HostelReserva? reserva}) async {
    final repo = ref.read(hosteleriaRepoProvider);
    if (repo == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Base de datos no disponible')),
      );
      return;
    }
    // Si la habitación está vacía (sin reserva), ir directo al check-in
    // con foco en el campo de documento del cliente.
    if (reserva == null) {
      final ok = await showCheckinReservaDialog(
        context,
        repo: repo,
        habitaciones:
            ref.read(hostelEstadoProvider).valueOrNull?.habitaciones ??
                const <Habitacion>[],
        modo: CheckinModo.checkinDirecto,
        habitacionFija: hab,
      );
      if (ok) {
        _invalidar(ref);
      }
      return;
    }
    // Si ya hay reserva, mostrar el detalle para check-in/check-out/etc.
    final nueva = await showDialog<bool>(
      context: context,
      builder: (_) => HabitacionDetalleDialog(
        habitacion: hab,
        reserva: reserva,
        repo: repo,
        habitaciones:
            ref.read(hostelEstadoProvider).valueOrNull?.habitaciones ??
                const <Habitacion>[],
      ),
    );
    if (nueva == true) {
      ref.invalidate(hostelReservasActivasProvider);
      ref.invalidate(hostelEstadoProvider);
      ref.invalidate(hostelReservasRangoProvider);
    }
  }

  /// Refresca estado, reservas y cuentas tras cualquier operación.
  void _invalidar(WidgetRef ref) {
    ref.invalidate(hostelReservasActivasProvider);
    ref.invalidate(hostelEstadoProvider);
    ref.invalidate(hostelReservasRangoProvider);
    ref.invalidate(hostelResumenesCuentasProvider);
    ref.invalidate(hostelTurnoAbiertoProvider);
    ref.invalidate(hostelUsuariosEnTurnoProvider);
  }

  /// Cierra el turno actual: genera el corte, pide confirmación, lo persiste y
  /// muestra el reporte generado (el envío por WhatsApp está desactivado).
  Future<void> _cerrarTurno(BuildContext context, WidgetRef ref) async {
    final sesion = ref.read(hostelSessionProvider);
    final repo = ref.read(hostelTurnosRepoProvider);
    if (sesion == null || !sesion.tieneTurno || repo == null) return;
    try {
      final cierre = await repo.generarCierre(
        sesion.sesionId,
        cerradoPorId: sesion.usuario.id,
        cerradoPorNombre: sesion.usuario.nombre,
      );
      if (!context.mounted) return;
      final confirmar = await showHostelCierreTurnoDialog(context, cierre);
      if (!confirmar || !context.mounted) return;
      await ref.read(hostelSessionProvider.notifier).finalizarTurno(cierre);
      if (!context.mounted) return;
      await showHostelReporteGeneradoDialog(
        context,
        hostelReporteCierreTexto(cierre),
      );
      _invalidar(ref);
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo cerrar el turno: $e')),
      );
    }
  }

  /// Clic derecho en una tarjeta: abre la cuenta del titular de la estancia.
  /// Si la habitación está libre, permite crear una cuenta manualmente.
  Future<void> _verCuentas(
    BuildContext context,
    WidgetRef ref,
    HostelReserva? reserva,
  ) async {
    final repo = ref.read(hosteleriaRepoProvider);
    if (repo == null) return;
    if (reserva == null) {
      final resultado = await showCuentaNuevaDialog(context, repo: repo);
      if (resultado != null) _invalidar(ref);
      return;
    }
    await showCuentasClienteDialog(
      context,
      repo: repo,
      huespedId: reserva.huespedId,
    );
    _invalidar(ref);
  }

  /// Chip de indicador visual de modo pruebas (SQLite local).
  Widget _indicadorModoPruebas(BuildContext context, WidgetRef ref) {
    final modoPruebas = ref.watch(hostelModoPruebasProvider);
    if (!modoPruebas) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFFFB300).withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(8),
        border:
            Border.all(color: const Color(0xFFFFB300).withValues(alpha: 0.45)),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.local_pizza, size: 16, color: Color(0xFFFFB300)),
          SizedBox(width: 8),
          Text(
            'MODO PRUEBAS · Base de datos SQLite local (no toca Postgres)',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Color(0xFFFFB300),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sesion = ref.watch(hostelSessionProvider);
    final habs = ref.watch(hostelEstadoProvider);
    final vista = ref.watch(hostelVistaProvider);
    final ancla = ref.watch(hostelAnclaProvider);
    final modoPruebas = ref.watch(hostelModoPruebasProvider);
    final estadoActual = habs.valueOrNull;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      body: Column(
        children: [
          HostelTopBar(
            nombreOperador: sesion?.usuario.nombre ?? '',
            turnoId: sesion?.sesionId,
            aperturistaNombre: sesion?.aperturistaNombre,
            seccion: _seccion,
            onSeccionChanged: (i) => setState(() => _seccion = i),
            onSync: () => _invalidar(ref),
            onCerrarTurno: (sesion?.puedeCerrarTurno ?? false)
                ? () => _cerrarTurno(context, ref)
                : null,
            onLogout: () => ref
                .read(hostelSessionProvider.notifier)
                .salirDelTurno(),
            onConfig: (sesion?.usuario.esAdmin ?? false)
                ? () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const HosteleriaConfigScreen(),
                      ),
                    )
                : null,
          ),
          Expanded(
            child: _seccion == 0
                ? Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 8),
                        child: Row(
                          children: [
                            // El selector puede desplazarse en horizontal en
                            // teléfonos angostos; el botón Reservar queda
                            // siempre visible a la derecha.
                            Expanded(
                              child: SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: Row(
                                  children: [
                                    HostelVistaSelector(
                                      vista: vista,
                                      onChanged: (v) => ref
                                          .read(hostelVistaProvider.notifier)
                                          .state = v,
                                    ),
                                    if (vista != HostelVista.actual) ...[
                                      const SizedBox(width: 12),
                                      HostelRangoNav(
                                        vista: vista,
                                        ancla: ancla,
                                        onMover: (d) => ref
                                            .read(hostelAnclaProvider.notifier)
                                            .state = d,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            FilledButton.icon(
                              key: const Key('btn_reservar_habitacion'),
                              onPressed: estadoActual == null
                                  ? null
                                  : () => _nuevaReserva(
                                        context,
                                        ref,
                                        estadoActual,
                                      ),
                              icon: const Icon(Icons.add, size: 18),
                              label: const Text('Reservar'),
                            ),
                          ],
                        ),
                      ),
                      if (modoPruebas) _indicadorModoPruebas(context, ref),
                      Expanded(
                        child: habs.when(
                          loading: () =>
                              const Center(child: CircularProgressIndicator()),
                          error: (e, _) => Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.error_outline,
                                    size: 60, color: scheme.error),
                                const SizedBox(height: 12),
                                Text('Error cargando habitaciones: $e',
                                    style: const TextStyle(fontSize: 14)),
                                const SizedBox(height: 16),
                                FilledButton.icon(
                                  onPressed: () => _invalidar(ref),
                                  icon: const Icon(Icons.refresh),
                                  label: const Text('Reintentar'),
                                ),
                              ],
                            ),
                          ),
                          data: (estado) {
                            final lista = estado.habitaciones;
                            if (lista.isEmpty) return _vacio(context, ref);
                            if (vista == HostelVista.actual) {
                              return _vistaActual(context, ref, estado);
                            }
                            return _vistaRango(
                                context, ref, lista, vista, ancla);
                          },
                        ),
                      ),
                    ],
                  )
                : _seccion == 1
                    ? const CuentasPanel()
                    : const GruposPanel(),
          ),
        ],
      ),
    );
  }

  Widget _vistaActual(
      BuildContext context, WidgetRef ref, HostelEstado estado) {
    final reservaDe = estado.reservasPorHabitacion;
    final consumoPos = ref.watch(hostelComandasPosProvider);
    return HabitacionGrid(
      habitaciones: estado.habitaciones,
      reservasPorHabitacion: reservaDe,
      onTap: (hab) =>
          _abrirHabitacion(context, ref, hab, reserva: reservaDe[hab.id]),
      onCambiarEstado: (c) => _cambiarEstadoHabitacion(context, ref, c),
      onVerCuentas: (reserva) => _verCuentas(context, ref, reserva),
      onMoverReserva: (reserva, destino) =>
          _moverReserva(context, ref, reserva, destino),
      deudaPorReserva: estado.deudaPorReserva,
      habitacionesConConsumo: consumoPos.maybeWhen(data: (s) => s, orElse: () => const <int>{}),
    );
  }

  Widget _vistaRango(
    BuildContext context,
    WidgetRef ref,
    List<Habitacion> habitaciones,
    HostelVista vista,
    DateTime ancla,
  ) {
    final rango = rangoDe(vista, ancla);
    final reservas = ref.watch(hostelReservasRangoProvider(rango));
    return reservas.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 60, color: Color(0xFFEF5350)),
            const SizedBox(height: 12),
            Text('Error cargando reservas: $e',
                style: const TextStyle(fontSize: 14)),
          ],
        ),
      ),
      data: (list) => HabitacionesTimeline(
        habitaciones: habitaciones,
        reservas: list,
        desde: rango.desde,
        hasta: rango.hasta,
        anchoDia: vista == HostelVista.semana ? 90 : 38,
        onTap: (hab, r) => _abrirHabitacion(context, ref, hab, reserva: r),
      ),
    );
  }

  Future<void> _nuevaReserva(
      BuildContext context, WidgetRef ref, HostelEstado estado) async {
    final repo = ref.read(hosteleriaRepoProvider);
    if (repo == null) return;

    // Una habitación ocupada no puede volver a reservarse.
    final ocupadas = {
      for (final r in estado.reservasActivas)
        if (r.estado == HostelReservaEstado.ocupada) r.habitacionId,
    };
    final disponibles = habitacionesParaReserva(
      habitaciones: estado.habitaciones,
      idsOcupadas: ocupadas,
    );
    if (disponibles.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No hay habitaciones disponibles para reservar.'),
        ),
      );
      return;
    }

    // Antes de abrir el modal se pregunta el tipo para filtrar el selector.
    final tipos = tiposHabitacionParaReserva(disponibles);
    final tipo = await showTipoHabitacionReservaDialog(context, tipos: tipos);
    if (!context.mounted || tipo == null) return;

    final filtradas = habitacionesParaReserva(
      habitaciones: disponibles,
      idsOcupadas: ocupadas,
      tipo: tipo.isEmpty ? null : tipo,
    );
    if (filtradas.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('No hay habitaciones libres del tipo "$tipo".'),
        ),
      );
      return;
    }

    final ok = await showNuevaReservaDialog(
      context,
      repo: repo,
      habitaciones: filtradas,
    );
    if (ok) {
      ref.invalidate(hostelReservasActivasProvider);
      ref.invalidate(hostelEstadoProvider);
    }
  }

  /// Mueve una reserva/estancia a la habitación donde se soltó la tarjeta.
  Future<void> _moverReserva(BuildContext context, WidgetRef ref,
      HostelReserva reserva, Habitacion destino) async {
    if (destino.id == reserva.habitacionId) return;
    final repo = ref.read(hosteleriaRepoProvider);
    if (repo == null) return;
    if (!destino.operativaLibre) {
      _mensaje(
        context,
        'La habitación ${destino.numero} está en '
        '${EstadoHabitacion.label(destino.estado).toLowerCase()}.',
      );
      return;
    }
    try {
      await repo.moverReserva(
        reservaId: reserva.id,
        nuevaHabitacionId: destino.id,
      );
      if (!context.mounted) return;
      _invalidar(ref);
      _mensaje(context, 'Reserva movida a la habitación ${destino.numero}.');
    } catch (e) {
      if (!context.mounted) return;
      final texto = e.toString().replaceFirst('Exception: ', '');
      _mensaje(context, 'No se pudo mover la reserva: $texto', error: true);
    }
  }

  void _mensaje(BuildContext context, String texto, {bool error = false}) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(texto),
        backgroundColor: error ? Theme.of(context).colorScheme.error : null,
      ),
    );
  }

  /// Cambia el estado operativo de una habitación (libre / aseo / mantenimiento).
  Future<void> _cambiarEstadoHabitacion(BuildContext context, WidgetRef ref,
      ({Habitacion habitacion, String estado}) c) async {
    final repo = ref.read(hosteleriaRepoProvider);
    if (repo == null) return;
    try {
      switch (c.estado) {
        case 'libre':
          await repo.marcarLimpia(c.habitacion.id);
        case 'aseo':
          await repo.enviarAAseo(c.habitacion.id);
        case 'mantenimiento':
          await repo.ponerEnMantenimiento(c.habitacion.id);
      }
      _invalidar(ref);
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error al cambiar estado: $e'),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    }
  }

  Widget _vacio(BuildContext context, WidgetRef ref) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.hotel_outlined, size: 80),
          const SizedBox(height: 20),
          const Text('No hay habitaciones registradas',
              style: TextStyle(fontSize: 18)),
          const SizedBox(height: 8),
          Text(
            'Registre habitaciones desde el módulo POS (Configuración). '
            'En modo pruebas (SQLite) las habitaciones se crean en la base de '
            'datos local.',
            style: TextStyle(
              fontSize: 14,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () {
              ref.invalidate(hostelDbBackendProvider);
              ref.invalidate(hosteleriaRepoProvider);
              ref.invalidate(hostelEstadoProvider);
            },
            icon: const Icon(Icons.refresh),
            label: const Text('Reintentar'),
          ),
        ],
      ),
    );
  }
}
