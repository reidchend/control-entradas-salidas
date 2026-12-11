/// Libro ligero de cuentas de clientes de hostelería.
///
/// Cada movimiento es un asiento (`deuda` = debe, `favor` = haber) y cada pago
/// es una operación que vincula sus asientos con `pago_id` y `referencia`.
/// El saldo se recalcula siempre como `Σ(debe pendiente) − Σ(haber pendiente)`.
library;

import '../../../core/models/hosteleria_models.dart';
import 'cuenta_models.dart';
import 'hostel_db_backend.dart';
import 'hostel_turno_models.dart';
import 'metodo_pago_models.dart';

class HostelCuentasRepository {
  HostelCuentasRepository(this._db);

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

  /// Métodos de pago activos. Si la BD de producción aún no tiene la tabla,
  /// se devuelve el catálogo completo para no bloquear el cobro.
  Future<List<MetodoPago>> metodosPago() async {
    try {
      final rows = await _db.executeSql(
        'SELECT codigo, nombre, requisitos, activo FROM hosteleria_metodos_pago '
        'WHERE activo = 1 ORDER BY id',
      );
      if (rows.isEmpty) return MetodoPago.catalogo;
      return rows.map(MetodoPago.fromMap).toList();
    } catch (_) {
      return MetodoPago.catalogo;
    }
  }

  /// Tasa de cambio USD -> Bs (0 si no se configuró).
  ///
  /// Primero busca la tasa local de Hostelería. Si todavía no existe (por
  /// ejemplo, una BD de producción sin la migración de `hosteleria_settings`),
  /// reutiliza la tasa del POS de restaurante (`pos_settings`) para que toda la
  /// app muestre el mismo valor.
  Future<double> tasaCambio() async {
    final local = await _tasaLocal();
    if (local > 0) return local;
    return _tasaPos();
  }

  Future<double> _tasaLocal() async {
    try {
      final rows = await _db.executeSql(
        "SELECT value FROM hosteleria_settings WHERE key = 'tasa_cambio' "
        'LIMIT 1',
      );
      if (rows.isEmpty) return 0;
      return double.tryParse((rows.first['value'] as String?) ?? '') ?? 0;
    } catch (_) {
      return 0;
    }
  }

  Future<double> _tasaPos() async {
    try {
      final rows = await _db.executeSql(
        "SELECT value FROM pos_settings WHERE key = 'tasa_cambio' LIMIT 1",
      );
      if (rows.isEmpty) return 0;
      return double.tryParse((rows.first['value'] as String?) ?? '') ?? 0;
    } catch (_) {
      return 0;
    }
  }

  Future<String> tasaCambioActualizadaEn() async {
    try {
      final rows = await _db.executeSql(
        "SELECT value FROM hosteleria_settings "
        "WHERE key = 'tasa_cambio_actualizada_en' LIMIT 1",
      );
      if (rows.isNotEmpty) return ((rows.first['value'] as String?) ?? '');
    } catch (_) {
      // Sigue con la fecha del POS.
    }
    try {
      final rows = await _db.executeSql(
        "SELECT value FROM pos_settings "
        "WHERE key = 'tasa_cambio_actualizada_en' LIMIT 1",
      );
      return rows.isEmpty ? '' : ((rows.first['value'] as String?) ?? '');
    } catch (_) {
      return '';
    }
  }

  /// Guarda la tasa que se usará para mostrar/cobrar en bolívares.
  ///
  /// Intenta primero en la tabla local. Si la BD de producción aún no la
  /// tiene, guarda en `pos_settings` (compartida con el POS) para no perder
  /// el cambio.
  Future<void> guardarTasaCambio(double tasa) async {
    if (tasa <= 0) {
      throw ArgumentError.value(tasa, 'tasa', 'Debe ser mayor que 0');
    }
    final ahora = DateTime.now().toIso8601String();
    try {
      await _guardarSetting('tasa_cambio', tasa.toStringAsFixed(4), ahora);
      await _guardarSetting('tasa_cambio_actualizada_en', ahora, ahora);
    } catch (_) {
      await _guardarSettingPos('tasa_cambio', tasa.toStringAsFixed(4));
      await _guardarSettingPos('tasa_cambio_actualizada_en', ahora);
    }
  }

  Future<void> _guardarSetting(
    String key,
    String value,
    String actualizadoEn,
  ) async {
    final filas = await _db.executeSql(
      'SELECT id FROM hosteleria_settings WHERE key = \$1 LIMIT 1',
      params: [key],
    );
    if (filas.isEmpty) {
      await _db.insert('hosteleria_settings', {
        'key': key,
        'value': value,
        'actualizado_en': actualizadoEn,
      });
    } else {
      await _db.updateById('hosteleria_settings', filas.first['id'] as int, {
        'value': value,
        'actualizado_en': actualizadoEn,
      });
    }
  }

  Future<void> _guardarSettingPos(String key, String value) async {
    await _db.executeCommand(
      'INSERT INTO pos_settings (key, value) VALUES (\$1, \$2) '
      'ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value',
      params: [key, value],
    );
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

  /// Paga una deuda pendiente indicando método y monto recibido.
  /// Compatibilidad con la UI anterior: delega en [registrarPago].
  Future<void> pagarCuenta({
    required int cuentaId,
    required PagoCheckin pago,
  }) =>
      registrarPago(cuentaIds: [cuentaId], pago: pago);

  /// Entrega (devuelve) saldo a favor al cliente en efectivo.
  /// Consume los asientos de favor pendientes seleccionados/todos y registra
  /// la operación como una devolución.
  Future<({double entregado, int pagoId})> entregarSaldoAFavor({
    required int huespedId,
    required double monto,
    int? reservaId,
    List<int>? cuentaIds,
  }) async {
    if (monto <= 0.005) {
      throw ArgumentError.value(monto, 'monto', 'Debe ser mayor que 0');
    }
    return _db.transaction((tx) async {
      final ahora = DateTime.now().toIso8601String();
      final condiciones = <String>[
        "tipo = 'favor'",
        "estado = 'pendiente'",
        'huesped_id = \$1',
      ];
      final params = <dynamic>[huespedId];
      final ids = cuentaIds ?? const <int>[];
      if (ids.isNotEmpty) {
        condiciones.add(
          'id IN (${List.generate(ids.length, (i) => '\$${params.length + i + 1}').join(', ')})',
        );
        params.addAll(ids);
      }
      final filas = await tx.executeSql(
        'SELECT id, huesped_id, reserva_id, descripcion, monto, '
        'monto_original, monto_pendiente FROM hosteleria_cuentas '
        'WHERE ${condiciones.join(' AND ')} ORDER BY creado_en, id',
        params: params,
      );
      if (filas.isEmpty) {
        throw StateError('No hay saldo a favor pendiente para entregar');
      }

      final favores = filas.map((f) {
        final pendiente = f['monto_pendiente'] as num? ?? f['monto'] as num;
        return <String, dynamic>{...f, '_pendiente': pendiente.toDouble()};
      }).toList();
      final disponibleFavor = favores.fold<double>(
          0.0, (sum, f) => sum + (f['_pendiente'] as double));
      final entregar = monto > disponibleFavor ? disponibleFavor : monto;
      if (entregar <= 0.005) {
        throw StateError('No hay saldo a favor disponible');
      }

      final reservaEfectiva =
          reservaId ?? (favores.first['reserva_id'] as int?);
      final pagoId = await tx.insert('hosteleria_pagos', {
        'huesped_id': huespedId,
        if (reservaEfectiva != null) 'reserva_id': reservaEfectiva,
        ..._camposTurno(),
        'metodo': MetodoPago.efectivo,
        'monto': entregar,
        'monto_efectivo': entregar,
        'monto_favor': 0.0,
        'referencia': 'Devolución # temporal',
        'creado_en': ahora,
        'notas': 'Entrega de saldo a favor en efectivo: $entregar',
      });
      final referencia = 'DEVOLUCION-$pagoId · Efectivo · $ahora';
      await tx
          .updateById('hosteleria_pagos', pagoId, {'referencia': referencia});

      var restanteEntrega = entregar;
      for (final favor in favores) {
        if (restanteEntrega <= 0.005) break;
        final pendiente = favor['_pendiente'] as double;
        final aplicado =
            pendiente < restanteEntrega ? pendiente : restanteEntrega;
        if (aplicado <= 0.005) continue;
        restanteEntrega -= aplicado;
        final restante = pendiente - aplicado;
        await tx.updateById('hosteleria_cuentas', favor['id'] as int, {
          'monto': restante < 0 ? 0.0 : restante,
          'monto_pendiente': restante < 0 ? 0.0 : restante,
          'pago_id': pagoId,
          'referencia': referencia,
          'estado':
              restante <= 0.005 ? CuentaEstado.pagada : CuentaEstado.pendiente,
          if (restante <= 0.005) 'pagado_en': ahora,
        });
        await tx.insert('hosteleria_pago_aplicaciones', {
          'pago_id': pagoId,
          'cuenta_id': favor['id'],
          'monto': aplicado,
          'creado_en': ahora,
        });
      }

      return (entregado: entregar, pagoId: pagoId);
    });
  }

  /// Registra un pago y lo aplica a las deudas seleccionadas (o a todas si no
  /// se especifica `cuentaIds`).
  ///
  /// - Cada deuda conserva su `monto_original`; solo baja `monto_pendiente`.
  /// - El pago se guarda en `hosteleria_pagos` con `monto_efectivo` y
  ///   `monto_favor` separados; cada aplicación en
  ///   `hosteleria_pago_aplicaciones` dice qué asientos cubrió.
  /// - Si `usarSaldoFavor`, primero se consumen los saldos a favor pendientes.
  /// - El exceso se crea como una nueva cuenta de saldo a favor.
  Future<({double aplicado, double exceso, double favorUsado})> registrarPago({
    required PagoCheckin pago,
    List<int>? cuentaIds,
    int? huespedId,
    int? reservaId,
    HostelDbBackend? txExistente,
  }) async {
    final lineas = pago.lineas.isNotEmpty
        ? pago.lineas
        : [
            LineaPago(
              metodo: pago.metodo,
              montoUsd: pago.montoRecibido,
              montoOriginal: pago.montoRecibido,
              moneda: PagoMoneda.usd,
            ),
          ];

    Future<({double aplicado, double exceso, double favorUsado})> ejecutar(
        HostelDbBackend tx) async {
      var aplicado = 0.0;
      var exceso = 0.0;
      var favorUsado = 0.0;
      var primera = true;
      var procesadas = 0;

      for (final linea in lineas) {
        // Una línea en cero solo tiene sentido la primera vez para consumir
        // saldo a favor (check-in cubierto completamente por crédito).
        if (linea.montoUsd <= 0.005 && !(primera && pago.usarSaldoFavor)) {
          continue;
        }
        final resultado = await _registrarUnaLinea(
          tx,
          pago: PagoCheckin(
            metodo: linea.metodo,
            montoRecibido: linea.montoUsd,
            usarSaldoFavor: primera && pago.usarSaldoFavor,
            cuentaIds: pago.cuentaIds,
            pagarDeudasAnteriores: pago.pagarDeudasAnteriores,
          ),
          linea: linea,
          cuentaIds: cuentaIds,
          huespedId: huespedId,
          reservaId: reservaId,
        );
        aplicado += resultado.aplicado;
        exceso += resultado.exceso;
        favorUsado += resultado.favorUsado;
        primera = false;
        procesadas++;
      }

      if (procesadas == 0) {
        throw ArgumentError.value(
          pago.montoTotal,
          'montoRecibido',
          'Debe ser mayor que 0',
        );
      }
      return (aplicado: aplicado, exceso: exceso, favorUsado: favorUsado);
    }

    if (txExistente != null) return ejecutar(txExistente);
    return _db.transaction(ejecutar);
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

  /// Cobra varias habitaciones de un grupo en una sola operación.
  ///
  /// El dinero de cada línea se reparte en orden entre las deudas pendientes
  /// seleccionadas. Como el libro es por cliente, se crea un pago por huésped
  /// (con el importe que le corresponde) y todos comparten una referencia
  /// `PAGO-GRUPO-…` para poder auditarlos como una sola operación.
  Future<({double aplicado, double exceso, List<int> pagoIds})>
      registrarPagoGrupo({
    required PagoCheckin pago,
    required List<int> cuentaIds,
    int? grupoId,
    String? grupoNombre,
  }) async {
    final ids = cuentaIds.toSet().toList();
    if (ids.isEmpty) {
      throw ArgumentError.value(cuentaIds, 'cuentaIds', 'Seleccione deudas');
    }
    final lineas = pago.lineas.isNotEmpty
        ? pago.lineas
        : [
            LineaPago(
              metodo: pago.metodo,
              montoUsd: pago.montoRecibido,
              montoOriginal: pago.montoRecibido,
              moneda: PagoMoneda.usd,
            ),
          ];
    if (lineas.every((l) => l.montoUsd <= 0.005)) {
      throw ArgumentError.value(
        pago.montoTotal,
        'montoRecibido',
        'Debe ser mayor que 0',
      );
    }

    return _db.transaction((tx) async {
      final marcadores =
          List.generate(ids.length, (i) => '\$${i + 1}').join(', ');
      final filas = await tx.executeSql(
        'SELECT id, huesped_id, reserva_id, descripcion, monto, '
        'monto_original, monto_pendiente FROM hosteleria_cuentas '
        'WHERE id IN ($marcadores) '
        "AND tipo = 'deuda' AND estado = 'pendiente' "
        'ORDER BY reserva_id, creado_en, id',
        params: ids,
      );
      if (filas.isEmpty) {
        throw StateError('No hay deudas pendientes para aplicar el pago');
      }

      final pendientes = <int, double>{
        for (final f in filas)
          f['id'] as int:
              ((f['monto_pendiente'] as num?) ?? f['monto'] as num).toDouble(),
      };
      final huespedPorCuenta = <int, int>{
        for (final f in filas) f['id'] as int: f['huesped_id'] as int,
      };
      final reservaPorCuenta = <int, int?>{
        for (final f in filas) f['id'] as int: f['reserva_id'] as int?,
      };
      final ultimoPagoPorCuenta = <int, int>{};
      final referenciaPorPago = <int, String>{};
      final pagoIds = <int>[];
      final ahora = DateTime.now().toIso8601String();
      final nombreGrupo = (grupoNombre ?? '').trim();
      final baseReferencia = 'PAGO-GRUPO'
          '${grupoId != null ? '-$grupoId' : ''}'
          '${nombreGrupo.isNotEmpty ? ' · $nombreGrupo' : ''} · $ahora';

      var aplicado = 0.0;
      var totalRecibido = 0.0;
      var ultimoMetodo = lineas.last.metodo;

      for (final linea in lineas) {
        if (linea.montoUsd <= 0.005) continue;
        totalRecibido += linea.montoUsd;
        ultimoMetodo = linea.metodo;
        var disponible = linea.montoUsd;
        final aplicacionesPorHuesped =
            <int, List<({int cuentaId, double monto})>>{};

        for (final fila in filas) {
          if (disponible <= 0.005) break;
          final cuentaId = fila['id'] as int;
          final pendiente = pendientes[cuentaId] ?? 0;
          if (pendiente <= 0.005) continue;
          final aplicar = pendiente < disponible ? pendiente : disponible;
          if (aplicar <= 0.005) continue;
          disponible -= aplicar;
          pendientes[cuentaId] = pendiente - aplicar;
          aplicado += aplicar;
          final huespedId = huespedPorCuenta[cuentaId]!;
          (aplicacionesPorHuesped[huespedId] ??=
                  <({int cuentaId, double monto})>[])
              .add((cuentaId: cuentaId, monto: aplicar));
        }

        for (final entry in aplicacionesPorHuesped.entries) {
          final monto = entry.value.fold<double>(
            0.0,
            (sum, a) => sum + a.monto,
          );
          if (monto <= 0.005) continue;
          final primeraCuenta = entry.value.first.cuentaId;
          final reservaId = reservaPorCuenta[primeraCuenta];
          final pagoId = await tx.insert('hosteleria_pagos', {
            'huesped_id': entry.key,
            if (reservaId != null) 'reserva_id': reservaId,
            ..._camposTurno(pago: pago),
            'metodo': linea.metodo,
            'monto': monto,
            'monto_efectivo': monto,
            'monto_favor': 0,
            'referencia': 'PAGO-GRUPO temporal',
            'creado_en': ahora,
            'notas': [
              _notasDeLinea(linea),
              'Cobro grupal${nombreGrupo.isNotEmpty ? ' · $nombreGrupo' : ''}',
            ].where((s) => s.isNotEmpty).join(' · '),
          });
          final referencia = '$baseReferencia · '
              '${MetodoPago.nombreDe(linea.metodo)} · '
              '${PagoMoneda.simbolo(linea.moneda)} '
              '${linea.montoOriginal.toStringAsFixed(2)} · #$pagoId';
          await tx.updateById(
            'hosteleria_pagos',
            pagoId,
            {'referencia': referencia},
          );
          referenciaPorPago[pagoId] = referencia;
          pagoIds.add(pagoId);
          for (final aplicacion in entry.value) {
            ultimoPagoPorCuenta[aplicacion.cuentaId] = pagoId;
            await tx.insert('hosteleria_pago_aplicaciones', {
              'pago_id': pagoId,
              'cuenta_id': aplicacion.cuentaId,
              'monto': aplicacion.monto,
              'creado_en': ahora,
            });
          }
        }
      }

      for (final fila in filas) {
        final cuentaId = fila['id'] as int;
        final anterior =
            ((fila['monto_pendiente'] as num?) ?? fila['monto'] as num)
                .toDouble();
        final pendiente = pendientes[cuentaId] ?? anterior;
        if (pendiente >= anterior - 0.005) continue;
        final pagoId = ultimoPagoPorCuenta[cuentaId];
        await tx.updateById('hosteleria_cuentas', cuentaId, {
          'monto': pendiente < 0 ? 0.0 : pendiente,
          'monto_pendiente': pendiente < 0 ? 0.0 : pendiente,
          'estado':
              pendiente <= 0.005 ? CuentaEstado.pagada : CuentaEstado.pendiente,
          if (pendiente <= 0.005) 'pagado_en': ahora,
          if (pagoId != null) 'pago_id': pagoId,
          if (pagoId != null)
            'referencia': referenciaPorPago[pagoId] ?? baseReferencia,
        });
      }

      final exceso = totalRecibido - aplicado;
      if (exceso > 0.005) {
        final primera = filas.first;
        final huespedId = primera['huesped_id'] as int;
        final reservaId = primera['reserva_id'] as int?;
        final nombreMetodo = MetodoPago.nombreDe(ultimoMetodo);
        final pagoId = await tx.insert('hosteleria_pagos', {
          'huesped_id': huespedId,
          if (reservaId != null) 'reserva_id': reservaId,
          ..._camposTurno(pago: pago),
          'metodo': ultimoMetodo,
          'monto': exceso,
          'monto_efectivo': exceso,
          'monto_favor': 0,
          'referencia': 'PAGO-GRUPO temporal',
          'creado_en': ahora,
          'notas': 'Sobrante de cobro grupal'
              '${nombreGrupo.isNotEmpty ? ' · $nombreGrupo' : ''}',
        });
        final referencia = '$baseReferencia · $nombreMetodo · #$pagoId';
        await tx.updateById(
          'hosteleria_pagos',
          pagoId,
          {'referencia': referencia},
        );
        pagoIds.add(pagoId);
        await tx.insert('hosteleria_cuentas', {
          'huesped_id': huespedId,
          if (reservaId != null) 'reserva_id': reservaId,
          'tipo': CuentaTipo.favor,
          'descripcion': 'Saldo a favor · Cobro grupal · $ahora',
          'monto': exceso,
          'monto_original': exceso,
          'monto_pendiente': exceso,
          'pago_id': pagoId,
          'referencia': referencia,
          'estado': CuentaEstado.pendiente,
          'creado_en': ahora,
        });
      }

      return (
        aplicado: aplicado,
        exceso: exceso > 0.005 ? exceso : 0.0,
        pagoIds: pagoIds,
      );
    });
  }

  /// Registra una sola línea de pago. Puede ser la única (compatibilidad) o
  /// una de varias cuando el cliente cubre la cuenta con métodos distintos.
  Future<({double aplicado, double exceso, double favorUsado})>
      _registrarUnaLinea(
    HostelDbBackend tx, {
    required PagoCheckin pago,
    required LineaPago linea,
    List<int>? cuentaIds,
    int? huespedId,
    int? reservaId,
  }) async {
    final ahora = DateTime.now().toIso8601String();
    final condiciones = <String>["tipo = 'deuda'", "estado = 'pendiente'"];
    final params = <dynamic>[];
    if (huespedId != null) {
      params.add(huespedId);
      condiciones.add('huesped_id = \$${params.length}');
    }
    final ids = cuentaIds ?? const <int>[];
    if (ids.isNotEmpty) {
      condiciones.add(
        'id IN (${List.generate(ids.length, (i) => '\$${params.length + i + 1}').join(', ')})',
      );
      params.addAll(ids);
    }
    final filas = await tx.executeSql(
      'SELECT id, huesped_id, reserva_id, descripcion, monto, '
      'monto_original, monto_pendiente FROM hosteleria_cuentas '
      'WHERE ${condiciones.join(' AND ')} ORDER BY creado_en, id',
      params: params,
    );
    if (filas.isEmpty) {
      // Puede pasar cuando el cliente entrega más de lo que queda pendiente.
      // El sobrante se guarda como saldo a favor, no se pierde.
      if (pago.montoRecibido <= 0.005 || huespedId == null) {
        throw StateError('No hay deudas pendientes para aplicar el pago');
      }
      return _registrarSobranteSinDeudas(
        tx,
        pago: pago,
        linea: linea,
        huespedId: huespedId,
        reservaId: reservaId,
        ahora: ahora,
      );
    }
    if (pago.montoRecibido <= 0 && !pago.usarSaldoFavor) {
      throw ArgumentError.value(
          pago.montoRecibido, 'montoRecibido', 'Debe ser mayor que 0');
    }

    final deudas = filas.map((f) {
      final pendiente = f['monto_pendiente'] as num? ?? f['monto'] as num;
      return <String, dynamic>{
        ...f,
        '_pendiente': pendiente.toDouble(),
      };
    }).toList();
    final necesario =
        deudas.fold<double>(0.0, (sum, d) => sum + (d['_pendiente'] as double));
    var disponible = pago.montoRecibido;

    // Los saldos a favor se consumen antes que el efectivo cuando el usuario
    // lo pide (paso 2 del check-in), hasta cubrir la deuda seleccionada.
    var favorUsado = 0.0;
    final favoresAplicados = <Map<String, dynamic>>[];
    if (pago.usarSaldoFavor) {
      final favores = await tx.executeSql(
        'SELECT id, huesped_id, descripcion, monto, monto_pendiente '
        'FROM hosteleria_cuentas '
        "WHERE tipo = 'favor' AND estado = 'pendiente' "
        'AND huesped_id = \$${params.length + 1} '
        'ORDER BY creado_en, id',
        params: [...params, filas.first['huesped_id'] as int],
      );
      // El saldo a favor se suma al efectivo para cubrir la deuda completa,
      // no se limita al monto entregado en efectivo.
      final totalFavor = favores.fold<double>(
        0.0,
        (sum, f) =>
            sum +
            (((f['monto_pendiente'] as num?) ?? f['monto'] as num).toDouble()),
      );
      var porConsumir = totalFavor < necesario ? totalFavor : necesario;
      disponible += porConsumir;
      for (final favor in favores) {
        if (porConsumir <= 0.005) break;
        final saldo =
            ((favor['monto_pendiente'] as num?) ?? favor['monto'] as num)
                .toDouble();
        final usar = saldo < porConsumir ? saldo : porConsumir;
        if (usar <= 0.005) continue;
        porConsumir -= usar;
        favorUsado += usar;
        favoresAplicados.add({...favor, '_usar': usar});
      }
    }

    final huesped = filas.first['huesped_id'] as int;
    final reserva = (filas.first['reserva_id'] as int?) ?? reservaId;
    final totalRecibido = pago.montoRecibido + favorUsado;
    final nombreMetodo = MetodoPago.nombreDe(pago.metodo);

    // El pago es la transacción; los asientos se vinculan a él con su id y
    // comparten una referencia, como en el ledger del repo beta.
    final pagoId = await tx.insert('hosteleria_pagos', {
      'huesped_id': huesped,
      if (reserva != null) 'reserva_id': reserva,
      ..._camposTurno(pago: pago),
      'metodo': pago.metodo,
      'monto': totalRecibido,
      'monto_efectivo': pago.montoRecibido,
      'monto_favor': favorUsado,
      'referencia': 'Pago # temporal',
      'creado_en': ahora,
      'notas': _notasDeLinea(linea, favorUsado: favorUsado),
    });
    final referencia = 'PAGO-$pagoId · $nombreMetodo · $ahora';
    await tx.updateById('hosteleria_pagos', pagoId, {'referencia': referencia});

    final aplicaciones = <Map<String, dynamic>>[];
    for (final deuda in deudas) {
      if (disponible <= 0.005) break;
      final pendiente = deuda['_pendiente'] as double;
      final aplicado = pendiente < disponible ? pendiente : disponible;
      if (aplicado <= 0.005) continue;
      disponible -= aplicado;
      aplicaciones.add({...deuda, '_aplicado': aplicado});
      final restante = pendiente - aplicado;
      await tx.updateById('hosteleria_cuentas', deuda['id'] as int, {
        'monto': restante < 0 ? 0.0 : restante,
        'monto_pendiente': restante < 0 ? 0.0 : restante,
        'pago_id': pagoId,
        'referencia': referencia,
        'estado':
            restante <= 0.005 ? CuentaEstado.pagada : CuentaEstado.pendiente,
        if (restante <= 0.005) 'pagado_en': ahora,
      });
    }

    for (final favor in favoresAplicados) {
      final restante =
          (((favor['monto_pendiente'] as num?) ?? favor['monto'] as num)
                  .toDouble() -
              (favor['_usar'] as double));
      await tx.updateById('hosteleria_cuentas', favor['id'] as int, {
        'monto': restante < 0 ? 0.0 : restante,
        'monto_pendiente': restante < 0 ? 0.0 : restante,
        'pago_id': pagoId,
        'referencia': referencia,
        'estado':
            restante <= 0.005 ? CuentaEstado.pagada : CuentaEstado.pendiente,
        if (restante <= 0.005) 'pagado_en': ahora,
      });
    }

    for (final aplicacion in aplicaciones) {
      await tx.insert('hosteleria_pago_aplicaciones', {
        'pago_id': pagoId,
        'cuenta_id': aplicacion['id'],
        'monto': aplicacion['_aplicado'],
        'creado_en': ahora,
      });
    }
    for (final favor in favoresAplicados) {
      await tx.insert('hosteleria_pago_aplicaciones', {
        'pago_id': pagoId,
        'cuenta_id': favor['id'],
        'monto': favor['_usar'],
        'creado_en': ahora,
      });
    }

    final exceso = disponible;
    if (exceso > 0.005) {
      // El sobrante es un asiento de haber generado por este mismo pago.
      await tx.insert('hosteleria_cuentas', {
        'huesped_id': huesped,
        if (reserva != null) 'reserva_id': reserva,
        'tipo': CuentaTipo.favor,
        'descripcion': 'Saldo a favor · Pago $nombreMetodo · $ahora',
        'monto': exceso,
        'monto_original': exceso,
        'monto_pendiente': exceso,
        'pago_id': pagoId,
        'referencia': referencia,
        'estado': CuentaEstado.pendiente,
        'creado_en': ahora,
      });
    }
    final aplicado = totalRecibido - exceso;
    return (aplicado: aplicado, exceso: exceso, favorUsado: favorUsado);
  }

  /// Cobro que llegó después de que las deudas ya quedaron saldadas: todo el
  /// importe se guarda como saldo a favor para no perder el dinero.
  Future<({double aplicado, double exceso, double favorUsado})>
      _registrarSobranteSinDeudas(
    HostelDbBackend tx, {
    required PagoCheckin pago,
    required LineaPago linea,
    required int huespedId,
    int? reservaId,
    required String ahora,
  }) async {
    final nombreMetodo = MetodoPago.nombreDe(pago.metodo);
    final pagoId = await tx.insert('hosteleria_pagos', {
      'huesped_id': huespedId,
      if (reservaId != null) 'reserva_id': reservaId,
      ..._camposTurno(pago: pago),
      'metodo': pago.metodo,
      'monto': pago.montoRecibido,
      'monto_efectivo': pago.montoRecibido,
      'monto_favor': 0,
      'referencia': 'Pago # temporal',
      'creado_en': ahora,
      'notas': _notasDeLinea(linea),
    });
    final referencia = 'PAGO-$pagoId · $nombreMetodo · $ahora';
    await tx.updateById('hosteleria_pagos', pagoId, {'referencia': referencia});
    await tx.insert('hosteleria_cuentas', {
      'huesped_id': huespedId,
      if (reservaId != null) 'reserva_id': reservaId,
      'tipo': CuentaTipo.favor,
      'descripcion': 'Saldo a favor · Pago $nombreMetodo · $ahora',
      'monto': pago.montoRecibido,
      'monto_original': pago.montoRecibido,
      'monto_pendiente': pago.montoRecibido,
      'pago_id': pagoId,
      'referencia': referencia,
      'estado': CuentaEstado.pendiente,
      'creado_en': ahora,
    });
    return (
      aplicado: 0.0,
      exceso: pago.montoRecibido,
      favorUsado: 0.0,
    );
  }

  /// Etiqueta el pago con el turno y el operador actuales.
  ///
  /// Se usan los valores del [pago] cuando vienen fijados (pruebas o cobros
  /// diferidos) y, si no, el turno activo registrado por la sesión. Si no hay
  /// turno, los campos se omiten para no romper bases viejas.
  Map<String, dynamic> _camposTurno({PagoCheckin? pago}) {
    final sesionId = pago?.sesionId ?? HostelTurnoSesion.sesionId;
    final usuarioId = pago?.usuarioId ?? HostelTurnoSesion.usuarioId;
    return {
      if (sesionId != null) 'sesion_id': sesionId,
      if (usuarioId != null) 'usuario_id': usuarioId,
    };
  }

  String _notasDeLinea(LineaPago linea, {double favorUsado = 0}) {
    final partes = <String>[
      '${PagoMoneda.simbolo(linea.moneda)} '
          '${linea.montoOriginal.toStringAsFixed(2)}',
    ];
    if (linea.esBs) {
      if (linea.tasa > 0) {
        partes.add('Tasa ${linea.tasa.toStringAsFixed(2)} Bs/\$');
      }
      partes.add('Equivalente \$${linea.montoUsd.toStringAsFixed(2)}');
    }
    for (final entry in linea.datos.entries) {
      final valor = entry.value.trim();
      if (valor.isEmpty) continue;
      partes.add('${MetodoPagoRequisito.etiqueta(entry.key)}: $valor');
    }
    if (favorUsado > 0.005) {
      partes.add('Saldo a favor usado: \$${favorUsado.toStringAsFixed(2)}');
    }
    return partes.join(' · ');
  }

  /// Inserta un movimiento una sola vez por reserva/tipo/descripción.
  Future<void> _insertarUnico(
    HostelDbBackend tx, {
    int? reservaId,
    required int huespedId,
    required String tipo,
    required String descripcion,
    required double monto,
    String estado = CuentaEstado.pendiente,
  }) async {
    final condiciones = <String>[];
    final params = <dynamic>[];
    if (reservaId == null) {
      condiciones.add('reserva_id IS NULL');
    } else {
      params.add(reservaId);
      condiciones.add('reserva_id = \$${params.length}');
    }
    params.add(tipo);
    condiciones.add('tipo = \$${params.length}');
    params.add(descripcion);
    condiciones.add('descripcion = \$${params.length}');
    final existe = await tx.executeSql(
      'SELECT id FROM hosteleria_cuentas '
      'WHERE ${condiciones.join(' AND ')} LIMIT 1',
      params: params,
    );
    if (existe.isNotEmpty) return;
    await tx.insert('hosteleria_cuentas', {
      'huesped_id': huespedId,
      if (reservaId != null) 'reserva_id': reservaId,
      'tipo': tipo,
      'descripcion': descripcion,
      'monto': monto,
      'monto_original': monto,
      'monto_pendiente': estado == CuentaEstado.pendiente ? monto : 0.0,
      'estado': estado,
      'creado_en': DateTime.now().toIso8601String(),
      if (estado == CuentaEstado.pagada)
        'pagado_en': DateTime.now().toIso8601String(),
    });
  }

  /// Traslada los pendientes de estancias anteriores a la estancia actual.
  ///
  /// Solo crea copias visibles para deudas que quedan pendientes en la nueva
  /// estancia. Las deudas que se pagan en este check-in y los saldos a favor
  /// que se usan se dejan como asientos originales para que el pago los
  /// vincule directamente y no genere chips duplicados sin desglose.
  Future<void> _trasladarPendientes(
    HostelDbBackend tx, {
    required int reservaId,
    required int huespedId,
    PagoCheckin? pago,
  }) async {
    final filas = await tx.executeSql(
      'SELECT id, tipo, descripcion, monto, creado_en FROM hosteleria_cuentas '
      'WHERE huesped_id = \$1 AND estado = \'pendiente\' '
      'AND (reserva_id IS NULL OR reserva_id != \$2) '
      'ORDER BY creado_en, id',
      params: [huespedId, reservaId],
    );
    for (final fila in filas) {
      final item = CuentaItem.fromMap({
        'id': fila['id'],
        'huesped_id': huespedId,
        'reserva_id': fila['reserva_id'],
        'tipo': fila['tipo'],
        'descripcion': fila['descripcion'],
        'monto': fila['monto'],
        'estado': CuentaEstado.pendiente,
        'creado_en': fila['creado_en'],
      });
      final monto = item.saldoPendiente;
      if (monto <= 0) continue;
      final sello = '${item.etiquetaOrigen} (cuenta #${item.id})';

      if (item.esFavor) {
        // Los saldos a favor se aplican sobre los originales; no se duplica.
        continue;
      } else {
        final sePagaAqui = pago?.cuentaIds?.contains(item.id) ??
            pago?.pagarDeudasAnteriores ??
            false;
        if (sePagaAqui) {
          // El pago se aplica a la deuda original; evitar copia pagada huérfana.
          continue;
        }
        await _insertarUnico(
          tx,
          reservaId: reservaId,
          huespedId: huespedId,
          tipo: CuentaTipo.deuda,
          descripcion: 'Pendiente de $sello · ${item.descripcion}',
          monto: monto,
          estado: CuentaEstado.pendiente,
        );
        await tx.updateById('hosteleria_cuentas', item.id, {
          'monto': 0.0,
          'monto_pendiente': 0.0,
          'estado': CuentaEstado.pagada,
          'pagado_en': DateTime.now().toIso8601String(),
          'referencia': 'TRASLADADO-A-RESERVA-$reservaId',
        });
      }
    }
  }

  /// Registra en la cuenta el cargo de la habitación y, si hubo cobro en el
  /// check-in, el pago recibido.
  ///
  /// - Sin pago (Finalizar en el paso 1): deuda completa pendiente, marcada
  ///   como "Pendiente por cancelar".
  /// - Pago exacto: deuda + pago del mismo monto => saldo 0.
  /// - Pago menor: deuda + pago parcial => diferencia como deuda.
  /// - Pago mayor: deuda + pago mayor => sobrante como saldo a favor.
  ///
  /// Se llama dentro de la transacción que ocupa la reserva y es idempotente
  /// por reserva, así que repetir el check-in no duplica movimientos.
  Future<void> registrarCobroCheckIn({
    required HostelDbBackend tx,
    required int reservaId,
    required int huespedId,
    required int habitacionId,
    required ModalidadEstancia modalidad,
    int? bloqueHoras,
    int noches = 1,
    PagoCheckin? pago,
  }) async {
    final filas = await tx.executeSql(
      'SELECT h.numero, COALESCE(t.costo, 0) AS costo FROM habitaciones h '
      'LEFT JOIN tipos_habitacion t ON t.id = h.tipo_id '
      'WHERE h.id = \$1 LIMIT 1',
      params: [habitacionId],
    );
    if (filas.isEmpty) return;
    // Los saldos de estancias anteriores se reflejan en la estancia actual.
    await _trasladarPendientes(
      tx,
      reservaId: reservaId,
      huespedId: huespedId,
      pago: pago,
    );
    final costoUnitario = (filas.first['costo'] as num?)?.toDouble() ?? 0;
    final numero = filas.first['numero'] ?? '';
    final nochesCobradas =
        modalidad == ModalidadEstancia.horas ? 1 : (noches < 1 ? 1 : noches);
    final costo = costoUnitario * nochesCobradas;
    final detalle = modalidad == ModalidadEstancia.horas
        ? 'OP ${bloqueHoras ?? 3} h'
        : nochesCobradas > 1
            ? '$nochesCobradas noches'
            : 'Noche';
    final base = 'Habitación $numero · $detalle';

    final deudaDescripcion =
        pago == null ? '$base · Pendiente por cancelar' : base;
    final deudaExistente = await tx.executeSql(
      'SELECT id FROM hosteleria_cuentas '
      "WHERE reserva_id = \$1 AND tipo = 'deuda' "
      "AND descripcion LIKE 'Habitación %' LIMIT 1",
      params: [reservaId],
    );
    int? idDeudaHabitacion;
    if (deudaExistente.isNotEmpty) {
      idDeudaHabitacion = deudaExistente.first['id'] as int;
    }
    if (deudaExistente.isEmpty && costo > 0) {
      idDeudaHabitacion = await tx.insert('hosteleria_cuentas', {
        'huesped_id': huespedId,
        'reserva_id': reservaId,
        'tipo': CuentaTipo.deuda,
        'descripcion': deudaDescripcion,
        'monto': costo,
        'monto_original': costo,
        'monto_pendiente': costo,
        'estado': CuentaEstado.pendiente,
        'creado_en': DateTime.now().toIso8601String(),
      });
    }

    final cobro = pago;
    if (cobro == null || (cobro.montoRecibido <= 0 && !cobro.usarSaldoFavor)) {
      return;
    }
    // Idempotencia: un segundo check-in de la misma reserva no cobra dos veces.
    final pagosPrevios = await tx.executeSql(
      'SELECT id FROM hosteleria_pagos WHERE reserva_id = \$1 LIMIT 1',
      params: [reservaId],
    );
    if (pagosPrevios.isNotEmpty) return;
    // Legacy: `pagarDeudasAnteriores` sin IDs significa "todas las pendientes".
    final todas = cobro.cuentaIds == null && cobro.pagarDeudasAnteriores;
    final ids = <int>{
      if (cobro.cuentaIds != null) ...cobro.cuentaIds!,
      if (idDeudaHabitacion != null) idDeudaHabitacion,
    };
    await registrarPago(
      txExistente: tx,
      pago: cobro,
      cuentaIds: todas || ids.isEmpty ? null : ids.toList(),
      huespedId: huespedId,
      reservaId: reservaId,
    );
  }

  /// Compatibilidad con llamadas anteriores: cargo sin pago.
  Future<void> cobrarCheckIn({
    required HostelDbBackend tx,
    required int reservaId,
    required int huespedId,
    required int habitacionId,
    required ModalidadEstancia modalidad,
    int? bloqueHoras,
  }) =>
      registrarCobroCheckIn(
        tx: tx,
        reservaId: reservaId,
        huespedId: huespedId,
        habitacionId: habitacionId,
        modalidad: modalidad,
        bloqueHoras: bloqueHoras,
      );
}
