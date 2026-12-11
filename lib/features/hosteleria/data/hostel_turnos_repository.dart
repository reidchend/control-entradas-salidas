import 'dart:convert';

import 'package:uuid/uuid.dart';

import '../../../core/models/pos_cierre_models.dart';
import 'hostel_db_backend.dart';
import 'hostel_turno_models.dart';
import 'metodo_pago_models.dart';

/// Turnos compartidos y cierres de caja de Hostelería.
///
/// Misma operación que el POS sobre las tablas propias:
/// - `hosteleria_sesiones`: el turno (un solo abierto a la vez).
/// - `hosteleria_turno_participantes`: quiénes entraron al turno.
/// - `hosteleria_cierres`: corte de caja guardado al cerrar.
/// - `hosteleria_pagos.sesion_id/usuario_id`: cobros agrupados por turno.
class HostelTurnosRepository {
  HostelTurnosRepository(this._db);

  final HostelDbBackend _db;

  static const Uuid _uuid = Uuid();

  /// Indica si la base ya tiene las tablas/columnas del modelo de turnos.
  ///
  /// Producción puede seguir operando sin el DDL aplicado: en ese caso la
  /// sesión funciona en modo legado (sin caja/turno) y los cobros no se
  /// etiquetan con `sesion_id`.
  Future<bool> disponible() async {
    try {
      await _db.executeSql('SELECT id FROM hosteleria_sesiones LIMIT 1');
      await _db.executeSql(
        'SELECT sesion_id, usuario_id FROM hosteleria_pagos LIMIT 1',
      );
      await _db.executeSql('SELECT id FROM hosteleria_cierres LIMIT 1');
      return true;
    } catch (_) {
      return false;
    }
  }

  // -------------------------------------------------------------------
  // Turno abierto / participantes
  // -------------------------------------------------------------------

  /// Turno abierto actual (o `null` si no hay ninguno).
  Future<HostelSesion?> getTurnoAbierto() async {
    final rows = await _db.executeSql(
      'SELECT * FROM hosteleria_sesiones '
      'WHERE cerrada_en IS NULL '
      'ORDER BY abierta_en DESC, id DESC LIMIT 1',
    );
    return rows.isEmpty ? null : HostelSesion.fromMap(rows.first);
  }

  /// Turno por id, esté abierto o cerrado.
  Future<HostelSesion?> getSesionPorId(int sesionId) async {
    final rows = await _db.executeSql(
      'SELECT * FROM hosteleria_sesiones WHERE id = \$1 LIMIT 1',
      params: [sesionId],
    );
    return rows.isEmpty ? null : HostelSesion.fromMap(rows.first);
  }

  /// Indica si el turno sigue abierto (para la revalidación de las terminales).
  Future<bool> sesionAbierta(int sesionId) async {
    final rows = await _db.executeSql(
      'SELECT id FROM hosteleria_sesiones '
      'WHERE id = \$1 AND cerrada_en IS NULL LIMIT 1',
      params: [sesionId],
    );
    return rows.isNotEmpty;
  }

  /// Turno abierto con aperturista, participantes y totales.
  Future<HostelTurnoAbierto?> getTurnoAbiertoDetalle() async {
    final sesion = await getTurnoAbierto();
    if (sesion == null) return null;
    final participantes = await getParticipantes(sesion.id);
    final resumen = await _db.executeSql(
      'SELECT COUNT(*) AS cobros, COALESCE(SUM(monto), 0) AS total '
      'FROM hosteleria_pagos WHERE sesion_id = \$1',
      params: [sesion.id],
    );
    final cobros = resumen.isEmpty
        ? 0
        : ((resumen.first['cobros'] as num?) ?? 0).toInt();
    final total = resumen.isEmpty
        ? 0.0
        : ((resumen.first['total'] as num?) ?? 0).toDouble();
    return HostelTurnoAbierto(
      sesion: sesion,
      aperturistaNombre:
          await getUsuarioNombre(sesion.usuarioId) ?? 'Desconocido',
      participantes: participantes,
      cobros: cobros,
      totalCobrado: total,
    );
  }

  /// Abre un turno con [usuarioId] como aperturista y participante.
  ///
  /// Falla si ya hay un turno abierto (también lo impide el índice único
  /// parcial de la base).
  Future<int> abrirTurno(
    int usuarioId, {
    String origen = 'pc',
    double cajaInicial = 0,
  }) async {
    final now = DateTime.now().toIso8601String();
    return _db.transaction<int>((tx) async {
      final abiertos = await tx.executeSql(
        'SELECT id FROM hosteleria_sesiones '
        'WHERE cerrada_en IS NULL LIMIT 1',
      );
      if (abiertos.isNotEmpty) {
        throw Exception(
          'Ya hay un turno abierto. Únase a él en vez de abrir uno nuevo.',
        );
      }
      final sesionId = await tx.insert('hosteleria_sesiones', {
        'usuario_id': usuarioId,
        'abierta_en': now,
        'caja_inicial': cajaInicial,
        'origen_apertura': origen,
        'sync_uuid': _uuid.v4(),
        'created_at': now,
        'updated_at': now,
      });
      await tx.insert('hosteleria_turno_participantes', {
        'sesion_id': sesionId,
        'usuario_id': usuarioId,
        'unido_en': now,
        'ultima_actividad_en': now,
        'created_at': now,
        'updated_at': now,
      });
      return sesionId;
    });
  }

  /// Une (o reincorpora) a [usuarioId] al turno. Idempotente.
  Future<void> unirseATurno(int sesionId, int usuarioId) async {
    final now = DateTime.now().toIso8601String();
    await _db.transaction((tx) async {
      final rows = await tx.executeSql(
        'SELECT id FROM hosteleria_sesiones '
        'WHERE id = \$1 AND cerrada_en IS NULL LIMIT 1',
        params: [sesionId],
      );
      if (rows.isEmpty) {
        throw Exception('El turno ya fue cerrado. Vuelva a iniciar sesión.');
      }
      await tx.executeCommand(
        'INSERT INTO hosteleria_turno_participantes '
        '(sesion_id, usuario_id, unido_en, ultima_actividad_en, salio_en, '
        'created_at, updated_at) '
        'VALUES (\$1, \$2, \$3, \$3, NULL, \$3, \$3) '
        'ON CONFLICT (sesion_id, usuario_id) DO UPDATE SET '
        'salio_en = NULL, '
        'ultima_actividad_en = EXCLUDED.ultima_actividad_en, '
        'updated_at = EXCLUDED.updated_at',
        params: [sesionId, usuarioId, now],
      );
    });
  }

  /// Marca que [usuarioId] salió del turno sin cerrarlo (Cambiar usuario).
  Future<void> salirTurno(int sesionId, int usuarioId) async {
    final now = DateTime.now().toIso8601String();
    await _db.executeCommand(
      'UPDATE hosteleria_turno_participantes '
      'SET salio_en = \$1, updated_at = \$1 '
      'WHERE sesion_id = \$2 AND usuario_id = \$3',
      params: [now, sesionId, usuarioId],
    );
  }

  /// Heartbeat liviano del participante (se llama desde el polling).
  Future<void> tocarParticipante(int sesionId, int usuarioId) async {
    final now = DateTime.now().toIso8601String();
    await _db.executeCommand(
      'UPDATE hosteleria_turno_participantes '
      'SET ultima_actividad_en = \$1, updated_at = \$1 '
      'WHERE sesion_id = \$2 AND usuario_id = \$3 AND salio_en IS NULL',
      params: [now, sesionId, usuarioId],
    );
  }

  /// Nombre del usuario. En producción está en `usuarios`; en modo pruebas
  /// (SQLite) en `hosteleria_usuarios`.
  Future<String?> getUsuarioNombre(int usuarioId) async {
    for (final tabla in const ['usuarios', 'hosteleria_usuarios']) {
      try {
        final rows = await _db.executeSql(
          'SELECT nombre FROM $tabla WHERE id = \$1 LIMIT 1',
          params: [usuarioId],
        );
        if (rows.isNotEmpty) {
          final nombre = rows.first['nombre'] as String?;
          if (nombre != null && nombre.isNotEmpty) return nombre;
        }
      } catch (_) {
        // La tabla no existe en este backend; se prueba la siguiente.
      }
    }
    return null;
  }

  /// Participantes del turno con sus cobros.
  Future<List<HostelParticipanteTurno>> getParticipantes(int sesionId) async {
    final sesion = await getSesionPorId(sesionId);
    if (sesion == null) return const [];
    final rows = await _db.executeSql(
      'SELECT * FROM hosteleria_turno_participantes WHERE sesion_id = \$1',
      params: [sesionId],
    );
    if (rows.isEmpty) return const [];

    final cobrosPorUsuario = <int, ({int cobros, double total})>{};
    final cobros = await _db.executeSql(
      'SELECT usuario_id, COUNT(*) AS cobros, COALESCE(SUM(monto), 0) AS total '
      'FROM hosteleria_pagos '
      'WHERE sesion_id = \$1 AND usuario_id IS NOT NULL '
      'GROUP BY usuario_id',
      params: [sesionId],
    );
    for (final c in cobros) {
      final uid = (c['usuario_id'] as num?)?.toInt();
      if (uid == null) continue;
      cobrosPorUsuario[uid] = (
        cobros: ((c['cobros'] as num?) ?? 0).toInt(),
        total: ((c['total'] as num?) ?? 0).toDouble(),
      );
    }

    final result = <HostelParticipanteTurno>[];
    for (final r in rows) {
      final uid = r['usuario_id'] as int;
      final stats = cobrosPorUsuario[uid];
      result.add(HostelParticipanteTurno(
        usuarioId: uid,
        nombre: await getUsuarioNombre(uid) ?? 'Usuario $uid',
        esAperturista: uid == sesion.usuarioId,
        unidoEn: _texto(r['unido_en']),
        ultimaActividadEn: _texto(r['ultima_actividad_en']),
        salioEn: _texto(r['salio_en']),
        cobros: stats?.cobros ?? 0,
        total: stats?.total ?? 0,
      ));
    }
    result.sort((a, b) {
      if (a.esAperturista != b.esAperturista) return a.esAperturista ? -1 : 1;
      return a.nombre.toLowerCase().compareTo(b.nombre.toLowerCase());
    });
    return result;
  }

  // -------------------------------------------------------------------
  // Historial de turnos
  // -------------------------------------------------------------------

  /// Turnos (abiertos y cerrados) con el resumen de cobros.
  Future<List<HostelTurnoCerradoResumen>> getSesiones({
    int limit = 50,
    int? beforeId,
  }) async {
    final rows = await _db.executeSql(
      'SELECT * FROM hosteleria_sesiones '
      '${beforeId != null ? 'WHERE id < \$2 ' : ''}'
      'ORDER BY id DESC LIMIT \$1',
      params: beforeId != null ? [limit, beforeId] : [limit],
    );

    final sids = <int>[for (final s in rows) s['id'] as int];
    final resumenMap = <int, ({int cobros, double total})>{};
    if (sids.isNotEmpty) {
      final marcadores =
          List.generate(sids.length, (i) => '\$${i + 1}').join(', ');
      final pagos = await _db.executeSql(
        'SELECT sesion_id, COUNT(*) AS cobros, COALESCE(SUM(monto), 0) AS total '
        'FROM hosteleria_pagos '
        'WHERE sesion_id IN ($marcadores) '
        'GROUP BY sesion_id',
        params: sids,
      );
      for (final p in pagos) {
        final sid = (p['sesion_id'] as num?)?.toInt();
        if (sid == null) continue;
        resumenMap[sid] = (
          cobros: ((p['cobros'] as num?) ?? 0).toInt(),
          total: ((p['total'] as num?) ?? 0).toDouble(),
        );
      }
    }

    final result = <HostelTurnoCerradoResumen>[];
    for (final s in rows) {
      final r = resumenMap[s['id'] as int] ?? (cobros: 0, total: 0.0);
      final sesion = HostelSesion.fromMap(s);
      result.add((
        sesion: sesion,
        usuarioNombre: await getUsuarioNombre(sesion.usuarioId),
        cobros: r.cobros,
        totalCobrado: r.total,
      ));
    }
    return result;
  }

  // -------------------------------------------------------------------
  // Cierre de caja
  // -------------------------------------------------------------------

  /// Genera el corte del turno: caja, totales, cobros por método y por
  /// usuario. No persiste nada todavía.
  Future<CierreCaja> generarCierre(
    int sesionId, {
    int? cerradoPorId,
    String cerradoPorNombre = '',
  }) async {
    final sesion = await getSesionPorId(sesionId);
    if (sesion == null) throw Exception('Turno no encontrado: $sesionId');
    final usuarioNombre =
        await getUsuarioNombre(sesion.usuarioId) ?? 'Desconocido';
    final participantes = await getParticipantes(sesionId);

    final resumen = await _db.executeSql(
      'SELECT COUNT(*) AS cobros, COALESCE(SUM(monto), 0) AS total '
      'FROM hosteleria_pagos WHERE sesion_id = \$1',
      params: [sesionId],
    );
    final totalCobrado = resumen.isEmpty
        ? 0.0
        : ((resumen.first['total'] as num?) ?? 0).toDouble();

    final porMetodo = await _db.executeSql(
      'SELECT metodo, COUNT(*) AS cobros, '
      'COALESCE(SUM(monto), 0) AS total, '
      'COALESCE(SUM(monto_efectivo), 0) AS efectivo '
      'FROM hosteleria_pagos WHERE sesion_id = \$1 '
      'GROUP BY metodo ORDER BY metodo',
      params: [sesionId],
    );
    final lineas = <LineaVenta>[];
    for (final m in porMetodo) {
      final cobros = ((m['cobros'] as num?) ?? 0).toDouble();
      final total = ((m['total'] as num?) ?? 0).toDouble();
      final metodo = (m['metodo'] as String?) ?? 'efectivo';
      if (cobros <= 0) continue;
      lineas.add(LineaVenta(
        nombre: MetodoPago.nombreDe(metodo),
        categoria: 'Cobros',
        cantidad: cobros,
        precioUnitario: cobros > 0 ? total / cobros : 0,
        total: total,
      ));
    }

    final porUsuario = [
      for (final p in participantes)
        ResumenUsuario(
          usuarioId: p.usuarioId,
          nombre: p.nombre,
          esAperturista: p.esAperturista,
          esCerrador: (cerradoPorId ?? sesion.usuarioId) == p.usuarioId,
          ventas: p.cobros,
          total: p.total,
        ),
    ];

    return CierreCaja(
      sesionId: sesionId,
      usuarioId: sesion.usuarioId,
      usuarioNombre: usuarioNombre,
      abiertaEn: sesion.abiertaEn ?? DateTime.now().toIso8601String(),
      cerradaEn: DateTime.now().toIso8601String(),
      cajaInicial: sesion.cajaInicial,
      totalVentas: totalCobrado,
      cajaFinal: sesion.cajaInicial + totalCobrado,
      reporteSimple: ReporteSimple(
        lineas: lineas,
        totalGeneral: totalCobrado,
        porUsuario: porUsuario,
      ),
      reporteDetallado: const ReporteDetallado(desgloses: []),
      syncUuid: _uuid.v4(),
      cerradoPorId: cerradoPorId ?? sesion.usuarioId,
      cerradoPorNombre:
          cerradoPorNombre.isEmpty ? usuarioNombre : cerradoPorNombre,
    );
  }

  /// Persiste el cierre y cierra el turno de forma atómica.
  ///
  /// Solo el aperturista puede cerrarlo. El `UNIQUE(sesion_id)` de
  /// `hosteleria_cierres` evita que dos terminales guarden dos cierres.
  Future<void> finalizarCierreYTurno(CierreCaja cierre) async {
    await _db.transaction((tx) async {
      final now = DateTime.now().toIso8601String();
      final rows = await tx.executeSql(
        'SELECT usuario_id, cerrada_en FROM hosteleria_sesiones WHERE id = \$1',
        params: [cierre.sesionId],
      );
      if (rows.isEmpty) throw Exception('Turno no encontrado.');
      final aperturistaId = rows.first['usuario_id'] as int;
      if (rows.first['cerrada_en'] != null) {
        throw Exception('El turno ya fue cerrado.');
      }
      if (aperturistaId != cierre.usuarioId) {
        throw Exception('Solo el usuario que abrió el turno puede cerrarlo.');
      }

      await tx.insert('hosteleria_cierres', {
        'sesion_id': cierre.sesionId,
        'usuario_id': cierre.usuarioId,
        'cerrado_por_usuario_id': cierre.cerradoPorId ?? cierre.usuarioId,
        'abierta_en': cierre.abiertaEn,
        'cerrada_en': cierre.cerradaEn,
        'caja_inicial': cierre.cajaInicial,
        'total_cobrado': cierre.totalVentas,
        'caja_final': cierre.cajaFinal,
        'reporte_simple_json': jsonEncode(cierre.reporteSimple.toJson()),
        'reporte_detallado_json':
            jsonEncode(cierre.reporteDetallado.toJson()),
        'sync_uuid': cierre.syncUuid,
        'created_at': now,
        'updated_at': now,
      });
      await tx.updateById('hosteleria_sesiones', cierre.sesionId, {
        'cerrada_en': cierre.cerradaEn,
        'caja_final': cierre.cajaFinal,
        'cerrada_por_usuario_id': cierre.cerradoPorId ?? cierre.usuarioId,
        'updated_at': now,
      });
      await tx.executeCommand(
        'UPDATE hosteleria_turno_participantes '
        'SET salio_en = \$1, updated_at = \$1 '
        'WHERE sesion_id = \$2 AND salio_en IS NULL',
        params: [cierre.cerradaEn, cierre.sesionId],
      );
    });
  }

  /// Cierre persistido de un turno (para ver el detalle del historial).
  Future<CierreCaja?> getCierre(int sesionId) async {
    final rows = await _db.executeSql(
      'SELECT * FROM hosteleria_cierres WHERE sesion_id = \$1 LIMIT 1',
      params: [sesionId],
    );
    if (rows.isEmpty) return null;
    final r = rows.first;
    try {
      final simple = jsonDecode(r['reporte_simple_json'] as String? ?? '{}');
      final detallado =
          jsonDecode(r['reporte_detallado_json'] as String? ?? '{}');
      return CierreCaja(
        sesionId: sesionId,
        usuarioId: (r['usuario_id'] as num).toInt(),
        usuarioNombre: await getUsuarioNombre(
              (r['usuario_id'] as num).toInt(),
            ) ??
            'Desconocido',
        abiertaEn: _texto(r['abierta_en']) ?? '',
        cerradaEn: _texto(r['cerrada_en']) ?? '',
        cajaInicial: ((r['caja_inicial'] as num?) ?? 0).toDouble(),
        totalVentas: ((r['total_cobrado'] as num?) ?? 0).toDouble(),
        cajaFinal: ((r['caja_final'] as num?) ?? 0).toDouble(),
        reporteSimple: ReporteSimple.fromJson(simple as Map<String, dynamic>),
        reporteDetallado:
            ReporteDetallado.fromJson(detallado as Map<String, dynamic>),
        syncUuid: r['sync_uuid'] as String? ?? '',
        cerradoPorId: (r['cerrado_por_usuario_id'] as num?)?.toInt(),
        cerradoPorNombre:
            await getUsuarioNombre(
                  (r['cerrado_por_usuario_id'] as num?)?.toInt() ??
                      (r['usuario_id'] as num).toInt(),
                ) ??
                '',
      );
    } catch (_) {
      return null;
    }
  }
}

String? _texto(dynamic v) {
  if (v == null) return null;
  if (v is String) return v;
  if (v is DateTime) return v.toIso8601String();
  return v.toString();
}
