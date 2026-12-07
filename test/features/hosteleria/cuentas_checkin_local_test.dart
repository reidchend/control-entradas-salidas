import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:control_entradas_salidas/core/models/hosteleria_models.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/cuenta_models.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_sqlite_backend.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_sqlite_seed.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hosteleria_repository.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/metodo_pago_models.dart';

void main() {
  Future<({SqliteDbBackend backend, HosteleriaRepository repo, int habId})>
      preparar(String prefijo) async {
    SqliteDbBackend.initFFI();
    final dir = await Directory.systemTemp.createTemp(prefijo);
    final backend = SqliteDbBackend('${dir.path}/lycoris_cuentas.db');
    await backend.open();
    addTearDown(() async {
      await backend.db.close();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    await ensureTiposHabitacion(backend);
    await ensureMetodosPago(backend);
    final habId = await backend.insert('habitaciones', {
      'numero': '02',
      'piso': 'PB',
      'tipo': 'Matrimonial',
      'tipo_id': 2,
      'activo': 1,
      'estado': 'libre',
      'creado_en': DateTime.now().toIso8601String(),
    });
    return (
      backend: backend,
      repo: HosteleriaRepository(backend),
      habId: habId
    );
  }

  Future<HostelHuesped> titular(HosteleriaRepository repo, String doc) =>
      repo.saveHuesped(
        nombre: 'Ana',
        apellido: 'Pérez',
        tipoDocumento: DocumentoTipo.cedula,
        numeroDocumento: doc,
      );

  test('finalizar sin pago deja la deuda completa pendiente por cancelar',
      () async {
    final ctx = await preparar('hostel_cuentas_');
    final huesped = await titular(ctx.repo, 'V-12345678');
    final ahora = DateTime.now();
    final reserva = await ctx.repo.crearEstancia(
      habitacionId: ctx.habId,
      fechaIngreso: ahora,
      fechaSalida: ahora.add(const Duration(days: 1)),
      titular: huesped,
      capacidadMax: 2,
      ocupar: true,
    );

    final tipo = (await ctx.repo.getTiposHabitacion())
        .firstWhere((t) => t.nombre == 'Matrimonial');
    expect(tipo.costo, 25);
    expect((await ctx.repo.cuentas.deudaPendientePorReserva())[reserva.id], 25);

    final resumen = await ctx.repo.cuentas.resumen(huesped.id);
    expect(resumen.deuda, 25);
    expect(resumen.saldo, 25);
    expect(resumen.cuentas, hasLength(1));
    expect(resumen.cuentas.single.descripcion, contains('Habitación 02'));
    expect(
        resumen.cuentas.single.descripcion, contains('Pendiente por cancelar'));
    expect(resumen.cuentas.single.tipo, CuentaTipo.deuda);
    expect(resumen.cuentas.single.pendiente, isTrue);
    expect(resumen.cuentas.single.montoOriginal, 25);

    await ctx.repo.cuentas.marcarPagada(resumen.cuentas.single.id);
    final pagada = await ctx.repo.cuentas.resumen(huesped.id);
    expect(pagada.deuda, 0);
    expect((await ctx.repo.cuentas.deudaPendientePorReserva())[reserva.id],
        isNull);
  });

  test('pago exacto salda la deuda y registra un pago aplicado', () async {
    final ctx = await preparar('hostel_cuentas_exacto_');
    final huesped = await titular(ctx.repo, 'V-22222222');
    final ahora = DateTime.now();
    final reserva = await ctx.repo.crearEstancia(
      habitacionId: ctx.habId,
      fechaIngreso: ahora,
      fechaSalida: ahora.add(const Duration(days: 1)),
      titular: huesped,
      capacidadMax: 2,
      ocupar: true,
      pago: const PagoCheckin(
        metodo: MetodoPago.efectivo,
        montoRecibido: 25,
      ),
    );

    final resumen = await ctx.repo.cuentas.resumen(huesped.id);
    expect(resumen.cuentas, hasLength(1));
    expect(resumen.deuda, 0);
    expect(resumen.favor, 0);
    expect(resumen.saldo, 0);
    expect(resumen.cuentas.single.pendiente, isFalse);
    expect(resumen.cuentas.single.montoOriginal, 25);
    expect(resumen.cuentas.single.saldoPendiente, 0);
    expect((await ctx.repo.cuentas.deudaPendientePorReserva())[reserva.id],
        isNull);

    final pagos = await ctx.repo.cuentas.historialPagos(huesped.id);
    expect(pagos, hasLength(1));
    expect(pagos.single.aplicaciones, hasLength(1));
    expect(pagos.single.aplicaciones.single.monto, 25);
    expect(pagos.single.montoEfectivo, 25);
    expect(pagos.single.montoFavor, 0);
    expect(pagos.single.referencia, startsWith('PAGO-'));
    expect(resumen.cuentas.single.pagoId, pagos.single.id);
    expect(resumen.cuentas.single.referencia, pagos.single.referencia);
  });

  test('pago con varios métodos cubre la deuda y registra una línea por método',
      () async {
    final ctx = await preparar('hostel_cuentas_multi_');
    final huesped = await titular(ctx.repo, 'V-22223333');
    final ahora = DateTime.now();
    await ctx.repo.crearEstancia(
      habitacionId: ctx.habId,
      fechaIngreso: ahora,
      fechaSalida: ahora.add(const Duration(days: 1)),
      titular: huesped,
      capacidadMax: 2,
      ocupar: true,
      pago: const PagoCheckin(
        metodo: MetodoPago.efectivo,
        montoRecibido: 25,
        lineas: [
          LineaPago(
            metodo: MetodoPago.efectivo,
            montoUsd: 10,
            montoOriginal: 10,
            moneda: PagoMoneda.usd,
          ),
          LineaPago(
            metodo: MetodoPago.pagoMovilBs,
            montoUsd: 15,
            montoOriginal: 547.50,
            moneda: PagoMoneda.bs,
            tasa: 36.50,
            datos: {
              MetodoPagoRequisito.referencia: '123456',
              MetodoPagoRequisito.telefono: '04141234567',
              MetodoPagoRequisito.banco: 'Banesco',
            },
          ),
        ],
      ),
    );

    final resumen = await ctx.repo.cuentas.resumen(huesped.id);
    expect(resumen.deuda, 0);
    expect(resumen.favor, 0);
    expect(resumen.saldo, 0);

    final pagos = await ctx.repo.cuentas.historialPagos(huesped.id);
    expect(pagos, hasLength(2));
    final efectivo = pagos.firstWhere((p) => p.metodo == MetodoPago.efectivo);
    final pagoMovil =
        pagos.firstWhere((p) => p.metodo == MetodoPago.pagoMovilBs);
    expect(efectivo.montoEfectivo, 10);
    expect(pagoMovil.montoEfectivo, 15);
    expect(pagoMovil.notas, contains('Bs 547.50'));
    expect(pagoMovil.notas, contains('Tasa 36.50'));
    expect(pagoMovil.notas, contains('Número de referencia: 123456'));
    final aplicado = pagos.fold<double>(
      0,
      (sum, p) =>
          sum +
          p.aplicaciones
              .where((a) => a.esDeuda)
              .fold<double>(0, (s, a) => s + a.monto),
    );
    expect(aplicado, closeTo(25, 0.005));
  });

  test('pago menor deja la diferencia como deuda', () async {
    final ctx = await preparar('hostel_cuentas_parcial_');
    final huesped = await titular(ctx.repo, 'V-33333333');
    final ahora = DateTime.now();
    final reserva = await ctx.repo.crearEstancia(
      habitacionId: ctx.habId,
      fechaIngreso: ahora,
      fechaSalida: ahora.add(const Duration(days: 1)),
      titular: huesped,
      capacidadMax: 2,
      ocupar: true,
      pago: const PagoCheckin(
        metodo: MetodoPago.efectivo,
        montoRecibido: 10,
      ),
    );

    final resumen = await ctx.repo.cuentas.resumen(huesped.id);
    expect(resumen.saldo, 15);
    expect(resumen.cuentas.single.montoOriginal, 25);
    expect(resumen.cuentas.single.saldoPendiente, 15);
    expect((await ctx.repo.cuentas.deudaPendientePorReserva())[reserva.id], 15);
  });

  test('pago mayor deja el sobrante como saldo a favor', () async {
    final ctx = await preparar('hostel_cuentas_sobrante_');
    final huesped = await titular(ctx.repo, 'V-44444444');
    final ahora = DateTime.now();
    final reserva = await ctx.repo.crearEstancia(
      habitacionId: ctx.habId,
      fechaIngreso: ahora,
      fechaSalida: ahora.add(const Duration(days: 1)),
      titular: huesped,
      capacidadMax: 2,
      ocupar: true,
      pago: const PagoCheckin(
        metodo: MetodoPago.efectivo,
        montoRecibido: 40,
      ),
    );

    final resumen = await ctx.repo.cuentas.resumen(huesped.id);
    expect(resumen.saldo, -15);
    expect(resumen.tieneFavor, isTrue);
    expect(resumen.cuentas.where((c) => c.esFavor), hasLength(1));
    expect((await ctx.repo.cuentas.deudaPendientePorReserva())[reserva.id],
        isNull);

    // El sobrante no es una línea suelta: se cuenta dentro del mismo pago.
    final pago = (await ctx.repo.cuentas.historialPagos(huesped.id)).single;
    expect(pago.montoEfectivo, 40);
    expect(pago.montoFavor, 0);
    expect(pago.generados, hasLength(1));
    expect(pago.generados.single.monto, 15);
    expect(pago.totalGenerado, 15);
    expect(pago.totalADeudas, 25);
    final favor = resumen.cuentas.singleWhere((c) => c.esFavor);
    expect(favor.pagoId, pago.id);
    expect(favor.referencia, pago.referencia);
  });

  test('un segundo check-in no duplica el cargo ni el pago', () async {
    final ctx = await preparar('hostel_cuentas_2_');
    final huesped = await titular(ctx.repo, 'V-99999999');
    final ahora = DateTime.now();
    final reserva = await ctx.repo.crearEstancia(
      habitacionId: ctx.habId,
      fechaIngreso: ahora,
      fechaSalida: ahora.add(const Duration(days: 1)),
      titular: huesped,
      capacidadMax: 2,
      ocupar: true,
      pago: const PagoCheckin(
        metodo: MetodoPago.efectivo,
        montoRecibido: 10,
      ),
    );
    await ctx.repo.realizarCheckIn(
      reserva.id,
      pago: const PagoCheckin(
        metodo: MetodoPago.efectivo,
        montoRecibido: 10,
      ),
    );

    final cuentas = await ctx.repo.cuentas.listar(huespedId: huesped.id);
    expect(cuentas.where((c) => c.esDeuda), hasLength(1));
    expect(cuentas.where((c) => c.esFavor), isEmpty);
    expect(await ctx.repo.cuentas.historialPagos(huesped.id), hasLength(1));
    expect((await ctx.repo.cuentas.deudaPendientePorReserva())[reserva.id], 15);
  });

  test('el saldo a favor anterior se aplica al check-in', () async {
    final ctx = await preparar('hostel_cuentas_favor_');
    final huesped = await titular(ctx.repo, 'V-55555555');
    await ctx.repo.cuentas.agregar(
      huespedId: huesped.id,
      tipo: CuentaTipo.favor,
      monto: 20,
      descripcion: 'Saldo a favor',
    );
    final ahora = DateTime.now();
    final reserva = await ctx.repo.crearEstancia(
      habitacionId: ctx.habId,
      fechaIngreso: ahora,
      fechaSalida: ahora.add(const Duration(days: 1)),
      titular: huesped,
      capacidadMax: 2,
      ocupar: true,
      pago: const PagoCheckin(
        metodo: MetodoPago.efectivo,
        montoRecibido: 5,
        usarSaldoFavor: true,
      ),
    );

    final actual = await ctx.repo.cuentas.resumenPorReserva(
      reserva.id,
      huesped.id,
    );
    expect(actual.deuda, 0);
    expect(actual.saldo, 0);
    final pagos = await ctx.repo.cuentas.historialPagos(huesped.id);
    expect(pagos.single.monto, 25);
    expect(pagos.single.montoEfectivo, 5);
    expect(pagos.single.montoFavor, 20);
    expect(pagos.single.totalFavorUsado, 20);
    expect(pagos.single.aplicaciones.length, greaterThanOrEqualTo(2));
    expect(
      pagos.single.aplicaciones.any((a) => a.esFavor && a.monto == 20),
      isTrue,
    );
    final pendientes = await ctx.repo.cuentas.pendientesPorHuesped(
      huesped.id,
      excluirReservaId: reserva.id,
    );
    expect(pendientes, isEmpty);
  });

  test('la deuda anterior se refleja en la estancia actual', () async {
    final ctx = await preparar('hostel_cuentas_deuda_');
    final huesped = await titular(ctx.repo, 'V-66666666');
    await ctx.repo.cuentas.agregar(
      huespedId: huesped.id,
      tipo: CuentaTipo.deuda,
      monto: 10,
      descripcion: 'Lavandería',
    );
    final ahora = DateTime.now();
    final reserva = await ctx.repo.crearEstancia(
      habitacionId: ctx.habId,
      fechaIngreso: ahora,
      fechaSalida: ahora.add(const Duration(days: 1)),
      titular: huesped,
      capacidadMax: 2,
      ocupar: true,
      pago: const PagoCheckin(
        metodo: MetodoPago.efectivo,
        montoRecibido: 25,
      ),
    );

    final actual = await ctx.repo.cuentas.resumenPorReserva(
      reserva.id,
      huesped.id,
    );
    expect(actual.saldo, 10);
    expect(
      actual.cuentas
          .any((c) => c.esDeuda && c.descripcion.contains('Pendiente de día')),
      isTrue,
    );
    expect((await ctx.repo.cuentas.deudaPendientePorReserva())[reserva.id], 10);
  });

  test('el check-in puede pagar varias deudas seleccionadas', () async {
    final ctx = await preparar('hostel_cuentas_deuda_paga_');
    final huesped = await titular(ctx.repo, 'V-77777777');
    final deudaId = await ctx.repo.cuentas.agregar(
      huespedId: huesped.id,
      tipo: CuentaTipo.deuda,
      monto: 10,
      descripcion: 'Lavandería',
    );
    final ahora = DateTime.now();
    final reserva = await ctx.repo.crearEstancia(
      habitacionId: ctx.habId,
      fechaIngreso: ahora,
      fechaSalida: ahora.add(const Duration(days: 1)),
      titular: huesped,
      capacidadMax: 2,
      ocupar: true,
      pago: PagoCheckin(
        metodo: MetodoPago.efectivo,
        montoRecibido: 35,
        cuentaIds: [deudaId],
      ),
    );

    final actual = await ctx.repo.cuentas.resumenPorReserva(
      reserva.id,
      huesped.id,
    );
    expect(actual.saldo, 0);
    final pagos = await ctx.repo.cuentas.historialPagos(huesped.id);
    expect(pagos.single.aplicaciones.length, 2);
    expect((await ctx.repo.cuentas.deudaPendientePorReserva())[reserva.id],
        isNull);
  });

  test('pagar una deuda desde la lista cierra la cuenta con pago exacto',
      () async {
    final ctx = await preparar('hostel_pagar_exacto_');
    final huesped = await titular(ctx.repo, 'V-88888888');
    final cuentaId = await ctx.repo.cuentas.agregar(
      huespedId: huesped.id,
      tipo: CuentaTipo.deuda,
      monto: 25,
      descripcion: 'Lavandería',
    );

    await ctx.repo.cuentas.pagarCuenta(
      cuentaId: cuentaId,
      pago: const PagoCheckin(
        metodo: MetodoPago.efectivo,
        montoRecibido: 25,
      ),
    );

    final resumen = await ctx.repo.cuentas.resumen(huesped.id);
    expect(resumen.deuda, 0);
    expect(resumen.favor, 0);
    expect(resumen.saldo, 0);
    expect(
        resumen.cuentas.firstWhere((c) => c.id == cuentaId).pendiente, isFalse);
    final pagos = await ctx.repo.cuentas.historialPagos(huesped.id);
    expect(pagos.single.aplicaciones.single.cuentaId, cuentaId);
  });

  test('pago incompleto conserva el importe original', () async {
    final ctx = await preparar('hostel_pagar_parcial_');
    final huesped = await titular(ctx.repo, 'V-10101010');
    final cuentaId = await ctx.repo.cuentas.agregar(
      huespedId: huesped.id,
      tipo: CuentaTipo.deuda,
      monto: 25,
      descripcion: 'Lavandería',
    );

    await ctx.repo.cuentas.pagarCuenta(
      cuentaId: cuentaId,
      pago: const PagoCheckin(
        metodo: MetodoPago.efectivo,
        montoRecibido: 10,
      ),
    );

    final resumen = await ctx.repo.cuentas.resumen(huesped.id);
    expect(resumen.saldo, 15);
    final cuenta = resumen.cuentas.firstWhere((c) => c.id == cuentaId);
    expect(cuenta.pendiente, isTrue);
    expect(cuenta.montoOriginal, 25);
    expect(cuenta.saldoPendiente, 15);
  });

  test('pago mayor deja el exceso como saldo a favor', () async {
    final ctx = await preparar('hostel_pagar_exceso_');
    final huesped = await titular(ctx.repo, 'V-20202020');
    final cuentaId = await ctx.repo.cuentas.agregar(
      huespedId: huesped.id,
      tipo: CuentaTipo.deuda,
      monto: 25,
      descripcion: 'Lavandería',
    );

    await ctx.repo.cuentas.pagarCuenta(
      cuentaId: cuentaId,
      pago: const PagoCheckin(
        metodo: MetodoPago.efectivo,
        montoRecibido: 30,
      ),
    );

    final resumen = await ctx.repo.cuentas.resumen(huesped.id);
    expect(resumen.deuda, 0);
    expect(resumen.favor, 5);
    expect(resumen.saldo, -5);
    expect(
        resumen.cuentas.firstWhere((c) => c.id == cuentaId).pendiente, isFalse);
    expect(
      resumen.cuentas.any((c) =>
          c.esFavor && c.descripcion.contains('Saldo a favor') && c.monto == 5),
      isTrue,
    );
  });

  test('varios pagos parciales se acumulan hasta saldar la deuda', () async {
    final ctx = await preparar('hostel_pagar_varios_');
    final huesped = await titular(ctx.repo, 'V-30303030');
    final cuentaId = await ctx.repo.cuentas.agregar(
      huespedId: huesped.id,
      tipo: CuentaTipo.deuda,
      monto: 25,
      descripcion: 'Lavandería',
    );

    for (final monto in [10.0, 10.0, 5.0]) {
      await ctx.repo.cuentas.pagarCuenta(
        cuentaId: cuentaId,
        pago: PagoCheckin(
          metodo: MetodoPago.efectivo,
          montoRecibido: monto,
        ),
      );
    }

    final resumen = await ctx.repo.cuentas.resumen(huesped.id);
    expect(resumen.saldo, 0);
    expect(resumen.deuda, 0);
    expect(
        resumen.cuentas.firstWhere((c) => c.id == cuentaId).pendiente, isFalse);
    expect(resumen.cuentas.where((c) => c.esFavor), isEmpty);
    expect(await ctx.repo.cuentas.historialPagos(huesped.id), hasLength(3));
  });

  test('una BD vieja migra a libro sin perder cuentas ni pagos', () async {
    SqliteDbBackend.initFFI();
    final dir = await Directory.systemTemp.createTemp('hostel_migracion_');
    final ruta = '${dir.path}/lycoris_vieja.db';
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    final vieja = await openDatabase(ruta, version: 1);
    await vieja.execute('''
      CREATE TABLE tipos_habitacion (
        id INTEGER PRIMARY KEY AUTOINCREMENT, nombre TEXT, capacidad INTEGER
      )
    ''');
    await vieja.execute('''
      CREATE TABLE habitaciones (
        id INTEGER PRIMARY KEY AUTOINCREMENT, numero TEXT, tipo_id INTEGER
      )
    ''');
    await vieja.execute('''
      CREATE TABLE hosteleria_huespedes (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        nombre TEXT, apellido TEXT, tipo_documento TEXT,
        numero_documento TEXT, cedula TEXT
      )
    ''');
    await vieja.execute('''
      CREATE TABLE hosteleria_reservas (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        habitacion_id INTEGER, huesped_id INTEGER,
        fecha_inicio TEXT, fecha_fin TEXT, estado TEXT
      )
    ''');
    await vieja.execute('''
      CREATE TABLE hosteleria_cuentas (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        huesped_id INTEGER NOT NULL, reserva_id INTEGER,
        tipo TEXT NOT NULL DEFAULT 'deuda', descripcion TEXT NOT NULL,
        monto REAL NOT NULL DEFAULT 0,
        estado TEXT NOT NULL DEFAULT 'pendiente',
        creado_en TEXT, pagado_en TEXT
      )
    ''');
    await vieja.execute('''
      CREATE TABLE hosteleria_pagos (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        huesped_id INTEGER NOT NULL, reserva_id INTEGER,
        metodo TEXT NOT NULL, monto REAL NOT NULL DEFAULT 0,
        creado_en TEXT, notas TEXT
      )
    ''');
    await vieja.insert('hosteleria_huespedes', {
      'id': 1,
      'nombre': 'Ana',
      'tipo_documento': 'cedula',
      'numero_documento': 'V-40404040',
    });
    await vieja.insert('hosteleria_cuentas', {
      'huesped_id': 1,
      'tipo': 'deuda',
      'descripcion': 'Habitación 02 · Noche',
      'monto': 10,
      'estado': 'pendiente',
      'creado_en': DateTime.now().toIso8601String(),
    });
    await vieja.insert('hosteleria_pagos', {
      'huesped_id': 1,
      'metodo': 'efectivo',
      'monto': 10,
      'creado_en': DateTime.now().toIso8601String(),
    });
    await vieja.close();

    final backend = SqliteDbBackend(ruta);
    addTearDown(() async {
      try {
        await backend.db.close();
      } catch (_) {
        // open() falló antes de asignar la base; no hay nada que cerrar.
      }
    });
    await backend.open();
    final repo = HosteleriaRepository(backend);

    final columnasCuenta =
        await backend.db.rawQuery('PRAGMA table_info(hosteleria_cuentas)');
    final columnasPago =
        await backend.db.rawQuery('PRAGMA table_info(hosteleria_pagos)');
    expect(
        columnasCuenta.map((c) => c['name']),
        containsAll(
            ['monto_original', 'monto_pendiente', 'pago_id', 'referencia']));
    expect(columnasPago.map((c) => c['name']),
        containsAll(['monto_efectivo', 'monto_favor', 'referencia']));

    final cuenta = (await repo.cuentas.listar(huespedId: 1)).single;
    expect(cuenta.montoOriginal, 10);
    expect(cuenta.saldoPendiente, 10);
    final pago = (await repo.cuentas.historialPagos(1)).single;
    expect(pago.montoEfectivo, 10);
    expect(pago.montoFavor, 0);
    expect(pago.referencia, startsWith('PAGO-1'));
  });

  test('deuda, abono y traslados comparten clave de vinculación', () {
    CuentaItem item(String descripcion) => CuentaItem(
          id: 1,
          huespedId: 1,
          tipo: CuentaTipo.deuda,
          descripcion: descripcion,
          monto: 10,
          estado: CuentaEstado.pendiente,
          creadoEn: DateTime(2026, 11, 29),
        );

    final cargo = item('Habitación 03 · Noche');
    final abono = item(
      'Pago Efectivo · Habitación 03 · Noche · 2026-11-29T14:16:46.036022',
    );
    expect(abono.claveVinculacion, cargo.claveVinculacion);

    final traslado = item('Pendiente de día 28/11 (cuenta #3) · Lavandería');
    final pagoTraslado = item('Pago cuenta anterior de día 28/11 (cuenta #3)');
    expect(pagoTraslado.claveVinculacion, traslado.claveVinculacion);
    expect(traslado.esTraslado, isTrue);
    expect(abono.esAbono, isTrue);
  });
}
