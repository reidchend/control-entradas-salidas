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
  Future<
      ({
        SqliteDbBackend backend,
        HosteleriaRepository repo,
        int habA,
        int habB,
      })> preparar(String prefijo) async {
    SqliteDbBackend.initFFI();
    final dir = await Directory.systemTemp.createTemp(prefijo);
    final backend = SqliteDbBackend('${dir.path}/lycoris_grupos.db');
    await backend.open();
    addTearDown(() async {
      await backend.db.close();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    await ensureTiposHabitacion(backend);
    await ensureMetodosPago(backend);
    final ahora = DateTime.now().toIso8601String();
    Future<int> crear(String numero) => backend.insert('habitaciones', {
          'numero': numero,
          'piso': 'PB',
          'tipo': 'Matrimonial',
          'tipo_id': 2,
          'activo': 1,
          'estado': 'libre',
          'creado_en': ahora,
        });
    final habA = await crear('01');
    final habB = await crear('02');
    return (
      backend: backend,
      repo: HosteleriaRepository(backend),
      habA: habA,
      habB: habB,
    );
  }

  Future<HostelHuesped> huesped(
    HosteleriaRepository repo,
    String nombre,
    String doc,
  ) =>
      repo.saveHuesped(
        nombre: nombre,
        tipoDocumento: DocumentoTipo.cedula,
        numeroDocumento: doc,
      );

  test('crea un grupo, asigna estancias y calcula el total pendiente',
      () async {
    final ctx = await preparar('hostel_grupo_');
    final grupo = await ctx.repo.crearGrupo(
      nombre: 'Empresa XYZ',
      notas: 'Convenio corporativo',
    );
    expect(grupo.nombre, 'Empresa XYZ');
    expect(grupo.activo, isTrue);

    final ahora = DateTime.now();
    final a = await huesped(ctx.repo, 'Ana', 'V-11111111');
    final b = await huesped(ctx.repo, 'Luis', 'V-22222222');

    final r1 = await ctx.repo.crearEstancia(
      habitacionId: ctx.habA,
      fechaIngreso: ahora,
      fechaSalida: ahora.add(const Duration(days: 1)),
      titular: a,
      capacidadMax: 2,
      ocupar: true,
      grupoId: grupo.id,
    );
    final r2 = await ctx.repo.crearEstancia(
      habitacionId: ctx.habB,
      fechaIngreso: ahora,
      fechaSalida: ahora.add(const Duration(days: 1)),
      titular: b,
      capacidadMax: 2,
      ocupar: true,
      grupoId: grupo.id,
    );

    expect(r1.grupoId, grupo.id);
    expect(r2.grupoId, grupo.id);
    final asignadas = await ctx.repo.getReservasDeGrupo(grupo.id);
    expect(asignadas.map((r) => r.id), containsAll([r1.id, r2.id]));

    final resumenes = await ctx.repo.getGruposResumen();
    final resumen = resumenes.single;
    expect(resumen.grupo.nombre, 'Empresa XYZ');
    expect(resumen.habitaciones, 2);
    expect(resumen.deudaTotal, closeTo(50, 0.005));
    expect(resumen.estancias.every((e) => e.tieneDeuda), isTrue);

    final deudas = await ctx.repo.cuentas.deudasPendientesGrupo(grupo.id);
    expect(deudas, hasLength(2));
    expect(deudas.fold<double>(0, (s, d) => s + d.saldoPendiente),
        closeTo(50, 0.005));
  });

  test('getReservas popula grupoNombre desde la base de datos', () async {
    final ctx = await preparar('hostel_grupo_nombre_');
    final grupo = await ctx.repo.crearGrupo(nombre: 'Empresa ABC');
    final ahora = DateTime.now();
    final a = await huesped(ctx.repo, 'Ana', 'V-40404040');

    final r = await ctx.repo.crearEstancia(
      habitacionId: ctx.habA,
      fechaIngreso: ahora,
      fechaSalida: ahora.add(const Duration(days: 1)),
      titular: a,
      capacidadMax: 2,
      ocupar: true,
      grupoId: grupo.id,
    );

    final reservas = await ctx.repo.getReservas();
    final guardada = reservas.firstWhere((rv) => rv.id == r.id);
    expect(guardada.grupoId, grupo.id);
    expect(guardada.grupoNombre, 'Empresa ABC');
  });

  test('el grupo guarda y devuelve su color de franja', () async {
    final ctx = await preparar('hostel_grupo_color_');
    final grupo = await ctx.repo.crearGrupo(
      nombre: 'Empresa Azul',
      color: '#2196F3',
    );
    expect(grupo.color, '#2196F3');

    // Al editar se puede cambiar el color.
    await ctx.repo.actualizarGrupo(grupo.id, color: '#E91E63');
    final actualizado = await ctx.repo.getGrupo(grupo.id);
    expect(actualizado!.color, '#E91E63');

    // Color por defecto si no se especifica.
    final porDefecto = await ctx.repo.crearGrupo(nombre: 'Sin color');
    expect(porDefecto.color, '#4CAF50');
  });

  test('el primer huésped es líder y se puede reasignar', () async {
    final ctx = await preparar('hostel_grupo_lider_');
    final grupo = await ctx.repo.crearGrupo(nombre: 'Empresa Líder');
    expect(grupo.liderHuespedId, isNull);

    final ahora = DateTime.now();
    final a = await huesped(ctx.repo, 'Ana', 'V-10101010');
    final b = await huesped(ctx.repo, 'Luis', 'V-20202020');
    final externo = await huesped(ctx.repo, 'Pedro', 'V-30303030');

    await ctx.repo.crearEstancia(
      habitacionId: ctx.habA,
      fechaIngreso: ahora,
      fechaSalida: ahora.add(const Duration(days: 1)),
      titular: a,
      capacidadMax: 2,
      ocupar: true,
      grupoId: grupo.id,
    );
    await ctx.repo.crearEstancia(
      habitacionId: ctx.habB,
      fechaIngreso: ahora,
      fechaSalida: ahora.add(const Duration(days: 1)),
      titular: b,
      capacidadMax: 2,
      ocupar: true,
      grupoId: grupo.id,
    );

    // La primera estancia deja a su titular como líder; la segunda no lo pisa.
    var actual = (await ctx.repo.getGrupo(grupo.id))!;
    expect(actual.liderHuespedId, a.id);
    expect(actual.esLider(a.id), isTrue);

    var resumen = (await ctx.repo.getGrupoResumen(grupo.id))!;
    expect(resumen.tieneLider, isTrue);
    expect(resumen.liderNombre, 'Ana');

    // Reasignar el liderazgo a otro titular del grupo.
    await ctx.repo.asignarLiderGrupo(grupoId: grupo.id, huespedId: b.id);
    actual = (await ctx.repo.getGrupo(grupo.id))!;
    expect(actual.liderHuespedId, b.id);
    resumen = (await ctx.repo.getGrupoResumen(grupo.id))!;
    expect(resumen.liderNombre, 'Luis');

    // Un huésped ajeno al grupo no puede quedar como líder.
    await expectLater(
      ctx.repo.asignarLiderGrupo(grupoId: grupo.id, huespedId: externo.id),
      throwsA(isA<Exception>()),
    );
    expect((await ctx.repo.getGrupo(grupo.id))!.liderHuespedId, b.id);

    // También se puede dejar el grupo sin líder.
    await ctx.repo.asignarLiderGrupo(grupoId: grupo.id, huespedId: null);
    expect((await ctx.repo.getGrupo(grupo.id))!.liderHuespedId, isNull);
    expect((await ctx.repo.getGrupoResumen(grupo.id))!.tieneLider, isFalse);
  });

  test('cobro conjunto distribuye el pago entre las habitaciones', () async {
    final ctx = await preparar('hostel_grupo_cobro_');
    final grupo = await ctx.repo.crearGrupo(nombre: 'Congreso médico');
    final ahora = DateTime.now();
    final a = await huesped(ctx.repo, 'Ana', 'V-33333333');
    final b = await huesped(ctx.repo, 'Luis', 'V-44444444');

    await ctx.repo.crearEstancia(
      habitacionId: ctx.habA,
      fechaIngreso: ahora,
      fechaSalida: ahora.add(const Duration(days: 1)),
      titular: a,
      capacidadMax: 2,
      ocupar: true,
      grupoId: grupo.id,
    );
    await ctx.repo.crearEstancia(
      habitacionId: ctx.habB,
      fechaIngreso: ahora,
      fechaSalida: ahora.add(const Duration(days: 1)),
      titular: b,
      capacidadMax: 2,
      ocupar: true,
      grupoId: grupo.id,
    );

    final deudas = await ctx.repo.cuentas.deudasPendientesGrupo(grupo.id);
    final resultado = await ctx.repo.cuentas.registrarPagoGrupo(
      pago: const PagoCheckin(
        metodo: MetodoPago.efectivo,
        montoRecibido: 50,
      ),
      cuentaIds: deudas.map((d) => d.id).toList(),
      grupoId: grupo.id,
      grupoNombre: grupo.nombre,
    );

    expect(resultado.aplicado, closeTo(50, 0.005));
    expect(resultado.exceso, closeTo(0, 0.005));
    expect(resultado.pagoIds, isNotEmpty);

    final restantes = await ctx.repo.cuentas.deudasPendientesGrupo(grupo.id);
    expect(restantes, isEmpty);
    final resumenA = await ctx.repo.cuentas.resumen(a.id);
    final resumenB = await ctx.repo.cuentas.resumen(b.id);
    expect(resumenA.saldo, closeTo(0, 0.005));
    expect(resumenB.saldo, closeTo(0, 0.005));

    // Cada huésped tiene su propio pago, pero comparten la referencia de grupo.
    final pagosA = await ctx.repo.cuentas.historialPagos(a.id);
    final pagosB = await ctx.repo.cuentas.historialPagos(b.id);
    expect(pagosA, hasLength(1));
    expect(pagosB, hasLength(1));
    expect(pagosA.single.referencia, startsWith('PAGO-GRUPO'));
    expect(pagosB.single.referencia, startsWith('PAGO-GRUPO'));
    expect(pagosA.single.referencia, contains('Congreso médico'));
    expect(pagosB.single.referencia, contains('Congreso médico'));
  });

  test('cobro de una sola habitación deja las demás pendientes', () async {
    final ctx = await preparar('hostel_grupo_individual_');
    final grupo = await ctx.repo.crearGrupo(nombre: 'Empresa ABC');
    final ahora = DateTime.now();
    final a = await huesped(ctx.repo, 'Ana', 'V-55555555');
    final b = await huesped(ctx.repo, 'Luis', 'V-66666666');

    final r1 = await ctx.repo.crearEstancia(
      habitacionId: ctx.habA,
      fechaIngreso: ahora,
      fechaSalida: ahora.add(const Duration(days: 1)),
      titular: a,
      capacidadMax: 2,
      ocupar: true,
      grupoId: grupo.id,
    );
    await ctx.repo.crearEstancia(
      habitacionId: ctx.habB,
      fechaIngreso: ahora,
      fechaSalida: ahora.add(const Duration(days: 1)),
      titular: b,
      capacidadMax: 2,
      ocupar: true,
      grupoId: grupo.id,
    );

    final deudas = await ctx.repo.cuentas.deudasPendientesGrupo(grupo.id);
    final soloPrimera =
        deudas.where((d) => d.reservaId == r1.id).map((d) => d.id).toList();
    expect(soloPrimera, hasLength(1));

    final resultado = await ctx.repo.cuentas.registrarPagoGrupo(
      pago: const PagoCheckin(
        metodo: MetodoPago.efectivo,
        montoRecibido: 25,
      ),
      cuentaIds: soloPrimera,
      grupoId: grupo.id,
      grupoNombre: grupo.nombre,
    );
    expect(resultado.aplicado, closeTo(25, 0.005));

    final restantes = await ctx.repo.cuentas.deudasPendientesGrupo(grupo.id);
    expect(restantes, hasLength(1));
    expect(restantes.single.reservaId, isNot(r1.id));
    expect((await ctx.repo.cuentas.resumen(a.id)).saldo, closeTo(0, 0.005));
    expect((await ctx.repo.cuentas.resumen(b.id)).saldo, closeTo(25, 0.005));
  });

  test('el sobrante del cobro conjunto queda a favor', () async {
    final ctx = await preparar('hostel_grupo_exceso_');
    final grupo = await ctx.repo.crearGrupo(nombre: 'Evento');
    final ahora = DateTime.now();
    final a = await huesped(ctx.repo, 'Ana', 'V-77777777');

    await ctx.repo.crearEstancia(
      habitacionId: ctx.habA,
      fechaIngreso: ahora,
      fechaSalida: ahora.add(const Duration(days: 1)),
      titular: a,
      capacidadMax: 2,
      ocupar: true,
      grupoId: grupo.id,
    );

    final deudas = await ctx.repo.cuentas.deudasPendientesGrupo(grupo.id);
    final resultado = await ctx.repo.cuentas.registrarPagoGrupo(
      pago: const PagoCheckin(
        metodo: MetodoPago.efectivo,
        montoRecibido: 40,
      ),
      cuentaIds: deudas.map((d) => d.id).toList(),
      grupoId: grupo.id,
      grupoNombre: grupo.nombre,
    );
    expect(resultado.aplicado, closeTo(25, 0.005));
    expect(resultado.exceso, closeTo(15, 0.005));

    final resumen = await ctx.repo.cuentas.resumen(a.id);
    expect(resumen.deuda, closeTo(0, 0.005));
    expect(resumen.favor, closeTo(15, 0.005));
    expect(resumen.cuentas.any((c) => c.esFavor), isTrue);
  });

  test('archivar un grupo libera sus estancias sin borrarlas', () async {
    final ctx = await preparar('hostel_grupo_archivar_');
    final grupo = await ctx.repo.crearGrupo(nombre: 'Temporal');
    final ahora = DateTime.now();
    final a = await huesped(ctx.repo, 'Ana', 'V-88888888');
    final reserva = await ctx.repo.crearEstancia(
      habitacionId: ctx.habA,
      fechaIngreso: ahora,
      fechaSalida: ahora.add(const Duration(days: 1)),
      titular: a,
      capacidadMax: 2,
      ocupar: true,
      grupoId: grupo.id,
    );

    await ctx.repo.archivarGrupo(grupo.id);

    expect(await ctx.repo.getGrupos(), isEmpty);
    expect(await ctx.repo.getReservasDeGrupo(grupo.id), isEmpty);
    final actual =
        (await ctx.repo.getReservas()).firstWhere((r) => r.id == reserva.id);
    expect(actual.grupoId, isNull);
    // La estancia sigue existiendo y conserva su deuda.
    expect((await ctx.repo.cuentas.resumen(a.id)).deuda, closeTo(25, 0.005));
  });

  test('una BD vieja agrega la tabla de grupos y la columna grupo_id',
      () async {
    SqliteDbBackend.initFFI();
    final dir = await Directory.systemTemp.createTemp('hostel_grupo_migra_');
    final ruta = '${dir.path}/lycoris_sin_grupos.db';
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    // Base con el esquema anterior a los grupos.
    final vieja = await openDatabase(ruta, version: 1);
    await vieja.execute(
      'CREATE TABLE tipos_habitacion ('
      'id INTEGER PRIMARY KEY AUTOINCREMENT, nombre TEXT, capacidad INTEGER)',
    );
    await vieja.execute(
      'CREATE TABLE habitaciones ('
      'id INTEGER PRIMARY KEY AUTOINCREMENT, numero TEXT, tipo_id INTEGER)',
    );
    await vieja.execute(
      'CREATE TABLE hosteleria_huespedes ('
      'id INTEGER PRIMARY KEY AUTOINCREMENT, nombre TEXT, apellido TEXT, '
      'tipo_documento TEXT, numero_documento TEXT, cedula TEXT)',
    );
    await vieja.execute(
      'CREATE TABLE hosteleria_reservas ('
      'id INTEGER PRIMARY KEY AUTOINCREMENT, habitacion_id INTEGER, '
      'huesped_id INTEGER, fecha_inicio TEXT, fecha_fin TEXT, estado TEXT)',
    );
    await vieja.execute(
      'CREATE TABLE hosteleria_cuentas ('
      'id INTEGER PRIMARY KEY AUTOINCREMENT, huesped_id INTEGER NOT NULL, '
      'reserva_id INTEGER, tipo TEXT NOT NULL DEFAULT \'deuda\', '
      'descripcion TEXT NOT NULL, monto REAL NOT NULL DEFAULT 0, '
      'estado TEXT NOT NULL DEFAULT \'pendiente\', creado_en TEXT, '
      'pagado_en TEXT)',
    );
    await vieja.execute(
      'CREATE TABLE hosteleria_pagos ('
      'id INTEGER PRIMARY KEY AUTOINCREMENT, huesped_id INTEGER NOT NULL, '
      'reserva_id INTEGER, metodo TEXT NOT NULL, '
      'monto REAL NOT NULL DEFAULT 0, creado_en TEXT, notas TEXT)',
    );
    // Grupo con el esquema anterior al líder.
    await vieja.execute(
      'CREATE TABLE hosteleria_grupos ('
      'id INTEGER PRIMARY KEY AUTOINCREMENT, nombre TEXT NOT NULL, notas TEXT, '
      'activo INTEGER DEFAULT 1, creado_en TEXT, updated_at TEXT)',
    );
    await vieja.close();

    final backend = SqliteDbBackend(ruta);
    addTearDown(() async {
      try {
        await backend.db.close();
      } catch (_) {}
    });
    await backend.open();

    final tablas = await backend.db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' "
      "AND name = 'hosteleria_grupos'",
    );
    expect(tablas, isNotEmpty);
    final columnas =
        await backend.db.rawQuery('PRAGMA table_info(hosteleria_reservas)');
    expect(columnas.map((c) => c['name']), contains('grupo_id'));
    final columnasGrupo =
        await backend.db.rawQuery('PRAGMA table_info(hosteleria_grupos)');
    expect(columnasGrupo.map((c) => c['name']), contains('lider_huesped_id'));
    expect(columnasGrupo.map((c) => c['name']), contains('color'));

    final repo = HosteleriaRepository(backend);
    final grupo = await repo.crearGrupo(nombre: 'Migrado');
    expect(grupo.id, greaterThan(0));
    expect(await repo.getGrupos(), hasLength(1));
  });

  test('los importes de grupo se cobran sin duplicar deudas', () async {
    final ctx = await preparar('hostel_grupo_sin_duplicar_');
    final grupo = await ctx.repo.crearGrupo(nombre: 'Duplicados');
    final ahora = DateTime.now();
    final a = await huesped(ctx.repo, 'Ana', 'V-99999999');

    final r = await ctx.repo.crearEstancia(
      habitacionId: ctx.habA,
      fechaIngreso: ahora,
      fechaSalida: ahora.add(const Duration(days: 1)),
      titular: a,
      capacidadMax: 2,
      ocupar: true,
      grupoId: grupo.id,
    );

    final deudas = await ctx.repo.cuentas.deudasPendientesGrupo(grupo.id);
    await ctx.repo.cuentas.registrarPagoGrupo(
      pago: const PagoCheckin(
        metodo: MetodoPago.efectivo,
        montoRecibido: 25,
      ),
      cuentaIds: deudas.map((d) => d.id).toList(),
      grupoId: grupo.id,
      grupoNombre: grupo.nombre,
    );

    // Cobrar de nuevo no debe encontrar la deuda ya pagada.
    await expectLater(
      ctx.repo.cuentas.registrarPagoGrupo(
        pago: const PagoCheckin(
          metodo: MetodoPago.efectivo,
          montoRecibido: 25,
        ),
        cuentaIds: deudas.map((d) => d.id).toList(),
        grupoId: grupo.id,
      ),
      throwsA(isA<StateError>()),
    );

    final cuentas = await ctx.repo.cuentas.listar(huespedId: a.id);
    expect(cuentas.where((c) => c.esDeuda), hasLength(1));
    expect(cuentas.where((c) => c.esFavor), isEmpty);
    expect(cuentas.single.tipo, CuentaTipo.deuda);
    expect(cuentas.single.pendiente, isFalse);
    expect((await ctx.repo.cuentas.deudaPendientePorReserva())[r.id], isNull);
  });
}
