/// Cobro grupal del libro de cuentas de Hostelería.
///
/// Paga deudas pendientes de varias habitaciones de un grupo en una sola
/// operación: el dinero de cada línea se reparte en orden entre las deudas
/// seleccionadas y, como el libro es por cliente, se crea un pago por huésped
/// con el importe que le corresponde. Todos comparten una referencia
/// `PAGO-GRUPO-…` para poder auditarlos como una sola operación.
library;

import 'cuenta_models.dart';
import 'hostel_cuentas_pagos.dart';
import 'hostel_db_backend.dart';
import 'metodo_pago_models.dart';

class HostelCuentasPagoGrupo {
  HostelCuentasPagoGrupo(this._db);

  final HostelDbBackend _db;

  /// Cobra varias habitaciones de un grupo en una sola operación.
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
            ...camposTurnoDePago(pago: pago),
            'metodo': linea.metodo,
            'monto': monto,
            'monto_efectivo': monto,
            'monto_favor': 0,
            'referencia': 'PAGO-GRUPO temporal',
            'creado_en': ahora,
            'notas': [
              notasDeLineaPago(linea),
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
          ...camposTurnoDePago(pago: pago),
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
}
