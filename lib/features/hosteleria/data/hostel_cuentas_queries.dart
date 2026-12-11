/// Lecturas del libro de cuentas de Hostelería y altas simples de asientos.
///
/// Cada movimiento es un asiento (`deuda` = debe, `favor` = haber) y el saldo
/// se recalcula siempre como `Σ(debe pendiente) − Σ(haber pendiente)`.
/// Las operaciones de pago viven en `hostel_cuentas_pagos.dart` y el cobro del
/// check-in en `hostel_cuentas_checkin.dart`.
library;

import 'cuenta_models.dart';
import 'hostel_db_backend.dart';

class HostelCuentasQueries {
  HostelCuentasQueries(this._db);

  final HostelDbBackend _db;

  static const String _selectCuenta = '''
    SELECT c.id, c.huesped_id, c.reserva_id, c.tipo, c.descripcion, c.monto,
           c.monto_original, c.monto_pendiente, c.pago_id, c.referencia,
           c.estado, c.creado_en, c.pagado_en,
           h.nombre AS huesped_nombre,
           COALESCE(h.numero_documento, h.cedula, '') AS huesped_documento
      FROM hosteleria_cuentas c
      JOIN hosteleria_huespedes h ON h.id = c.huesped_id
  ''';

  /// Historial de movimientos, opcionalmente filtrado por cliente o texto.
  Future<List<CuentaItem>> listar({
    int? huespedId,
    int? reservaId,
    String? q,
  }) async {
    final condiciones = <String>[];
    final params = <dynamic>[];
    if (huespedId != null) {
      params.add(huespedId);
      condiciones.add('c.huesped_id = \$${params.length}');
    }
    if (reservaId != null) {
      params.add(reservaId);
      condiciones.add('c.reserva_id = \$${params.length}');
    }
    final texto = q?.trim().toLowerCase() ?? '';
    if (texto.isNotEmpty) {
      condiciones.add(
        '(LOWER(h.nombre) LIKE \$${params.length + 1} '
        "OR LOWER(COALESCE(h.numero_documento, h.cedula, '')) "
        'LIKE \$${params.length + 1})',
      );
      params.add('%$texto%');
    }
    final where =
        condiciones.isEmpty ? '' : ' WHERE ${condiciones.join(' AND ')}';
    final rows = await _db.executeSql(
      '$_selectCuenta$where ORDER BY c.creado_en DESC, c.id DESC',
      params: params,
    );
    return rows.map(CuentaItem.fromMap).toList();
  }

  /// Resumen por cliente para la vista de cuentas.
  Future<List<CuentaResumen>> resumenes({String? q}) async {
    final items = await listar(q: q);
    final agrupados = <int, List<CuentaItem>>{};
    for (final item in items) {
      (agrupados[item.huespedId] ??= <CuentaItem>[]).add(item);
    }
    final resumenes = [
      for (final entry in agrupados.entries)
        CuentaResumen.fromItems(entry.key, entry.value),
    ];
    resumenes.sort((a, b) => b.deuda.compareTo(a.deuda));
    return resumenes;
  }

  Future<CuentaResumen> resumen(int huespedId) async =>
      CuentaResumen.fromItems(huespedId, await listar(huespedId: huespedId));

  /// Cuentas generadas dentro de una estancia, para el modal de habitación.
  Future<CuentaResumen> resumenPorReserva(int reservaId, int huespedId) async =>
      CuentaResumen.fromItems(
        huespedId,
        await listar(reservaId: reservaId),
      );

  /// Pendientes de estancias anteriores del mismo cliente.
  Future<List<CuentaItem>> pendientesPorHuesped(
    int huespedId, {
    int? excluirReservaId,
  }) async {
    final items = await listar(huespedId: huespedId);
    return items
        .where(
          (c) =>
              c.pendiente &&
              (excluirReservaId == null || c.reservaId != excluirReservaId),
        )
        .toList();
  }

  /// Pagos registrados con sus aplicaciones, para el historial narrado.
  Future<List<PagoItem>> historialPagos(int huespedId) async {
    try {
      return await _historialPagos(huespedId);
    } catch (_) {
      // BD de producción sin la migración aplicada todavía.
      return const [];
    }
  }

  Future<List<PagoItem>> _historialPagos(int huespedId) async {
    final filas = await _db.executeSql(
      'SELECT id, huesped_id, reserva_id, metodo, monto, monto_efectivo, '
      'monto_favor, referencia, notas, creado_en '
      'FROM hosteleria_pagos WHERE huesped_id = \$1 '
      'ORDER BY creado_en DESC, id DESC',
      params: [huespedId],
    );
    final aplicaciones = await _db.executeSql(
      'SELECT a.pago_id, a.cuenta_id, a.monto, c.descripcion, c.tipo '
      'FROM hosteleria_pago_aplicaciones a '
      'JOIN hosteleria_cuentas c ON c.id = a.cuenta_id '
      'JOIN hosteleria_pagos p ON p.id = a.pago_id '
      'WHERE p.huesped_id = \$1 ORDER BY a.id',
      params: [huespedId],
    );
    final porPago = <int, List<AplicacionPago>>{};
    for (final a in aplicaciones) {
      (porPago[a['pago_id'] as int] ??= <AplicacionPago>[]).add(
        AplicacionPago(
          cuentaId: a['cuenta_id'] as int,
          descripcion: (a['descripcion'] as String?) ?? '',
          monto: (a['monto'] as num).toDouble(),
          tipo: (a['tipo'] as String?) ?? CuentaTipo.deuda,
        ),
      );
    }
    final generados = await _db.executeSql(
      'SELECT id, pago_id, descripcion, monto FROM hosteleria_cuentas '
      'WHERE pago_id IS NOT NULL AND tipo = \'favor\' AND huesped_id = \$1 '
      'ORDER BY id',
      params: [huespedId],
    );
    final generadosPorPago = <int, List<AplicacionPago>>{};
    for (final g in generados) {
      (generadosPorPago[g['pago_id'] as int] ??= <AplicacionPago>[]).add(
        AplicacionPago(
          cuentaId: g['id'] as int,
          descripcion: (g['descripcion'] as String?) ?? '',
          monto: (g['monto'] as num).toDouble(),
          tipo: CuentaTipo.favor,
        ),
      );
    }
    return [
      for (final fila in filas)
        PagoItem.fromMap(
          fila,
          porPago[fila['id'] as int] ?? const [],
          generadosPorPago[fila['id'] as int] ?? const [],
        ),
    ];
  }

  /// Montos pendientes de deuda por reserva, para pintar la casilla en amarillo.
  /// Los saldos a favor del cliente se administran en la cuenta única, no se
  /// descuentan aquí para no ocultar una deuda aún no aplicada.
  Future<Map<int, double>> deudaPendientePorReserva() async {
    final rows = await _db.executeSql(
      'SELECT reserva_id, SUM(COALESCE(monto_pendiente, monto)) AS total '
      'FROM hosteleria_cuentas '
      "WHERE reserva_id IS NOT NULL AND tipo = 'deuda' "
      "AND estado = 'pendiente' "
      'GROUP BY reserva_id',
    );
    return {
      for (final r in rows)
        if (r['reserva_id'] is int &&
            ((r['total'] as num?)?.toDouble() ?? 0) > 0.005)
          r['reserva_id'] as int: (r['total'] as num).toDouble(),
    };
  }

  /// Agrega una deuda o un saldo a favor escrito manualmente.
  Future<int> agregar({
    required int huespedId,
    required String tipo,
    required double monto,
    required String descripcion,
    int? reservaId,
  }) async {
    if (!CuentaTipo.opciones.contains(tipo)) {
      throw ArgumentError.value(tipo, 'tipo', 'Debe ser deuda o favor');
    }
    if (monto <= 0) {
      throw ArgumentError.value(monto, 'monto', 'Debe ser mayor que 0');
    }
    final desc = descripcion.trim();
    if (desc.isEmpty) {
      throw ArgumentError.value(
          descripcion, 'descripcion', 'No puede estar vacía');
    }
    return _db.insert('hosteleria_cuentas', {
      'huesped_id': huespedId,
      if (reservaId != null) 'reserva_id': reservaId,
      'tipo': tipo,
      'descripcion': desc,
      'monto': monto,
      'monto_original': monto,
      'monto_pendiente': monto,
      'estado': CuentaEstado.pendiente,
      'creado_en': DateTime.now().toIso8601String(),
    });
  }

  Future<void> marcarPagada(int cuentaId) async {
    await _db.updateById('hosteleria_cuentas', cuentaId, {
      'monto': 0.0,
      'monto_pendiente': 0.0,
      'estado': CuentaEstado.pagada,
      'pagado_en': DateTime.now().toIso8601String(),
    });
  }

  /// Deudas pendientes de todas las habitaciones de un grupo, con el nombre
  /// del huésped para poder cobrarlas juntas desde la vista de Grupos.
  Future<List<CuentaItem>> deudasPendientesGrupo(int grupoId) async {
    final rows = await _db.executeSql(
      '$_selectCuenta '
      'JOIN hosteleria_reservas r ON r.id = c.reserva_id '
      'WHERE r.grupo_id = \$1 '
      "AND r.estado IN ('reservada', 'ocupada') "
      "AND c.tipo = 'deuda' AND c.estado = 'pendiente' "
      'ORDER BY r.habitacion_id, c.creado_en, c.id',
      params: [grupoId],
    );
    return rows.map(CuentaItem.fromMap).toList();
  }
}
