/// Esquema SQL de Hostelería para SQLite.
///
/// Se ejecuta al crear la base de datos local (`.db` junto al ejecutable).
/// Incluye las tablas propias de hostelería y las tablas compartidas con el
/// POS (`habitaciones`, `tipos_habitacion`) para que el módulo sea autónomo.
///
/// Los datos de ejemplo están comentados: descomentarlos si se quiere poblar
/// la base de pruebas con contenido real.
final List<String> hosteleriaSqliteSchema = [
  // -------------------------------------------------------------------
  // Tablas compartidas con el POS (solo lectura desde hostelería)
  // -------------------------------------------------------------------
  '''
  CREATE TABLE IF NOT EXISTS tipos_habitacion (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      nombre TEXT NOT NULL,
      capacidad INTEGER DEFAULT 1,
      costo REAL DEFAULT 0,
      activo INTEGER DEFAULT 1,
      creado_en TEXT,
      updated_at TEXT
  );
  ''',
  '''
  CREATE TABLE IF NOT EXISTS habitaciones (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      numero TEXT NOT NULL,
      piso TEXT,
      tipo TEXT,
      tipo_id INTEGER,
      activo INTEGER DEFAULT 1,
      creado_en TEXT,
      updated_at TEXT,
      estado TEXT DEFAULT 'libre',
      estado_notas TEXT,
      estado_actualizado_en TEXT,
      FOREIGN KEY (tipo_id) REFERENCES tipos_habitacion(id)
  );
  ''',
  // -------------------------------------------------------------------
  // Tablas propias de Hostelería
  // -------------------------------------------------------------------
  '''
  CREATE TABLE IF NOT EXISTS hosteleria_huespedes (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      nombre TEXT NOT NULL,
      apellido TEXT,
      tipo_documento TEXT,
      numero_documento TEXT,
      fecha_nacimiento TEXT,
      estado_civil TEXT,
      nacionalidad TEXT,
      profesion TEXT,
      procedencia TEXT,
      destino TEXT,
      telefono TEXT,
      correo TEXT,
      notas TEXT,
      cedula TEXT,
      creado_en TEXT,
      updated_at TEXT
  );
  ''',
  '''
  CREATE TABLE IF NOT EXISTS hosteleria_grupos (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      nombre TEXT NOT NULL,
      notas TEXT,
      activo INTEGER DEFAULT 1,
      color TEXT DEFAULT '#4CAF50',
      lider_huesped_id INTEGER,
      creado_en TEXT,
      updated_at TEXT
  );
  ''',
  '''
  CREATE TABLE IF NOT EXISTS hosteleria_reservas (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      habitacion_id INTEGER NOT NULL,
      huesped_id INTEGER NOT NULL,
      fecha_inicio TEXT NOT NULL,
      fecha_fin TEXT NOT NULL,
      estado TEXT NOT NULL DEFAULT 'reservada',
      hora_entrada TEXT,
      hora_salida TEXT,
      modalidad TEXT DEFAULT 'noche',
      bloque_horas INTEGER,
      hora_limite TEXT,
      grupo_id INTEGER,
      notas TEXT,
      creado_en TEXT,
      updated_at TEXT,
      FOREIGN KEY (habitacion_id) REFERENCES habitaciones(id),
      FOREIGN KEY (huesped_id) REFERENCES hosteleria_huespedes(id),
      FOREIGN KEY (grupo_id) REFERENCES hosteleria_grupos(id)
  );
  ''',
  '''
  CREATE TABLE IF NOT EXISTS hosteleria_reserva_personas (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      reserva_id INTEGER NOT NULL,
      huesped_id INTEGER NOT NULL,
      rol TEXT NOT NULL DEFAULT 'acompanante',
      FOREIGN KEY (reserva_id) REFERENCES hosteleria_reservas(id),
      FOREIGN KEY (huesped_id) REFERENCES hosteleria_huespedes(id)
  );
  ''',
  '''
  CREATE TABLE IF NOT EXISTS hosteleria_vehiculos (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      reserva_id INTEGER NOT NULL,
      placa TEXT NOT NULL,
      modelo TEXT,
      FOREIGN KEY (reserva_id) REFERENCES hosteleria_reservas(id)
  );
  ''',
  // -------------------------------------------------------------------
  // Turnos compartidos y cierres de caja (mismo modelo que el POS).
  // -------------------------------------------------------------------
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
  // -------------------------------------------------------------------
  // Libro ligero: pagos (operaciones) y asientos (debe / haber).
  // Los pagos se crean primero porque los asientos los referencian.
  // -------------------------------------------------------------------
  '''
  CREATE TABLE IF NOT EXISTS hosteleria_pagos (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      huesped_id INTEGER NOT NULL,
      reserva_id INTEGER,
      -- Turno y operador que registraron el cobro (NULL en pagos viejos).
      sesion_id INTEGER,
      usuario_id INTEGER,
      metodo TEXT NOT NULL,
      -- Total aplicado: efectivo recibido + saldo a favor usado.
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
      -- 'deuda' = debe (cargo); 'favor' = haber (crédito/devolución).
      tipo TEXT NOT NULL DEFAULT 'deuda',
      descripcion TEXT NOT NULL,
      monto REAL NOT NULL DEFAULT 0,
      -- Importe original del asiento (nunca se reduce).
      monto_original REAL,
      -- Deuda: lo que falta por pagar. Favor: lo que sigue disponible.
      monto_pendiente REAL,
      -- Operación que generó o aplicó este asiento.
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
  // -------------------------------------------------------------------
  // Métodos de pago configurables (por ahora solo Efectivo)
  // -------------------------------------------------------------------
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
  // -------------------------------------------------------------------
  // Ajustes locales (tasa de cambio USD -> Bs, etc.)
  // -------------------------------------------------------------------
  '''
  CREATE TABLE IF NOT EXISTS hosteleria_settings (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      key TEXT NOT NULL UNIQUE,
      value TEXT NOT NULL DEFAULT '',
      actualizado_en TEXT
  );
  ''',
  // -------------------------------------------------------------------
  // Índices útiles
  // -------------------------------------------------------------------
  'CREATE INDEX IF NOT EXISTS idx_hosteleria_cuentas_huesped ON hosteleria_cuentas(huesped_id);',
  'CREATE INDEX IF NOT EXISTS idx_hosteleria_cuentas_reserva ON hosteleria_cuentas(reserva_id);',
  'CREATE INDEX IF NOT EXISTS idx_hosteleria_cuentas_estado ON hosteleria_cuentas(estado);',
  'CREATE INDEX IF NOT EXISTS idx_hosteleria_pagos_huesped ON hosteleria_pagos(huesped_id);',
  'CREATE INDEX IF NOT EXISTS idx_hosteleria_pago_aplicaciones_pago ON hosteleria_pago_aplicaciones(pago_id);',
  'CREATE INDEX IF NOT EXISTS idx_hosteleria_pago_aplicaciones_cuenta ON hosteleria_pago_aplicaciones(cuenta_id);',
  'CREATE INDEX IF NOT EXISTS idx_hosteleria_reservas_habitacion ON hosteleria_reservas(habitacion_id);',
  'CREATE INDEX IF NOT EXISTS idx_hosteleria_reservas_estado ON hosteleria_reservas(estado);',
  'CREATE INDEX IF NOT EXISTS idx_hosteleria_reservas_fechas ON hosteleria_reservas(fecha_inicio, fecha_fin);',
  'CREATE INDEX IF NOT EXISTS idx_hosteleria_reservas_grupo ON hosteleria_reservas(grupo_id);',
  'CREATE INDEX IF NOT EXISTS idx_hosteleria_reserva_personas_reserva ON hosteleria_reserva_personas(reserva_id);',
  'CREATE INDEX IF NOT EXISTS idx_hosteleria_vehiculos_reserva ON hosteleria_vehiculos(reserva_id);',
  'CREATE INDEX IF NOT EXISTS idx_hosteleria_sesiones_abierta ON hosteleria_sesiones(cerrada_en);',
  'CREATE UNIQUE INDEX IF NOT EXISTS idx_hosteleria_sesiones_unica_abierta ON hosteleria_sesiones(cerrada_en) WHERE cerrada_en IS NULL;',
  'CREATE INDEX IF NOT EXISTS idx_hosteleria_turno_participantes_sesion ON hosteleria_turno_participantes(sesion_id);',
  'CREATE INDEX IF NOT EXISTS idx_hosteleria_cierres_sesion ON hosteleria_cierres(sesion_id);',
  'CREATE INDEX IF NOT EXISTS idx_hosteleria_pagos_sesion ON hosteleria_pagos(sesion_id);',
  'CREATE INDEX IF NOT EXISTS idx_hosteleria_pagos_usuario ON hosteleria_pagos(usuario_id);',
  // -------------------------------------------------------------------
  // Usuarios locales de recepción (para login sin Postgres en modo pruebas)
  // -------------------------------------------------------------------
  '''
  CREATE TABLE IF NOT EXISTS hosteleria_usuarios (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      nombre TEXT NOT NULL,
      pin_hash TEXT,
      es_admin INTEGER DEFAULT 0,
      activo INTEGER DEFAULT 1,
      creado_en TEXT
  );
  ''',
  // -------------------------------------------------------------------
  // Datos de ejemplo (descomentar para poblar la base de pruebas)
  // -------------------------------------------------------------------
  /*
  INSERT INTO tipos_habitacion (nombre, capacidad) VALUES
      ('Standard', 2),
      ('Doble', 2),
      ('Suite', 4),
      ('Familiar', 6);

  INSERT INTO habitaciones (numero, piso, tipo, tipo_id, activo, estado)
      VALUES
      ('101', '1', 'Standard', 1, 1, 'libre'),
      ('102', '1', 'Doble', 2, 1, 'libre'),
      ('103', '1', 'Suite', 3, 1, 'libre'),
      ('201', '2', 'Standard', 1, 1, 'libre'),
      ('202', '2', 'Doble', 2, 1, 'libre'),
      ('203', '2', 'Suite', 3, 1, 'aseo');

  INSERT INTO hosteleria_huespedes (nombre, apellido, tipo_documento, numero_documento, telefono, correo)
      VALUES
      ('Juan', 'Pérez', 'cedula', 'V-12345678', '0412-1234567', 'juan@example.com'),
      ('María', 'González', 'cedula', 'V-87654321', '0424-9876543', 'maria@example.com');

  INSERT INTO hosteleria_reservas (habitacion_id, huesped_id, fecha_inicio, fecha_fin, estado, notas)
      VALUES
      (1, 1, '2026-11-20', '2026-11-22', 'reservada', 'Llegada temprana'),
      (2, 2, '2026-11-21', '2026-11-23', 'ocupada', 'Check-in realizado');

  INSERT INTO hosteleria_reserva_personas (reserva_id, huesped_id, rol)
      VALUES
      (1, 1, 'titular'),
      (2, 2, 'titular');

  INSERT INTO hosteleria_vehiculos (reserva_id, placa, modelo)
      VALUES
      (1, 'ABC-1234', 'Toyota Corolla'),
      (2, 'XYZ-5678', 'Chevrolet Aveo');

  INSERT INTO hosteleria_usuarios (nombre, pin_hash, es_admin, activo)
      VALUES
      ('Recepcionista', '5e884898da28047151d0e56f8dc6292773603d0d6aabbdd62a11ef721d1542d8', 1, 1);
  */
];
