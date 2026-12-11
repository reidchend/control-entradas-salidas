import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/usuarios_providers.dart';
import '../../../core/auth/usuarios_repository.dart';
import '../../../core/data/postgres_providers.dart';
import '../../../core/models/hosteleria_models.dart';
import '../../../core/models/pos_models.dart';
import 'cuenta_models.dart';
import 'grupo_models.dart';
import 'hostel_cuentas_repository.dart';
import 'hostel_db_notifier.dart';
import 'hostel_postgres_backend.dart';
import 'hostel_turno_models.dart';
import 'hostel_turnos_repository.dart';
import 'metodo_pago_models.dart';
import 'hosteleria_repository.dart';

/// Verifica un PIN contra un hash SHA-256 almacenado localmente.
bool verificarPinLocal(String pin, String? pinHash) {
  if (pinHash == null || pinHash.isEmpty) return true; // sin contraseña
  final hash = sha256.convert(utf8.encode(pin.trim())).toString();
  return hash == pinHash;
}

/// Repositorio compartido del módulo Hostelería.
///
/// Expone el repositorio de forma síncrona gracias a [hostelDbBackendProvider]
/// (StateNotifier). Si el backend aún no se inicializó o falló, devuelve null.
final hosteleriaRepoProvider = Provider<HosteleriaRepository?>((ref) {
  final backend = ref.watch(hostelDbBackendProvider);
  if (backend == null) return null;
  return HosteleriaRepository(backend);
});

/// Repositorio de cuentas (deudas y saldos a favor) compartido por la UI.
final hostelCuentasRepoProvider = Provider<HostelCuentasRepository?>((ref) {
  final backend = ref.watch(hostelDbBackendProvider);
  if (backend == null) return null;
  return HostelCuentasRepository(backend);
});

/// Repositorio de turnos compartidos y cierres de caja de Hostelería.
final hostelTurnosRepoProvider = Provider<HostelTurnosRepository?>((ref) {
  final backend = ref.watch(hostelDbBackendProvider);
  if (backend == null) return null;
  return HostelTurnosRepository(backend);
});

/// Turno abierto actual con aperturista, participantes y totales.
/// `null` = no hay turno abierto (o la base aún no tiene el DDL de turnos).
final hostelTurnoAbiertoProvider =
    FutureProvider.autoDispose<HostelTurnoAbierto?>((ref) async {
  final repo = ref.watch(hostelTurnosRepoProvider);
  if (repo == null) return null;
  try {
    return await repo.getTurnoAbiertoDetalle();
  } catch (_) {
    return null;
  }
});

/// IDs de los usuarios dentro del turno abierto, para marcarlos en el login.
final hostelUsuariosEnTurnoProvider =
    FutureProvider.autoDispose<Set<int>>((ref) async {
  final turno = await ref.watch(hostelTurnoAbiertoProvider.future);
  return turno?.usuariosEnTurno ?? <int>{};
});

/// Tipos de habitación con capacidad y costo (catálogo local del módulo).
final hostelTiposHabitacionProvider =
    FutureProvider.autoDispose<List<TipoHabitacion>>((ref) async {
  final repo = ref.watch(hosteleriaRepoProvider);
  if (repo == null) return const <TipoHabitacion>[];
  return repo.getTiposHabitacion();
});

/// Métodos de pago activos disponibles en el check-in.
final hostelMetodosPagoProvider =
    FutureProvider.autoDispose<List<MetodoPago>>((ref) async {
  final repo = ref.watch(hosteleriaRepoProvider);
  if (repo == null) return const [MetodoPago.efectivoPorDefecto];
  return repo.cuentas.metodosPago();
});

/// Resúmenes por cliente para la segunda pestaña de Hostelería.
final hostelResumenesCuentasProvider = FutureProvider.autoDispose
    .family<List<CuentaResumen>, String>((ref, q) async {
  final repo = ref.watch(hostelCuentasRepoProvider);
  if (repo == null) return const <CuentaResumen>[];
  return repo.resumenes(q: q);
});

/// Grupos de habitaciones con sus estancias y deuda pendiente total.
final hostelGruposResumenProvider =
    FutureProvider.autoDispose<List<GrupoResumen>>((ref) async {
  final repo = ref.watch(hosteleriaRepoProvider);
  if (repo == null) return const <GrupoResumen>[];
  try {
    return await repo.getGruposResumen();
  } catch (_) {
    // Si producción todavía no tiene la tabla/columna de grupos, la pestaña
    // queda vacía en vez de mostrar un error de esquema.
    return const <GrupoResumen>[];
  }
});

/// Indica si el módulo está usando SQLite local (modo pruebas) en vez de
/// PostgreSQL (producción). Útil para mostrar un indicador visual al usuario.
final hostelModoPruebasProvider = Provider<bool>((ref) {
  final backend = ref.watch(hostelDbBackendProvider);
  // Si el backend es PostgresDbBackend, no es modo pruebas. De lo contrario,
  // asumimos SQLite (modo pruebas).
  return backend is! PostgresDbBackend;
});

/// Usuarios de recepción leídos desde SQLite local (modo pruebas sin Postgres).
final hostelUsuariosSqliteProvider =
    FutureProvider.autoDispose<List<Usuario>>((ref) async {
  final backend = ref.watch(hostelDbBackendProvider);
  if (backend == null) return const [];
  final filas = await backend.executeSql(
    'SELECT * FROM hosteleria_usuarios WHERE activo = 1 ORDER BY nombre',
  );
  return [
    for (final f in filas)
      Usuario(
        id: f['id'] as int,
        nombre: f['nombre'] as String,
        pinHash: f['pin_hash'] as String?,
        nivel: (f['es_admin'] as int?) == 1
            ? NivelUsuario.admin
            : NivelUsuario.basico,
        activo: true,
        modulos: const {'hosteleria'},
      ),
  ];
});

/// Recepcionistas con acceso al módulo Hostelería (login de la app).
final hostelUsuariosProvider =
    FutureProvider.autoDispose<List<Usuario>>((ref) async {
  final repo = ref.watch(usuariosRepoProvider);
  if (repo != null) {
    return repo.listarPorModulo(UsuariosRepository.moduloHosteleria);
  }
  return await ref.read(hostelUsuariosSqliteProvider.future);
});

/// Estado combinado del módulo: habitaciones + reserva activa por habitación.
class HostelEstado {
  const HostelEstado({
    required this.habitaciones,
    required this.reservasActivas,
    this.deudaPorReserva = const {},
  });

  final List<Habitacion> habitaciones;
  final List<HostelReserva> reservasActivas;

  /// Total de deuda pendiente por reserva (para marcar la tarjeta en amarillo).
  final Map<int, double> deudaPorReserva;

  /// Reservas que pintan la tarjeta en la vista actual: las ocupadas siempre
  /// y las reservadas solo cuando hoy cae dentro de su rango de fechas. Una
  /// reserva con entrada mañana debe verse normal hasta que llegue el día.
  Map<int, HostelReserva> get reservasPorHabitacion {
    final hoy = DateTime.now();
    return {
      for (final r in reservasActivas)
        if (r.ocupaHabitacion &&
            (r.estado == HostelReservaEstado.ocupada || r.cubreDia(hoy)))
          r.habitacionId: r,
    };
  }
}

/// Habitaciones POS (compartidas con el POS) + reservas activas.
final hostelEstadoProvider =
    FutureProvider.autoDispose<HostelEstado>((ref) async {
  final repo = ref.watch(hosteleriaRepoProvider);
  if (repo == null) {
    return const HostelEstado(habitaciones: [], reservasActivas: []);
  }
  final habs = await repo.getHabitaciones(soloActivas: true);
  final reservas = await repo.getReservas();
  // Si la BD de producción todavía no tiene la tabla de cuentas, el grid debe
  // seguir funcionando; simplemente no marca deudas pendientes.
  Map<int, double> deudas = const {};
  try {
    deudas = await repo.cuentas.deudaPendientePorReserva();
  } catch (_) {}
  return HostelEstado(
    habitaciones: habs,
    deudaPorReserva: deudas,
    reservasActivas: [
      for (final r in reservas)
        if (r.estado == HostelReservaEstado.reservada ||
            r.estado == HostelReservaEstado.ocupada)
          r,
    ],
  );
});

/// Habitaciones con una comanda POS abierta (consumo en el restaurante).
///
/// Se lee de PostgreSQL aunque Hostelería esté en modo pruebas (SQLite): el
/// POS es quien registra las comandas en la base compartida. Si no hay
/// conexión, devuelve un conjunto vacío y el grid no muestra el indicador.
final hostelComandasPosProvider =
    FutureProvider.autoDispose<Set<int>>((ref) async {
  final pg = ref.watch(postgresServiceProvider);
  if (pg == null) return const <int>{};
  try {
    final rows = await pg.executeSql(
      "SELECT DISTINCT habitacion_id FROM pos_comandas "
      "WHERE estado = 'abierta' AND habitacion_id IS NOT NULL",
    );
    return {
      for (final r in rows)
        if (r['habitacion_id'] is num) (r['habitacion_id'] as num).toInt(),
    };
  } catch (_) {
    // POS sin migración, sin conexión o base distinta: el grid sigue normal.
    return const <int>{};
  }
});

/// Reservas activas (reservada/ocupada) con datos del huésped.
final hostelReservasActivasProvider =
    FutureProvider.autoDispose<List<HostelReserva>>((ref) async {
  final repo = ref.watch(hosteleriaRepoProvider);
  if (repo == null) return const [];
  final reservas = await repo.getReservas();
  return [
    for (final r in reservas)
      if (r.estado == HostelReservaEstado.reservada ||
          r.estado == HostelReservaEstado.ocupada)
        r,
  ];
});
