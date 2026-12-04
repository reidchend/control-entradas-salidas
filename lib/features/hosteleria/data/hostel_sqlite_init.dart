/// Inicialización de SQLite para el módulo Hostelería.
///
/// Al abrir la app de hostelería se detecta si existe un archivo `.db`
/// junto al ejecutable.
/// - Si no existe: se crea con todo el esquema de hostelería e importa los
///   datos maestros (tipos_habitacion, habitaciones) desde PostgreSQL si
///   está disponible, para que el grid muestre los datos reales sin tocar
///   la BD original.
/// - Si existe: se abre tal cual.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:control_entradas_salidas/core/data/postgres_service.dart';

import 'hostel_db_backend.dart';
import 'hostel_sqlite_backend.dart';
import 'hostel_sqlite_seed.dart';

/// Nombre del archivo de base de datos local de hostelería.
const _dbFileName = 'lycoris_hosteleria.db';

/// Retorna la ruta completa del archivo `.db` de hostelería.
///
/// Se ubica en el mismo directorio del ejecutable para que sea fácil de
/// encontrar y respaldar.
Future<String> getHostelDbPath() async {
  final exe = Platform.script.toFilePath();
  final dir = p.dirname(exe);
  return p.join(dir, _dbFileName);
}

/// Abre (o crea) la base de datos SQLite de hostelería y ejecuta el esquema
/// completo. Retorna un [SqliteDbBackend] listo para usar.
///
/// Si hay una conexión PostgreSQL disponible, importa los datos maestros
/// (tipos_habitacion y habitaciones) desde Postgres a SQLite para que el
/// usuario vea sus habitaciones reales sin tocar la BD original.
Future<SqliteDbBackend> initHosteleriaSqlite({
  PostgresService? origenPostgres,
}) async {
  SqliteDbBackend.initFFI();
  final backend = SqliteDbBackend(await getHostelDbPath());
  await backend.open();

  // Importar datos maestros desde Postgres si está disponible.
  // Esto pobla el SQLite local con las habitaciones reales para que el
  // grid se muestre correctamente, sin modificar la BD original.
  if (origenPostgres != null) {
    await _importarDatosMaestrosDesdePostgres(origenPostgres, backend);
  }

  // Si no hay PostgreSQL (o el esquema era más viejo), el catálogo local
  // garantiza que el JOIN de capacidades tenga filas que leer.
  await ensureTiposHabitacion(backend);
  await ensureMetodosPago(backend);

  return backend;
}

/// Copia solo los datos maestros (tipos_habitacion, habitaciones) desde
/// PostgreSQL a SQLite. No toca reservas, huéspedes ni otras tablas.
///
/// Solo lee de Postgres; nunca escribe en la BD original.
Future<void> _importarDatosMaestrosDesdePostgres(
  PostgresService pg,
  SqliteDbBackend sqlite,
) async {
  final tablas = ['tipos_habitacion', 'habitaciones'];

  for (final tabla in tablas) {
    try {
      final filas = await pg.executeSql('SELECT * FROM $tabla');
      if (filas.isEmpty) continue;

      // Postgres puede tener columnas que la BD local todavía no tiene. Se
      // filtran para que un `activo`/timestamp nuevo no tire toda la importación.
      final columnasDestino = await _columnasDe(sqlite, tabla);
      for (final fila in filas) {
        final data = <String, dynamic>{};
        fila.forEach((k, v) {
          if (v != null && columnasDestino.contains(k)) data[k] = v;
        });
        if (data.isEmpty) continue;
        await _upsertFila(sqlite, tabla, data);
      }
    } catch (e) {
      // Sin Postgres o con esquema distinto se sigue con el catálogo semilla.
    }
  }
}

Future<Set<String>> _columnasDe(SqliteDbBackend db, String tabla) async {
  final info = await db.executeSql('PRAGMA table_info($tabla)');
  return info.map((f) => f['name'] as String).toSet();
}

/// Inserta o actualiza por id para que reiniciar la app no duplique maestros
/// ni pierda cambios de capacidad hechos en PostgreSQL.
Future<void> _upsertFila(
  HostelDbBackend db,
  String tabla,
  Map<String, dynamic> data,
) async {
  final id = data['id'];
  if (id is int) {
    final actual = await db.fetchById(tabla, id);
    if (actual != null) {
      final cambios = Map<String, dynamic>.from(data)..remove('id');
      if (cambios.isNotEmpty) await db.updateById(tabla, id, cambios);
      return;
    }
  }
  await db.insert(tabla, data);
}
