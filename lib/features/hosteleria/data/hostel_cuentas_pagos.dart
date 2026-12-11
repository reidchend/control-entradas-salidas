/// Registro de pagos del libro de cuentas de Hostelería.
///
/// El pago es la transacción: se guarda en `hosteleria_pagos` con
/// `monto_efectivo` y `monto_favor` separados, y cada aplicación en
/// `hosteleria_pago_aplicaciones` dice qué asientos cubrió. Cada deuda
/// conserva su `monto_original`; solo baja `monto_pendiente`.
library;

import 'cuenta_models.dart';
import 'hostel_db_backend.dart';
import 'hostel_turno_models.dart';
import 'metodo_pago_models.dart';

/// Etiqueta el pago con el turno y el operador actuales.
///
/// Se usan los valores del [pago] cuando vienen fijados (pruebas o cobros
/// diferidos) y, si no, el turno activo registrado por la sesión. Si no hay
/// turno, los campos se omiten para no romper bases viejas.
Map<String, dynamic> camposTurnoDePago({PagoCheckin? pago}) {
  final sesionId = pago?.sesionId ?? HostelTurnoSesion.sesionId;
  final usuarioId = pago?.usuarioId ?? HostelTurnoSesion.usuarioId;
  return {
    if (sesionId != null) 'sesion_id': sesionId,
    if (usuarioId != null) 'usuario_id': usuarioId,
  };
}

/// Notas narradas de una línea de pago (monto original, tasa Bs, requisitos).
String notasDeLineaPago(LineaPago linea, {double favorUsado = 0}) {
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

class HostelCuentasPagos {
  HostelCuentasPagos(this._db);

  final HostelDbBackend _db;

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
        ...camposTurnoDePago(),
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
      ...camposTurnoDePago(pago: pago),
      'metodo': pago.metodo,
      'monto': totalRecibido,
      'monto_efectivo': pago.montoRecibido,
      'monto_favor': favorUsado,
      'referencia': 'Pago # temporal',
      'creado_en': ahora,
      'notas': notasDeLineaPago(linea, favorUsado: favorUsado),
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
      ...camposTurnoDePago(pago: pago),
      'metodo': pago.metodo,
      'monto': pago.montoRecibido,
      'monto_efectivo': pago.montoRecibido,
      'monto_favor': 0,
      'referencia': 'Pago # temporal',
      'creado_en': ahora,
      'notas': notasDeLineaPago(linea),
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
}
