/// Cargo de habitación y aplicación del pago al hacer check-in.
///
/// Registra en la cuenta el cargo de la habitación y, si hubo cobro en el
/// check-in, el pago recibido. Es idempotente por reserva: repetir el
/// check-in no duplica movimientos.
library;

import '../../../core/models/hosteleria_models.dart';
import 'cuenta_models.dart';
import 'hostel_cuentas_pagos.dart';
import 'hostel_db_backend.dart';
import 'metodo_pago_models.dart';

class HostelCuentasCheckin {
  HostelCuentasCheckin(this._pagos);

  final HostelCuentasPagos _pagos;

  /// Registra en la cuenta el cargo de la habitación y, si hubo cobro en el
  /// check-in, el pago recibido.
  ///
  /// - Sin pago (Finalizar en el paso 1): deuda completa pendiente, marcada
  ///   como "Pendiente por cancelar".
  /// - Pago exacto: deuda + pago del mismo monto => saldo 0.
  /// - Pago menor: deuda + pago parcial => diferencia como deuda.
  /// - Pago mayor: deuda + pago mayor => sobrante como saldo a favor.
  ///
  /// Se llama dentro de la transacción que ocupa la reserva.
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
    await _pagos.registrarPago(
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
}
