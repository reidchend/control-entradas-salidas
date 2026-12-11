/// Migraciones ligeras del esquema SQLite de Hostelería.
///
/// `CREATE TABLE IF NOT EXISTS` no modifica tablas que ya existen, así que una
/// base creada por una versión anterior se queda sin columnas nuevas. En
/// particular, un `tipos_habitacion` viejo solo tiene `id, nombre, capacidad`
/// y la importación desde Postgres falla al intentar insertar `activo`.
library;

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Tablas agregadas después de la versión 1 del esquema.
const List<String> _tablasNuevas = [
  '''
  CREATE TABLE IF NOT EXISTS hosteleria_grupos (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      nombre TEXT NOT NULL,
      notas TEXT,
      activo INTEGER DEFAULT 1,
      creado_en TEXT,
      updated_at TEXT
  );
  ''',
  // primero la operación, luego los asientos que la referencian
  '''
  CREATE TABLE IF NOT EXISTS hosteleria_pagos (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      huesped_id INTEGER NOT NULL,
      reserva_id INTEGER,
      metodo TEXT NOT NULL,
      monto REAL NOT NULL DEFAULT 0,
      monto_efectivo REAL NOT NULL DEFAULT 0,
      monto_favor REAL NOT NULL DEFAULT 0,
      referencia TEXT,
      creado_en TEXT,
      notas TEXT,
      FOREIGN KEY (huesped_id) REFERENCES hosteleria_huespedes(id),
      FOREIGN KEY (reserva_id) REFERENCES hosteleria_reservas(id)
  );
  ''',
  '''
  CREATE TABLE IF NOT EXISTS hosteleria_cuentas (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      huesped_id INTEGER NOT NULL,
      reserva_id INTEGER,
      tipo TEXT NOT NULL DEFAULT 'deuda',
      descripcion TEXT NOT NULL,
      monto REAL NOT NULL DEFAULT 0,
      monto_original REAL,
      monto_pendiente REAL,
      pago_id INTEGER,
      referencia TEXT,
      estado TEXT NOT NULL DEFAULT 'pendiente',
      creado_en TEXT,
      pagado_en TEXT,
      FOREIGN KEY (pago_id) REFERENCES hosteleria_pagos(id),
      FOREIGN KEY (huesped_id) REFERENCES hosteleria_huespedes(id),
      FOREIGN KEY (reserva_id) REFERENCES hosteleria_reservas(id)
  );
  ''',
  'CREATE INDEX IF NOT EXISTS idx_hosteleria_cuentas_huesped ON hosteleria_cuentas(huesped_id);',
  'CREATE INDEX IF NOT EXISTS idx_hosteleria_cuentas_reserva ON hosteleria_cuentas(reserva_id);',
  'CREATE INDEX IF NOT EXISTS idx_hosteleria_cuentas_estado ON hosteleria_cuentas(estado);',
  '''
  CREATE TABLE IF NOT EXISTS hosteleria_pago_aplicaciones (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      pago_id INTEGER NOT NULL,
      cuenta_id INTEGER NOT NULL,
      monto REAL NOT NULL DEFAULT 0,
      creado_en TEXT,
      UNIQUE (pago_id, cuenta_id),
      FOREIGN KEY (pago_id) REFERENCES hosteleria_pagos(id),
      FOREIGN KEY (cuenta_id) REFERENCES hosteleria_cuentas(id)
  );
  ''',
  'CREATE INDEX IF NOT EXISTS idx_hosteleria_pagos_huesped ON hosteleria_pagos(huesped_id);',
  'CREATE INDEX IF NOT EXISTS idx_hosteleria_pago_aplicaciones_pago ON hosteleria_pago_aplicaciones(pago_id);',
  'CREATE INDEX IF NOT EXISTS idx_hosteleria_pago_aplicaciones_cuenta ON hosteleria_pago_aplicaciones(cuenta_id);',
  '''
  CREATE TABLE IF NOT EXISTS hosteleria_metodos_pago (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      codigo TEXT NOT NULL UNIQUE,
      nombre TEXT NOT NULL,
      requisitos TEXT NOT NULL DEFAULT '[]',
      activo INTEGER NOT NULL DEFAULT 1,
      creado_en TEXT
  );
  ''',
  // Turnos compartidos y cierres (mismo modelo que el POS).
  '''
  CREATE TABLE IF NOT EXISTS hosteleria_sesiones (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      usuario_id INTEGER NOT NULL,
      abierta_en TEXT NOT NULL,
      cerrada_en TEXT,
      caja_inicial REAL NOT NULL DEFAULT 0,
      caja_final REAL,
      origen_apertura TEXT DEFAULT 'pc',
      cerrada_por_usuario_id INTEGER,
      sync_uuid TEXT,
      created_at TEXT,
      updated_at TEXT
  );
  ''',
  '''
  CREATE TABLE IF NOT EXISTS hosteleria_turno_participantes (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      sesion_id INTEGER NOT NULL,
      usuario_id INTEGER NOT NULL,
      unido_en TEXT,
      ultima_actividad_en TEXT,
      salio_en TEXT,
      created_at TEXT,
      updated_at TEXT,
      UNIQUE (sesion_id, usuario_id),
      FOREIGN KEY (sesion_id) REFERENCES hosteleria_sesiones(id)
  );
  ''',
  '''
  CREATE TABLE IF NOT EXISTS hosteleria_cierres (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      sesion_id INTEGER NOT NULL UNIQUE,
      usuario_id INTEGER NOT NULL,
      cerrado_por_usuario_id INTEGER,
      abierta_en TEXT,
      cerrada_en TEXT,
      caja_inicial REAL NOT NULL DEFAULT 0,
      total_cobrado REAL NOT NULL DEFAULT 0,
      caja_final REAL NOT NULL DEFAULT 0,
      reporte_simple_json TEXT,
      reporte_detallado_json TEXT,
      sync_uuid TEXT,
      created_at TEXT,
      updated_at TEXT,
      FOREIGN KEY (sesion_id) REFERENCES hosteleria_sesiones(id)
  );
  ''',
  '''
  CREATE TABLE IF NOT EXISTS hosteleria_settings (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      key TEXT NOT NULL UNIQUE,
      value TEXT NOT NULL DEFAULT '',
      actualizado_en TEXT
  );
  ''',
];

const List<({String tabla, String columna, String ddl})> _migracionesColumnas =
    [
  (
    tabla: 'tipos_habitacion',
    columna: 'costo',
    ddl: 'ALTER TABLE tipos_habitacion ADD COLUMN costo REAL DEFAULT 0',
  ),
  (
    tabla: 'tipos_habitacion',
    columna: 'activo',
    ddl: 'ALTER TABLE tipos_habitacion ADD COLUMN activo INTEGER DEFAULT 1',
  ),
  (
    tabla: 'tipos_habitacion',
    columna: 'creado_en',
    ddl: 'ALTER TABLE tipos_habitacion ADD COLUMN creado_en TEXT',
  ),
  (
    tabla: 'tipos_habitacion',
    columna: 'updated_at',
    ddl: 'ALTER TABLE tipos_habitacion ADD COLUMN updated_at TEXT',
  ),
  (
    tabla: 'habitaciones',
    columna: 'estado',
    ddl: "ALTER TABLE habitaciones ADD COLUMN estado TEXT DEFAULT 'libre'",
  ),
  (
    tabla: 'habitaciones',
    columna: 'estado_notas',
    ddl: 'ALTER TABLE habitaciones ADD COLUMN estado_notas TEXT',
  ),
  (
    tabla: 'habitaciones',
    columna: 'estado_actualizado_en',
    ddl: 'ALTER TABLE habitaciones ADD COLUMN estado_actualizado_en TEXT',
  ),
  (
    tabla: 'hosteleria_cuentas',
    columna: 'monto_original',
    ddl: 'ALTER TABLE hosteleria_cuentas ADD COLUMN monto_original REAL',
  ),
  (
    tabla: 'hosteleria_cuentas',
    columna: 'monto_pendiente',
    ddl: 'ALTER TABLE hosteleria_cuentas ADD COLUMN monto_pendiente REAL',
  ),
  (
    tabla: 'hosteleria_cuentas',
    columna: 'pago_id',
    ddl: 'ALTER TABLE hosteleria_cuentas ADD COLUMN pago_id INTEGER',
  ),
  (
    tabla: 'hosteleria_cuentas',
    columna: 'referencia',
    ddl: 'ALTER TABLE hosteleria_cuentas ADD COLUMN referencia TEXT',
  ),
  (
    tabla: 'hosteleria_pagos',
    columna: 'referencia',
    ddl: 'ALTER TABLE hosteleria_pagos ADD COLUMN referencia TEXT',
  ),
  (
    tabla: 'hosteleria_pagos',
    columna: 'monto_efectivo',
    ddl: 'ALTER TABLE hosteleria_pagos ADD COLUMN monto_efectivo REAL',
  ),
  (
    tabla: 'hosteleria_pagos',
    columna: 'monto_favor',
    ddl: 'ALTER TABLE hosteleria_pagos ADD COLUMN monto_favor REAL',
  ),
  (
    tabla: 'hosteleria_reservas',
    columna: 'grupo_id',
    ddl: 'ALTER TABLE hosteleria_reservas ADD COLUMN grupo_id INTEGER',
  ),
  (
    tabla: 'hosteleria_grupos',
    columna: 'color',
    ddl:
        "ALTER TABLE hosteleria_grupos ADD COLUMN color TEXT DEFAULT '#4CAF50'",
  ),
  (
    tabla: 'hosteleria_grupos',
    columna: 'lider_huesped_id',
    ddl: 'ALTER TABLE hosteleria_grupos ADD COLUMN lider_huesped_id INTEGER',
  ),
  (
    tabla: 'hosteleria_pagos',
    columna: 'sesion_id',
    ddl: 'ALTER TABLE hosteleria_pagos ADD COLUMN sesion_id INTEGER',
  ),
  (
    tabla: 'hosteleria_pagos',
    columna: 'usuario_id',
    ddl: 'ALTER TABLE hosteleria_pagos ADD COLUMN usuario_id INTEGER',
  ),
];

/// Crea las tablas/columnas nuevas sin tocar los datos existentes.
Future<void> migrarEsquemaSqlite(Database db) async {
  for (final ddl in _tablasNuevas) {
    await db.execute(ddl);
  }
  for (final migracion in _migracionesColumnas) {
    final info = await db.rawQuery('PRAGMA table_info(${migracion.tabla})');
    final existe = info.any((f) => f['name'] == migracion.columna);
    if (!existe) await db.execute(migracion.ddl);
  }

  // Índices que dependen de columnas agregadas por migración.
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_hosteleria_reservas_grupo '
    'ON hosteleria_reservas(grupo_id)',
  );
  // Un solo turno abierto a la vez.
  await db.execute(
    'CREATE UNIQUE INDEX IF NOT EXISTS idx_hosteleria_sesiones_unica_abierta '
    'ON hosteleria_sesiones(cerrada_en) WHERE cerrada_en IS NULL',
  );
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_hosteleria_turno_participantes_sesion '
    'ON hosteleria_turno_participantes(sesion_id)',
  );
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_hosteleria_cierres_sesion '
    'ON hosteleria_cierres(sesion_id)',
  );
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_hosteleria_pagos_sesion '
    'ON hosteleria_pagos(sesion_id)',
  );
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_hosteleria_pagos_usuario '
    'ON hosteleria_pagos(usuario_id)',
  );

  // Backfill idempotente: las bases viejas only tienen `monto` (que ya fue
  // reducido por pagos parciales). Lo restauramos como importe original y
  // saldo pendiente; la deuda pagada queda con pendiente 0.
  await db.execute('''
    UPDATE hosteleria_cuentas
    SET monto_original = COALESCE(monto_original, monto),
        monto_pendiente = COALESCE(
          monto_pendiente,
          CASE WHEN estado = 'pendiente' THEN monto ELSE 0 END
        )
    WHERE monto_original IS NULL OR monto_pendiente IS NULL
  ''');

  // Los pagos creados antes del libro no tenían referencia ni desglose.
  // Se deja una referencia legible y todo el importe como efectivo para no
  // perder el historial; los nuevos pagos ya guardan ambos importes.
  await db.execute('''
    UPDATE hosteleria_pagos
    SET referencia = COALESCE(
          referencia,
          'PAGO-' || id || ' · ' || COALESCE(metodo, 'Efectivo')
        ),
        monto_efectivo = COALESCE(monto_efectivo, monto),
        monto_favor = COALESCE(monto_favor, 0)
    WHERE referencia IS NULL OR monto_efectivo IS NULL OR monto_favor IS NULL
  ''');
}
