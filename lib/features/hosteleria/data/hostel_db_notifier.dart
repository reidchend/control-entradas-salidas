import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/data/postgres_providers.dart';
import 'hostel_db_backend.dart';
import 'hostel_postgres_backend.dart';
import 'hostel_sqlite_init.dart';

/// Notifier que inicializa el backend de base de datos de Hostelería una sola
/// vez y expone el resultado de forma síncrona mediante [state].
///
/// Esto permite acceder al repositorio sin esperar un `FutureProvider`, lo que
/// evita que el repo sea `null` mientras se carga o tras un error transitorio.
///
/// Selección de backend:
/// - **Release (producción):** PostgreSQL compartido con el POS. Las tablas
///   `hosteleria_*` viven en la misma base, así que las deudas que crea el POS
///   aparecen de inmediato en Hostelería.
/// - **Debug (pruebas):** SQLite local (`.db` junto al ejecutable) para no
///   tocar la base real. Si SQLite no se puede abrir, cae a Postgres.
class HostelDbStateNotifier extends StateNotifier<HostelDbBackend?> {
  HostelDbStateNotifier(this._ref) : super(null) {
    _inicializar();
  }

  final Ref _ref;

  Future<void> _inicializar() async {
    final pg = _ref.read(postgresServiceProvider);

    // Producción: una sola base compartida con el POS. No se hace fallback
    // silencioso a SQLite con Postgres configurado para no partir los datos.
    if (kReleaseMode && pg != null) {
      state = PostgresDbBackend(pg);
      return;
    }

    // Pruebas (debug) o producción sin Postgres configurado: SQLite local,
    // que importa los datos maestros (habitaciones) desde Postgres si existe.
    try {
      final backend = await initHosteleriaSqlite(origenPostgres: pg);
      state = backend;
      return;
    } catch (_) {}

    // Último recurso: Postgres directo si SQLite no se pudo crear.
    try {
      if (pg != null) {
        state = PostgresDbBackend(pg);
        return;
      }
    } catch (_) {}

    // Si nada funciona, queda null y la UI mostrará el mensaje de error.
    state = null;
  }
}

/// Proveedor del backend de base de datos. El valor es síncrono
/// (`HostelDbBackend?`) una vez que el notifier terminó de inicializarse.
final hostelDbBackendProvider =
    StateNotifierProvider<HostelDbStateNotifier, HostelDbBackend?>((ref) {
  return HostelDbStateNotifier(ref);
});
