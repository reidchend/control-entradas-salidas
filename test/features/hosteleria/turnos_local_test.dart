import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:control_entradas_salidas/core/models/pos_cierre_models.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_cuentas_repository.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_sqlite_backend.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_turno_models.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_turnos_repository.dart';

void main() {
  Future<
      ({
        SqliteDbBackend backend,
        HostelTurnosRepository repo,
        int u1,
        int u2,
      })> preparar(String prefijo) async {
    SqliteDbBackend.initFFI();
    final dir = await Directory.systemTemp.createTemp(prefijo);
    final backend = SqliteDbBackend('${dir.path}/lycoris_turnos.db');
    await backend.open();
    addTearDown(() async {
      HostelTurnoSesion.limpiar();
      await backend.db.close();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    final ahora = DateTime.now().toIso8601String();
    Future<int> usuario(String nombre) => backend.insert('hosteleria_usuarios', {
          'nombre': nombre,
          'activo': 1,
          'creado_en': ahora,
        });
    final u1 = await usuario('Ana');
    final u2 = await usuario('Luis');
    return (
      backend: backend,
      repo: HostelTurnosRepository(backend),
      u1: u1,
      u2: u2,
    );
  }

  test('abre un único turno y registra al aperturista como participante',
      () async {
    final ctx = await preparar('hostel_turno_abrir_');
    expect(await ctx.repo.disponible(), isTrue);

    final id = await ctx.repo.abrirTurno(ctx.u1, cajaInicial: 100);
    final abierto = await ctx.repo.getTurnoAbiertoDetalle();

    expect(abierto, isNotNull);
    expect(abierto!.id, id);
    expect(abierto.aperturistaNombre, 'Ana');
    expect(abierto.sesion.cajaInicial, 100);
    expect(abierto.participantes, hasLength(1));
    expect(abierto.participantes.single.usuarioId, ctx.u1);
    expect(abierto.participantes.single.esAperturista, isTrue);
    expect(abierto.participantes.single.enTurno, isTrue);
    expect(abierto.usuariosEnTurno, {ctx.u1});

    // Un segundo turno abierto está prohibido.
    await expectLater(
      ctx.repo.abrirTurno(ctx.u2),
      throwsA(isA<Exception>()),
    );
    expect((await ctx.repo.getTurnoAbierto())!.id, id);
  });

  test('une y saca participantes sin cerrar el turno', () async {
    final ctx = await preparar('hostel_turno_unir_');
    final id = await ctx.repo.abrirTurno(ctx.u1);

    await ctx.repo.unirseATurno(id, ctx.u2);
    var partes = await ctx.repo.getParticipantes(id);
    expect(partes, hasLength(2));
    expect(
      partes.firstWhere((p) => p.usuarioId == ctx.u2).enTurno,
      isTrue,
    );

    await ctx.repo.salirTurno(id, ctx.u2);
    partes = await ctx.repo.getParticipantes(id);
    expect(
      partes.firstWhere((p) => p.usuarioId == ctx.u2).enTurno,
      isFalse,
    );
    // El turno sigue abierto.
    expect(await ctx.repo.sesionAbierta(id), isTrue);

    // Reincorporarse limpia la salida (idempotente).
    await ctx.repo.unirseATurno(id, ctx.u2);
    await ctx.repo.tocarParticipante(id, ctx.u2);
    partes = await ctx.repo.getParticipantes(id);
    final luis = partes.firstWhere((p) => p.usuarioId == ctx.u2);
    expect(luis.enTurno, isTrue);
    expect(luis.enLinea, isTrue);
  });

  test('el cierre suma solo los cobros del turno y queda persistido', () async {
    final ctx = await preparar('hostel_turno_cierre_');
    final id = await ctx.repo.abrirTurno(ctx.u1, cajaInicial: 50);
    await ctx.repo.unirseATurno(id, ctx.u2);

    final ahora = DateTime.now().toIso8601String();
    Future<void> pago(int? sesion, int? usuario, double monto) =>
        ctx.backend.insert('hosteleria_pagos', {
          'huesped_id': 1,
          'sesion_id': sesion,
          'usuario_id': usuario,
          'metodo': 'efectivo',
          'monto': monto,
          'monto_efectivo': monto,
          'monto_favor': 0,
          'creado_en': ahora,
        });
    await pago(id, ctx.u1, 30);
    await pago(id, ctx.u2, 20);
    // Cobro de otro turno/viejo: no debe entrar al corte.
    await pago(null, null, 999);

    final cierre = await ctx.repo.generarCierre(
      id,
      cerradoPorId: ctx.u1,
      cerradoPorNombre: 'Ana',
    );
    expect(cierre.totalVentas, 50);
    expect(cierre.cajaInicial, 50);
    expect(cierre.cajaFinal, 100);
    expect(cierre.reporteSimple.lineas, hasLength(1));
    expect(cierre.reporteSimple.lineas.single.cantidad, 2);
    expect(cierre.reporteSimple.porUsuario, hasLength(2));
    expect(
      cierre.reporteSimple.porUsuario
          .firstWhere((u) => u.usuarioId == ctx.u2)
          .total,
      20,
    );

    await ctx.repo.finalizarCierreYTurno(cierre);

    expect(await ctx.repo.getTurnoAbierto(), isNull);
    expect(await ctx.repo.sesionAbierta(id), isFalse);
    final guardado = await ctx.repo.getCierre(id);
    expect(guardado, isNotNull);
    expect(guardado!.totalVentas, 50);
    expect(guardado.cajaFinal, 100);
    expect(guardado.cerradoPorNombre, 'Ana');

    // El cierre no se puede duplicar.
    await expectLater(
      ctx.repo.finalizarCierreYTurno(cierre),
      throwsA(isA<Exception>()),
    );

    final cerrados = await ctx.repo.getSesiones();
    final resumen = cerrados.firstWhere((t) => t.sesion.id == id);
    expect(resumen.sesion.cerradaEn, isNotNull);
    expect(resumen.totalCobrado, 50);
    expect(resumen.usuarioNombre, 'Ana');
  });

  test('solo el aperturista puede cerrar el turno', () async {
    final ctx = await preparar('hostel_turno_permiso_');
    final id = await ctx.repo.abrirTurno(ctx.u1);
    await ctx.repo.unirseATurno(id, ctx.u2);

    final cierre = await ctx.repo.generarCierre(id);
    // Simula que el participante intenta cerrar en nombre del aperturista.
    final ajeno = CierreCaja(
      sesionId: cierre.sesionId,
      usuarioId: ctx.u2,
      usuarioNombre: cierre.usuarioNombre,
      abiertaEn: cierre.abiertaEn,
      cerradaEn: cierre.cerradaEn,
      cajaInicial: cierre.cajaInicial,
      totalVentas: cierre.totalVentas,
      cajaFinal: cierre.cajaFinal,
      reporteSimple: cierre.reporteSimple,
      reporteDetallado: cierre.reporteDetallado,
      syncUuid: cierre.syncUuid,
      cerradoPorId: ctx.u2,
      cerradoPorNombre: 'Luis',
    );
    await expectLater(
      ctx.repo.finalizarCierreYTurno(ajeno),
      throwsA(isA<Exception>()),
    );
    expect(await ctx.repo.sesionAbierta(id), isTrue);
  });

  test('los cobros se etiquetan con el turno y operador activos', () async {
    final ctx = await preparar('hostel_turno_etiqueta_');
    final id = await ctx.repo.abrirTurno(ctx.u1);
    final ahora = DateTime.now().toIso8601String();
    final huesped = await ctx.backend.insert('hosteleria_huespedes', {
      'nombre': 'Cliente',
      'creado_en': ahora,
    });
    await ctx.backend.insert('hosteleria_cuentas', {
      'huesped_id': huesped,
      'tipo': 'favor',
      'descripcion': 'Saldo a favor',
      'monto': 40,
      'monto_original': 40,
      'monto_pendiente': 40,
      'estado': 'pendiente',
      'creado_en': ahora,
    });

    HostelTurnoSesion.activar(sesion: id, usuario: ctx.u1);
    await HostelCuentasRepository(ctx.backend).entregarSaldoAFavor(
      huespedId: huesped,
      monto: 15,
    );

    final pagos = await ctx.backend.executeSql(
      'SELECT sesion_id, usuario_id FROM hosteleria_pagos',
    );
    expect(pagos, hasLength(1));
    expect(pagos.single['sesion_id'], id);
    expect(pagos.single['usuario_id'], ctx.u1);
  });
}
