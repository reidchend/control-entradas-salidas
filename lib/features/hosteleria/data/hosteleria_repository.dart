import '../../../core/models/hosteleria_models.dart';
import '../../../core/models/pos_models.dart';
import 'cuenta_models.dart';
import 'grupo_models.dart';
import 'hostel_cuentas_repository.dart';
import 'hostel_db_backend.dart';
import 'metodo_pago_models.dart';

/// Repositorio del módulo Hostelería.
///
/// Lee habitaciones de `habitaciones` (las del POS) y gestiona las tablas
/// propias: `hosteleria_huespedes`, `hosteleria_reservas`,
/// `hosteleria_reserva_personas` y `hosteleria_vehiculos`.
///
/// Trabaja sobre un [HostelDbBackend] que puede ser PostgreSQL (producción)
/// o SQLite (pruebas locales sin tocar la BD real).
class HosteleriaRepository {
  HosteleriaRepository(this._db) : cuentas = HostelCuentasRepository(_db);

  final HostelDbBackend _db;

  /// Operaciones de cuentas (deudas y saldos a favor) del mismo backend.
  final HostelCuentasRepository cuentas;

  // -------------------------------------------------------------------
  // Habitaciones (habitaciones — compartidas con el POS)
  // -------------------------------------------------------------------

  static const String _selectHabitacion = '''
    SELECT h.id, h.numero, h.piso, h.tipo, h.tipo_id, h.activo, h.creado_en,
           h.updated_at, h.estado, h.estado_notas,
           COALESCE(t.nombre, h.tipo) AS tipo_display,
           t.capacidad AS capacidad,
            t.costo AS costo
      FROM habitaciones h
      LEFT JOIN tipos_habitacion t ON t.id = h.tipo_id
  ''';

  Future<List<Habitacion>> getHabitaciones({bool soloActivas = false}) async {
    final rows = await _db.executeSql(
      '$_selectHabitacion${soloActivas ? ' WHERE h.activo = 1' : ''} '
      'ORDER BY h.numero',
    );
    return rows.map(Habitacion.fromMap).toList();
  }

  Future<Habitacion?> getHabitacionById(int habitacionId) async {
    final rows = await _db.executeSql(
      '$_selectHabitacion WHERE h.id = \$1 LIMIT 1',
      params: [habitacionId],
    );
    return rows.isEmpty ? null : Habitacion.fromMap(rows.first);
  }

  /// Catálogo de tipos con capacidad y costo configurado.
  Future<List<TipoHabitacion>> getTiposHabitacion() async {
    final rows = await _db.executeSql(
      'SELECT id, nombre, capacidad, COALESCE(costo, 0) AS costo, '
      'COALESCE(activo, 1) AS activo, creado_en, updated_at '
      'FROM tipos_habitacion ORDER BY nombre',
    );
    return rows.map(TipoHabitacion.fromMap).toList();
  }

  /// Costo vigente de una habitación, para mostrarlo en el paso de pago.
  Future<double> costoPorHabitacion(int habitacionId) async {
    final rows = await _db.executeSql(
      'SELECT COALESCE(t.costo, 0) AS costo FROM habitaciones h '
      'LEFT JOIN tipos_habitacion t ON t.id = h.tipo_id '
      'WHERE h.id = \$1 LIMIT 1',
      params: [habitacionId],
    );
    if (rows.isEmpty) return 0;
    return (rows.first['costo'] as num?)?.toDouble() ?? 0;
  }

  /// Asigna el costo que se cargará en el check-in de ese tipo.
  Future<void> actualizarCostoTipo(int id, double costo) async {
    if (costo < 0) {
      throw ArgumentError.value(costo, 'costo', 'No puede ser negativo');
    }
    await _db.updateById('tipos_habitacion', id, {'costo': costo});
  }

  /// Cambia el estado operativo de la habitación (libre/aseo/mantenimiento).
  Future<void> setEstadoHabitacion(
    int habitacionId,
    String estado, {
    String? notas,
  }) async {
    await _db.updateById('habitaciones', habitacionId, {
      'estado': estado,
      'estado_notas': _limpiar(notas),
      'estado_actualizado_en': DateTime.now().toIso8601String(),
    });
  }

  /// Marca la habitación como limpia y disponible.
  Future<void> marcarLimpia(int habitacionId) =>
      setEstadoHabitacion(habitacionId, EstadoHabitacion.libre);

  /// Envía la habitación a aseo (limpieza pendiente).
  Future<void> enviarAAseo(int habitacionId, {String? notas}) =>
      setEstadoHabitacion(habitacionId, EstadoHabitacion.aseo, notas: notas);

  /// Pone la habitación en mantenimiento (no vendible).
  Future<void> ponerEnMantenimiento(int habitacionId, {String? notas}) =>
      setEstadoHabitacion(habitacionId, EstadoHabitacion.mantenimiento,
          notas: notas);

  // -------------------------------------------------------------------
  // Huéspedes
  // -------------------------------------------------------------------

  Future<HostelHuesped> saveHuesped({
    int? id,
    required String nombre,
    String? apellido,
    String? tipoDocumento,
    String? numeroDocumento,
    DateTime? fechaNacimiento,
    String? estadoCivil,
    String? nacionalidad,
    String? profesion,
    String? procedencia,
    String? destino,
    String? telefono,
    String? correo,
    String? notas,
  }) async {
    final numDoc = _limpiar(numeroDocumento);
    final esCedula = tipoDocumento == DocumentoTipo.cedula;
    final data = {
      if (id != null && id > 0) 'id': id,
      'nombre': nombre.trim(),
      'apellido': _limpiar(apellido),
      'tipo_documento': _limpiar(tipoDocumento),
      'numero_documento': numDoc,
      'fecha_nacimiento': _fechaSql(fechaNacimiento),
      'estado_civil': _limpiar(estadoCivil),
      'nacionalidad': _limpiar(nacionalidad),
      'profesion': _limpiar(profesion),
      'procedencia': _limpiar(procedencia),
      'destino': _limpiar(destino),
      'telefono': _limpiar(telefono),
      'correo': _limpiar(correo),
      'notas': _limpiar(notas),
      if (esCedula) 'cedula': numDoc,
    };
    if (id != null && id > 0) {
      await _db.updateById('hosteleria_huespedes', id, data);
      return (await getHuespedById(id))!;
    }
    final newId = await _db.insert('hosteleria_huespedes', data);
    return (await getHuespedById(newId))!;
  }

  Future<HostelHuesped?> getHuespedById(int id) async {
    final row = await _db.fetchById('hosteleria_huespedes', id);
    return row == null ? null : HostelHuesped.fromMap(row);
  }

  Future<List<HostelHuesped>> buscarHuespedes({String? q}) async {
    final rows = await _db.fetchAll(
      'hosteleria_huespedes',
      orderBy: 'nombre',
      search: q,
      searchColumn: 'nombre',
    );
    return rows.map(HostelHuesped.fromMap).toList();
  }

  /// Busca un huésped por número de documento (cedula o numero_documento).
  Future<HostelHuesped?> buscarHuespedPorDocumento(String documento) async {
    final doc = documento.trim();
    if (doc.isEmpty) return null;
    final rows = await _db.executeSql(
      'SELECT * FROM hosteleria_huespedes '
      'WHERE numero_documento = \$1 OR cedula = \$1 '
      'LIMIT 1',
      params: [doc],
    );
    if (rows.isEmpty) return null;
    return HostelHuesped.fromMap(rows.first);
  }

  // -------------------------------------------------------------------
  // Reservas / estancias
  // -------------------------------------------------------------------

  static const String _personasAlojadasSubquery =
      '(SELECT COUNT(*) FROM hosteleria_reserva_personas p '
      'WHERE p.reserva_id = r.id) AS personas_alojadas';

  /// Reservas JOIN huésped + habitación para mostrar nombres en tarjetas.
  Future<List<HostelReserva>> getReservas({String? estado}) async {
    final params = <dynamic>[];
    var where = '';
    if (estado != null) {
      where = ' WHERE r.estado = \$1';
      params.add(estado);
    }
    final rows = await _db.executeSql(
      'SELECT r.*, h.nombre AS huesped_nombre, hab.numero AS habitacion_numero, '
      'g.nombre AS grupo_nombre, g.color AS grupo_color, '
      '$_personasAlojadasSubquery '
      'FROM hosteleria_reservas r '
      'JOIN hosteleria_huespedes h ON h.id = r.huesped_id '
      'JOIN habitaciones hab ON hab.id = r.habitacion_id '
      'LEFT JOIN hosteleria_grupos g ON g.id = r.grupo_id'
      '$where '
      'ORDER BY r.fecha_inicio DESC',
      params: params,
    );
    return rows.map(HostelReserva.fromMap).toList();
  }

  /// Reservas no canceladas que solapan un rango de fechas (vistas semana/mes).
  /// Incluye finalizadas para mostrar el historial de ocupación.
  Future<List<HostelReserva>> getReservasEnRango(
    DateTime desde,
    DateTime hasta,
  ) async {
    final rows = await _db.executeSql(
      'SELECT r.*, h.nombre AS huesped_nombre, hab.numero AS habitacion_numero, '
      'g.nombre AS grupo_nombre, g.color AS grupo_color, '
      '$_personasAlojadasSubquery '
      'FROM hosteleria_reservas r '
      'JOIN hosteleria_huespedes h ON h.id = r.huesped_id '
      'JOIN habitaciones hab ON hab.id = r.habitacion_id '
      'LEFT JOIN hosteleria_grupos g ON g.id = r.grupo_id '
      'WHERE r.estado <> \'cancelada\' '
      'AND r.fecha_inicio <= \$1 AND r.fecha_fin >= \$2 '
      'ORDER BY r.fecha_inicio',
      params: [_fechaSql(hasta), _fechaSql(desde)],
    );
    return rows.map(HostelReserva.fromMap).toList();
  }

  /// Reserva activa (no cancelada/finalizada) de una habitación, si existe.
  Future<HostelReserva?> getReservaActivaDeHabitacion(int habitacionId) async {
    final rows = await _db.executeSql(
      'SELECT r.*, h.nombre AS huesped_nombre, hab.numero AS habitacion_numero, '
      '$_personasAlojadasSubquery '
      'FROM hosteleria_reservas r '
      'JOIN hosteleria_huespedes h ON h.id = r.huesped_id '
      'JOIN habitaciones hab ON hab.id = r.habitacion_id '
      'WHERE r.habitacion_id = \$1 '
      'AND r.estado IN (\'reservada\', \'ocupada\') '
      'ORDER BY r.fecha_inicio DESC LIMIT 1',
      params: [habitacionId],
    );
    if (rows.isEmpty) return null;
    return HostelReserva.fromMap(rows.first);
  }

  // -------------------------------------------------------------------
  // Grupos de habitaciones (empresas / eventos)
  // -------------------------------------------------------------------

  /// Grupos activos, ordenados por nombre.
  Future<List<HostelGrupo>> getGrupos({bool soloActivos = true}) async {
    final rows = await _db.executeSql(
      'SELECT * FROM hosteleria_grupos'
      '${soloActivos ? ' WHERE activo = 1' : ''} '
      'ORDER BY nombre',
    );
    return rows.map(HostelGrupo.fromMap).toList();
  }

  Future<HostelGrupo?> getGrupo(int id) async {
    final row = await _db.fetchById('hosteleria_grupos', id);
    return row == null ? null : HostelGrupo.fromMap(row);
  }

  /// Crea un grupo con un nombre visible (normalmente el nombre de la empresa).
  Future<HostelGrupo> crearGrupo({
    required String nombre,
    String? notas,
    int? liderHuespedId,
    String? color,
  }) async {
    final limpio = nombre.trim();
    if (limpio.isEmpty) {
      throw ArgumentError.value(nombre, 'nombre', 'No puede estar vacío');
    }
    final ahora = DateTime.now().toIso8601String();
    final id = await _db.insert('hosteleria_grupos', {
      'nombre': limpio,
      'notas': _limpiar(notas),
      'activo': 1,
      'lider_huesped_id': liderHuespedId,
      'color': color ?? '#4CAF50',
      'creado_en': ahora,
      'updated_at': ahora,
    });
    return (await getGrupo(id))!;
  }

  Future<void> actualizarGrupo(
    int id, {
    String? nombre,
    String? notas,
    bool? activo,
    String? color,
  }) async {
    final cambios = <String, dynamic>{
      'updated_at': DateTime.now().toIso8601String(),
    };
    if (nombre != null) {
      final limpio = nombre.trim();
      if (limpio.isEmpty) {
        throw ArgumentError.value(nombre, 'nombre', 'No puede estar vacío');
      }
      cambios['nombre'] = limpio;
    }
    if (notas != null) cambios['notas'] = _limpiar(notas);
    if (activo != null) cambios['activo'] = activo ? 1 : 0;
    if (color != null) cambios['color'] = color;
    await _db.updateById('hosteleria_grupos', id, cambios);
  }

  /// Archiva el grupo sin borrar sus estancias: las deja sin grupo para que
  /// sigan visibles y cobrables de forma individual.
  Future<void> archivarGrupo(int id) async {
    await _db.transaction((tx) async {
      await tx.executeCommand(
        'UPDATE hosteleria_reservas SET grupo_id = NULL WHERE grupo_id = \$1',
        params: [id],
      );
      await tx.updateById('hosteleria_grupos', id, {
        'activo': 0,
        'updated_at': DateTime.now().toIso8601String(),
      });
    });
  }

  /// Asocia una reserva a un grupo (o la quita con `grupoId` nulo).
  Future<void> asignarReservaAGrupo({
    required int reservaId,
    int? grupoId,
  }) async {
    if (grupoId != null) {
      final grupo = await getGrupo(grupoId);
      if (grupo == null || !grupo.activo) {
        throw Exception('El grupo destino no existe o está archivado.');
      }
    }
    await _db.updateById('hosteleria_reservas', reservaId, {
      'grupo_id': grupoId,
      'updated_at': DateTime.now().toIso8601String(),
    });
  }

  /// Cambia el líder del grupo. [huespedId] debe ser el titular de una de sus
  /// estancias; `null` deja el grupo sin líder asignado.
  Future<void> asignarLiderGrupo({
    required int grupoId,
    required int? huespedId,
  }) async {
    if (huespedId != null) {
      final reservas = await getReservasDeGrupo(grupoId);
      if (!reservas.any((r) => r.huespedId == huespedId)) {
        throw Exception(
          'El líder debe ser el titular de una habitación del grupo.',
        );
      }
    }
    await _db.updateById('hosteleria_grupos', grupoId, {
      'lider_huesped_id': huespedId,
      'updated_at': DateTime.now().toIso8601String(),
    });
  }

  /// Estancias activas (reservadas u ocupadas) que pertenecen a un grupo.
  Future<List<HostelReserva>> getReservasDeGrupo(int grupoId) async {
    final rows = await _db.executeSql(
      'SELECT r.*, h.nombre AS huesped_nombre, hab.numero AS habitacion_numero, '
      '$_personasAlojadasSubquery '
      'FROM hosteleria_reservas r '
      'JOIN hosteleria_huespedes h ON h.id = r.huesped_id '
      'JOIN habitaciones hab ON hab.id = r.habitacion_id '
      "WHERE r.grupo_id = \$1 AND r.estado IN ('reservada', 'ocupada') "
      'ORDER BY hab.numero',
      params: [grupoId],
    );
    return rows.map(HostelReserva.fromMap).toList();
  }

  /// Deuda pendiente por reserva, limitada a los grupos activos.
  Future<Map<int, double>> _deudaPorReservaDeGrupos() async {
    final rows = await _db.executeSql(
      'SELECT r.id AS reserva_id, '
      'COALESCE(SUM(CASE WHEN c.tipo = \'deuda\' AND c.estado = \'pendiente\' '
      'THEN COALESCE(c.monto_pendiente, c.monto) ELSE 0 END), 0) AS total '
      'FROM hosteleria_reservas r '
      'LEFT JOIN hosteleria_cuentas c ON c.reserva_id = r.id '
      'WHERE r.grupo_id IS NOT NULL '
      "AND r.estado IN ('reservada', 'ocupada') "
      'GROUP BY r.id',
    );
    return {
      for (final r in rows)
        r['reserva_id'] as int: ((r['total'] as num?)?.toDouble() ?? 0),
    };
  }

  /// Grupos con sus habitaciones y el total pendiente.
  Future<List<GrupoResumen>> getGruposResumen() async {
    final grupos = await getGrupos();
    if (grupos.isEmpty) return const [];
    final reservas = await _db.executeSql(
      'SELECT r.*, h.nombre AS huesped_nombre, hab.numero AS habitacion_numero, '
      '$_personasAlojadasSubquery '
      'FROM hosteleria_reservas r '
      'JOIN hosteleria_huespedes h ON h.id = r.huesped_id '
      'JOIN habitaciones hab ON hab.id = r.habitacion_id '
      'WHERE r.grupo_id IS NOT NULL '
      "AND r.estado IN ('reservada', 'ocupada') "
      'ORDER BY hab.numero',
    );
    final deudas = await _deudaPorReservaDeGrupos();
    final porGrupo = <int, List<GrupoEstancia>>{};
    for (final fila in reservas) {
      final reserva = HostelReserva.fromMap(fila);
      final grupoId = reserva.grupoId;
      if (grupoId == null) continue;
      (porGrupo[grupoId] ??= <GrupoEstancia>[]).add(
        GrupoEstancia(
          reserva: reserva,
          deuda: deudas[reserva.id] ?? 0,
        ),
      );
    }
    return [
      for (final grupo in grupos)
        GrupoResumen(
          grupo: grupo,
          estancias: porGrupo[grupo.id] ?? const [],
        ),
    ];
  }

  Future<GrupoResumen?> getGrupoResumen(int grupoId) async {
    final grupo = await getGrupo(grupoId);
    if (grupo == null) return null;
    final reservas = await getReservasDeGrupo(grupoId);
    final deudas = await _deudaPorReservaDeGrupos();
    return GrupoResumen(
      grupo: grupo,
      estancias: [
        for (final r in reservas)
          GrupoEstancia(reserva: r, deuda: deudas[r.id] ?? 0),
      ],
    );
  }

  /// Crea una estancia con titular + acompañantes + vehículos.
  ///
  /// Si [ocupar] es `true` (check-in directo) la reserva nace en estado
  /// `ocupada` con [horaEntrada] = ahora; si no, queda `reservada`.
  /// [capacidadMax] limita el total de personas (titular + acompañantes).
  Future<HostelReserva> crearEstancia({
    required int habitacionId,
    required DateTime fechaIngreso,
    required DateTime fechaSalida,
    required HostelHuesped titular,
    List<HostelHuesped> acompanantes = const [],
    List<HostelVehiculoInput> vehiculos = const [],
    required int capacidadMax,
    bool ocupar = false,
    ModalidadEstancia modalidad = ModalidadEstancia.noche,
    int? bloqueHoras,
    int noches = 1,
    String? notas,
    PagoCheckin? pago,
    int? grupoId,
  }) async {
    _validarCapacidad(1 + acompanantes.length, capacidadMax);
    final ahora = DateTime.now();
    final esHoras = modalidad == ModalidadEstancia.horas;
    final horas = (bloqueHoras == null || bloqueHoras < 1) ? 3 : bloqueHoras;
    final newId = await _db.transaction((tx) async {
      final reservaId = await tx.insert('hosteleria_reservas', {
        'habitacion_id': habitacionId,
        'huesped_id': titular.id,
        'fecha_inicio': _fechaSql(fechaIngreso),
        'fecha_fin': _fechaSql(fechaSalida),
        'estado': ocupar ? 'ocupada' : 'reservada',
        'hora_entrada': ocupar ? ahora.toIso8601String() : null,
        'modalidad': modalidad.toDb(),
        'bloque_horas': esHoras ? horas : null,
        'hora_limite': (ocupar && esHoras)
            ? ahora.add(Duration(hours: horas)).toIso8601String()
            : null,
        'grupo_id': grupoId,
        'notas': _limpiar(notas),
      });
      await _insertPersonas(tx, reservaId, titular, acompanantes);
      await _insertVehiculos(tx, reservaId, vehiculos);
      if (grupoId != null) {
        // El primer huésped del grupo queda como líder si aún no hay uno.
        await tx.executeCommand(
          'UPDATE hosteleria_grupos SET lider_huesped_id = \$1, '
          'updated_at = \$2 WHERE id = \$3 AND lider_huesped_id IS NULL',
          params: [titular.id, ahora.toIso8601String(), grupoId],
        );
      }
      if (ocupar) {
        // Deuda del tipo + pago opcional del paso 2, en la misma transacción.
        // Sin pago queda como "Pendiente por cancelar" y pinta la tarjeta.
        await cuentas.registrarCobroCheckIn(
          tx: tx,
          reservaId: reservaId,
          huespedId: titular.id,
          habitacionId: habitacionId,
          modalidad: modalidad,
          bloqueHoras: esHoras ? horas : null,
          noches: noches,
          pago: pago,
        );
      }
      return reservaId;
    });
    return (await _getReservaById(newId))!;
  }

  /// Completa el check-in de una reserva existente: actualiza el titular,
  /// agrega acompañantes/vehículos y pasa la reserva a `ocupada` con la hora
  /// de entrada actual.
  Future<HostelReserva> realizarCheckInCompleto({
    required int reservaId,
    required HostelHuesped titular,
    List<HostelHuesped> acompanantes = const [],
    List<HostelVehiculoInput> vehiculos = const [],
    required int capacidadMax,
    ModalidadEstancia modalidad = ModalidadEstancia.noche,
    int? bloqueHoras,
    int noches = 1,
    String? notas,
    PagoCheckin? pago,
    int? grupoId,
  }) async {
    _validarCapacidad(1 + acompanantes.length, capacidadMax);
    final reservaActual = await _getReservaById(reservaId);
    if (reservaActual == null) {
      throw Exception('No existe la reserva $reservaId');
    }
    final ahora = DateTime.now();
    final esHoras = modalidad == ModalidadEstancia.horas;
    final horas = (bloqueHoras == null || bloqueHoras < 1) ? 3 : bloqueHoras;
    await _db.transaction((tx) async {
      await tx.updateById('hosteleria_reservas', reservaId, {
        'huesped_id': titular.id,
        'estado': 'ocupada',
        'hora_entrada': ahora.toIso8601String(),
        'modalidad': modalidad.toDb(),
        'bloque_horas': esHoras ? horas : null,
        'hora_limite': esHoras
            ? ahora.add(Duration(hours: horas)).toIso8601String()
            : null,
        // El diálogo precarga el grupo actual, por lo que enviar null lo quita.
        'grupo_id': grupoId,
        // Solo se escribe si el check-in trajo una observación; si no, se
        // conserva la que ya tenía la reserva (o queda null).
        if (notas != null) 'notas': _limpiar(notas),
      });
      await tx.executeCommand(
        'DELETE FROM hosteleria_reserva_personas WHERE reserva_id = \$1',
        params: [reservaId],
      );
      await tx.executeCommand(
        'DELETE FROM hosteleria_vehiculos WHERE reserva_id = \$1',
        params: [reservaId],
      );
      await _insertPersonas(tx, reservaId, titular, acompanantes);
      await _insertVehiculos(tx, reservaId, vehiculos);
      if (grupoId != null) {
        // El primer huésped del grupo queda como líder si aún no hay uno.
        await tx.executeCommand(
          'UPDATE hosteleria_grupos SET lider_huesped_id = \$1, '
          'updated_at = \$2 WHERE id = \$3 AND lider_huesped_id IS NULL',
          params: [titular.id, ahora.toIso8601String(), grupoId],
        );
      }
      await cuentas.registrarCobroCheckIn(
        tx: tx,
        reservaId: reservaId,
        huespedId: titular.id,
        habitacionId: reservaActual.habitacionId,
        modalidad: modalidad,
        bloqueHoras: esHoras ? horas : null,
        noches: noches,
        pago: pago,
      );
    });
    return (await _getReservaById(reservaId))!;
  }

  Future<void> actualizarEstado(
      int reservaId, HostelReservaEstado estado) async {
    await _db.updateById('hosteleria_reservas', reservaId, {
      'estado': estado.toDb(),
    });
  }

  /// Guarda/actualiza la observación de una estancia durante la ocupación.
  ///
  /// En el check-in la observación se registra en el huésped; este método
  /// permite agregarla después desde el modal de habitación ocupada sin
  /// cerrar la estancia ni tocar los datos del cliente.
  Future<void> actualizarNotasReserva(int reservaId, String? notas) async {
    await _db.updateById('hosteleria_reservas', reservaId, {
      'notas': _limpiar(notas),
      'updated_at': DateTime.now().toIso8601String(),
    });
  }

  Future<void> cancelarReserva(int reservaId) =>
      actualizarEstado(reservaId, HostelReservaEstado.cancelada);

  /// Cambia una reserva/estancia a otra habitación.
  ///
  /// Valida que el destino exista, esté activo y que no tenga otra reserva
  /// activa que se solape con las mismas fechas.
  Future<void> moverReserva({
    required int reservaId,
    required int nuevaHabitacionId,
  }) async {
    await _db.transaction((tx) async {
      final reservas = await tx.executeSql(
        'SELECT habitacion_id, fecha_inicio, fecha_fin, estado '
        'FROM hosteleria_reservas WHERE id = \$1 LIMIT 1',
        params: [reservaId],
      );
      if (reservas.isEmpty) {
        throw Exception('No existe la reserva.');
      }
      final reserva = reservas.first;
      if (reserva['habitacion_id'] == nuevaHabitacionId) return;
      final estado = reserva['estado'] as String? ?? '';
      if (estado == 'cancelada' || estado == 'finalizada') {
        throw Exception('La estancia ya está cerrada.');
      }

      final habitaciones = await tx.executeSql(
        'SELECT activo FROM habitaciones WHERE id = \$1 LIMIT 1',
        params: [nuevaHabitacionId],
      );
      if (habitaciones.isEmpty) {
        throw Exception('La habitación destino no existe.');
      }
      if ((habitaciones.first['activo'] as int?) == 0) {
        throw Exception('La habitación destino está inactiva.');
      }

      final inicio = reserva['fecha_inicio'] as String?;
      final fin = reserva['fecha_fin'] as String?;
      if (inicio != null && fin != null) {
        final choques = await tx.executeSql(
          "SELECT id FROM hosteleria_reservas "
          "WHERE habitacion_id = \$1 AND id <> \$2 "
          "AND estado IN ('reservada', 'ocupada') "
          "AND NOT (fecha_fin < \$3 OR fecha_inicio > \$4) "
          'LIMIT 1',
          params: [nuevaHabitacionId, reservaId, inicio, fin],
        );
        if (choques.isNotEmpty) {
          throw Exception(
              'La habitación destino ya está reservada en esas fechas.');
        }
      }

      await tx.updateById('hosteleria_reservas', reservaId, {
        'habitacion_id': nuevaHabitacionId,
        'updated_at': DateTime.now().toIso8601String(),
      });
    });
  }

  Future<void> realizarCheckIn(int reservaId, {PagoCheckin? pago}) async {
    final reserva = await _getReservaById(reservaId);
    if (reserva == null) throw Exception('No existe la reserva $reservaId');
    await _db.transaction((tx) async {
      await tx.updateById('hosteleria_reservas', reservaId, {
        'estado': 'ocupada',
        'hora_entrada': DateTime.now().toIso8601String(),
      });
      await cuentas.registrarCobroCheckIn(
        tx: tx,
        reservaId: reservaId,
        huespedId: reserva.huespedId,
        habitacionId: reserva.habitacionId,
        modalidad: reserva.modalidad,
        bloqueHoras: reserva.bloqueHoras,
        pago: pago,
      );
    });
  }

  /// Renueva/extiende una estancia ocupada por noches.
  /// Suma noches a `fecha_fin`, genera el cargo correspondiente y opcionalmente
  /// lo cobra al momento. Retorna la reserva, el id del cargo creado y la
  /// salida anterior para permitir reversión si el cobro no se concreta.
  Future<({HostelReserva reserva, int? cuentaId, DateTime fechaSalidaAnterior})>
      renovarEstancia({
    required int reservaId,
    required int noches,
    PagoCheckin? pago,
  }) async {
    if (noches < 1) {
      throw ArgumentError.value(noches, 'noches', 'Debe ser al menos 1');
    }
    final reserva = await _getReservaById(reservaId);
    if (reserva == null) throw Exception('No existe la reserva $reservaId');
    if (reserva.modalidad != ModalidadEstancia.noche) {
      throw Exception('Solo se puede renovar estancias por noche');
    }

    final ahora = DateTime.now();
    final fechaSalidaAnterior = DateTime(
      reserva.fechaSalida.year,
      reserva.fechaSalida.month,
      reserva.fechaSalida.day,
    );
    final nuevaSalida = fechaSalidaAnterior.add(Duration(days: noches));
    int? cuentaId;

    await _db.transaction((tx) async {
      await tx.updateById('hosteleria_reservas', reservaId, {
        'fecha_fin': _fechaSql(nuevaSalida),
        'updated_at': ahora.toIso8601String(),
      });

      final filas = await tx.executeSql(
        'SELECT h.numero, COALESCE(t.costo, 0) AS costo FROM habitaciones h '
        'LEFT JOIN tipos_habitacion t ON t.id = h.tipo_id '
        'WHERE h.id = \$1 LIMIT 1',
        params: [reserva.habitacionId],
      );
      final costoUnitario = filas.isEmpty
          ? 0.0
          : (filas.first['costo'] as num?)?.toDouble() ?? 0.0;
      final numero = filas.isEmpty ? '' : filas.first['numero'];
      final costo = costoUnitario * noches;
      final detalleNoches = noches > 1 ? '$noches noches' : '1 noche';
      final descripcion =
          'Renovación Habitación $numero · $detalleNoches · ${_fechaSql(ahora)}';
      final descPago = '$descripcion · Pendiente por cancelar';

      if (costo > 0) {
        cuentaId = await tx.insert('hosteleria_cuentas', {
          'huesped_id': reserva.huespedId,
          'reserva_id': reservaId,
          'tipo': CuentaTipo.deuda,
          'descripcion': pago == null ? descPago : descripcion,
          'monto': costo,
          'monto_original': costo,
          'monto_pendiente': costo,
          'estado': CuentaEstado.pendiente,
          'creado_en': ahora.toIso8601String(),
        });
      }

      final cobro = pago;
      final idCuenta = cuentaId;
      if (idCuenta != null &&
          cobro != null &&
          (cobro.montoRecibido > 0 || cobro.usarSaldoFavor)) {
        await cuentas.registrarPago(
          txExistente: tx,
          pago: cobro,
          cuentaIds: [idCuenta],
          huespedId: reserva.huespedId,
          reservaId: reservaId,
        );
      }
    });

    return (
      reserva: (await _getReservaById(reservaId))!,
      cuentaId: cuentaId,
      fechaSalidaAnterior: fechaSalidaAnterior,
    );
  }

  /// Revierte una renovación cuando el cobro no se concretó. Solo elimina el
  /// cargo si sigue pendiente y sin aplicaciones de pago.
  Future<void> revertirRenovacion({
    required int reservaId,
    required DateTime fechaSalidaAnterior,
    int? cuentaId,
  }) async {
    await _db.transaction((tx) async {
      await tx.updateById('hosteleria_reservas', reservaId, {
        'fecha_fin': _fechaSql(fechaSalidaAnterior),
        'updated_at': DateTime.now().toIso8601String(),
      });
      if (cuentaId == null) return;
      final filas = await tx.executeSql(
        "SELECT id, estado, monto_pendiente FROM hosteleria_cuentas "
        "WHERE id = \$1 AND tipo = 'deuda' LIMIT 1",
        params: [cuentaId],
      );
      if (filas.isEmpty) return;
      final f = filas.first;
      final estado = f['estado'] as String? ?? '';
      final pendiente = (f['monto_pendiente'] as num?)?.toDouble() ?? 0;
      final apps = await tx.executeSql(
        'SELECT id FROM hosteleria_pago_aplicaciones WHERE cuenta_id = \$1 LIMIT 1',
        params: [cuentaId],
      );
      if (estado == CuentaEstado.pendiente &&
          pendiente > 0.005 &&
          apps.isEmpty) {
        await tx.deleteById('hosteleria_cuentas', cuentaId);
      }
    });
  }

  /// Check-out: finaliza la reserva y deja la habitación en `aseo`.
  Future<void> realizarCheckOut(int reservaId, {int? habitacionId}) async {
    var habId = habitacionId;
    habId ??= (await _getReservaById(reservaId))?.habitacionId;
    final ahora = DateTime.now();
    await _db.transaction((tx) async {
      await tx.updateById('hosteleria_reservas', reservaId, {
        'estado': 'finalizada',
        'hora_salida': ahora.toIso8601String(),
      });
      if (habId != null) {
        await tx.updateById('habitaciones', habId, {
          'estado': EstadoHabitacion.aseo,
          'estado_notas': null,
          'estado_actualizado_en': ahora.toIso8601String(),
        });
      }
    });
  }

  Future<void> eliminarReserva(int reservaId) async {
    await _db.deleteById('hosteleria_reservas', reservaId);
  }

  Future<List<HostelPersona>> getPersonasDeReserva(int reservaId) async {
    final rows = await _db.executeSql(
      'SELECT p.id AS persona_id, p.reserva_id, p.huesped_id, p.rol, h.* '
      'FROM hosteleria_reserva_personas p '
      'JOIN hosteleria_huespedes h ON h.id = p.huesped_id '
      'WHERE p.reserva_id = \$1 '
      "ORDER BY CASE p.rol WHEN 'titular' THEN 0 ELSE 1 END, h.nombre",
      params: [reservaId],
    );
    return [
      for (final r in rows)
        HostelPersona(
          id: r['persona_id'] as int,
          reservaId: r['reserva_id'] as int,
          huespedId: r['huesped_id'] as int,
          rol: r['rol'] as String,
          huesped: HostelHuesped.fromMap(r),
        ),
    ];
  }

  Future<List<HostelVehiculo>> getVehiculosDeReserva(int reservaId) async {
    final rows = await _db.executeSql(
      'SELECT * FROM hosteleria_vehiculos WHERE reserva_id = \$1 '
      'ORDER BY id',
      params: [reservaId],
    );
    return rows.map(HostelVehiculo.fromMap).toList();
  }

  /// Agrega un acompañante a una estancia ya creada (llega después).
  ///
  /// Valida la capacidad de la habitación contando titular + acompañantes.
  Future<void> agregarAcompananteAReserva({
    required int reservaId,
    required HostelHuesped acompanante,
    required int capacidadMax,
  }) async {
    final personas = await getPersonasDeReserva(reservaId);
    _validarCapacidad(personas.length + 1, capacidadMax);
    if (personas.any((p) => p.huespedId == acompanante.id)) {
      throw Exception('Ese acompañante ya está registrado en la estancia.');
    }
    await _db.insert('hosteleria_reserva_personas', {
      'reserva_id': reservaId,
      'huesped_id': acompanante.id,
      'rol': 'acompanante',
    });
  }

  /// Agrega un vehículo a una estancia ya creada (llega después).
  Future<void> agregarVehiculoAReserva({
    required int reservaId,
    required HostelVehiculoInput vehiculo,
  }) async {
    if (vehiculo.placa.trim().isEmpty) {
      throw Exception('Ingrese la placa del vehículo.');
    }
    await _insertVehiculos(_db, reservaId, [vehiculo]);
  }

  Future<HostelReserva?> _getReservaById(int id) async {
    final rows = await _db.executeSql(
      'SELECT r.*, h.nombre AS huesped_nombre, hab.numero AS habitacion_numero, '
      '$_personasAlojadasSubquery '
      'FROM hosteleria_reservas r '
      'JOIN hosteleria_huespedes h ON h.id = r.huesped_id '
      'JOIN habitaciones hab ON hab.id = r.habitacion_id '
      'WHERE r.id = \$1',
      params: [id],
    );
    if (rows.isEmpty) return null;
    return HostelReserva.fromMap(rows.first);
  }

  // -------------------------------------------------------------------
  // Helpers internos
  // -------------------------------------------------------------------

  Future<void> _insertPersonas(
    HostelDbBackend tx,
    int reservaId,
    HostelHuesped titular,
    List<HostelHuesped> acompanantes,
  ) async {
    await tx.insert('hosteleria_reserva_personas', {
      'reserva_id': reservaId,
      'huesped_id': titular.id,
      'rol': 'titular',
    });
    for (final a in acompanantes) {
      await tx.insert('hosteleria_reserva_personas', {
        'reserva_id': reservaId,
        'huesped_id': a.id,
        'rol': 'acompanante',
      });
    }
  }

  Future<void> _insertVehiculos(
    HostelDbBackend tx,
    int reservaId,
    List<HostelVehiculoInput> vehiculos,
  ) async {
    for (final v in vehiculos) {
      if (v.placa.trim().isEmpty) continue;
      await tx.insert('hosteleria_vehiculos', {
        'reserva_id': reservaId,
        'placa': v.placa.trim().toUpperCase(),
        'modelo': _limpiar(v.modelo),
      });
    }
  }

  void _validarCapacidad(int personas, int capacidadMax) {
    if (capacidadMax > 0 && personas > capacidadMax) {
      throw Exception(
        'La habitación permite máximo $capacidadMax persona(s) '
        'y se intentó registrar $personas.',
      );
    }
  }

  static String? _limpiar(String? v) {
    final t = v?.trim();
    return (t == null || t.isEmpty) ? null : t;
  }

  static String? _fechaSql(DateTime? d) => d == null
      ? null
      : '${d.year.toString().padLeft(4, '0')}-'
          '${d.month.toString().padLeft(2, '0')}-'
          '${d.day.toString().padLeft(2, '0')}';
}
