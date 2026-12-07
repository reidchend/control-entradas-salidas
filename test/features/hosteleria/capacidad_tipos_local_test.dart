import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:control_entradas_salidas/core/models/pos_models.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_sqlite_backend.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_sqlite_seed.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hosteleria_repository.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/metodo_pago_models.dart';

void main() {
  test('Habitacion.fromMap usa la capacidad del JOIN con tipos_habitacion', () {
    final hab = Habitacion.fromMap({
      'id': 1,
      'numero': '02',
      'piso': 'PB',
      'tipo': 'Matrimonial',
      'tipo_display': 'Matrimonial',
      'tipo_id': 2,
      'capacidad': 2,
      'activo': 1,
    });

    expect(hab.capacidad, 2);
    expect(hab.maxPersonas, 2);
  });

  test('la BD local siembra tipos y el repo devuelve su capacidad', () async {
    SqliteDbBackend.initFFI();
    final dir = await Directory.systemTemp.createTemp('hostel_capacidad_');
    final backend = SqliteDbBackend('${dir.path}/lycoris_test.db');
    await backend.open();
    addTearDown(() async {
      await backend.db.close();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    await ensureTiposHabitacion(backend);
    final ahora = DateTime.now().toIso8601String();
    await backend.insert('habitaciones', {
      'numero': '02',
      'piso': 'PB',
      'tipo': 'Matrimonial',
      'tipo_id': 2,
      'activo': 1,
      'estado': 'libre',
      'creado_en': ahora,
    });
    await backend.insert('habitaciones', {
      'numero': '35',
      'piso': 'P2',
      'tipo': 'Quintuple',
      'tipo_id': 6,
      'activo': 1,
      'estado': 'libre',
      'creado_en': ahora,
    });

    final habs = await HosteleriaRepository(backend).getHabitaciones();
    final matrimonial = habs.firstWhere((h) => h.numero == '02');
    final quintuple = habs.firstWhere((h) => h.numero == '35');

    expect(matrimonial.tipo, 'Matrimonial');
    expect(matrimonial.capacidad, 2);
    expect(matrimonial.maxPersonas, 2);
    expect(matrimonial.costo, 25);
    expect(quintuple.tipo, 'Quintuple');
    expect(quintuple.capacidad, 5);
    expect(quintuple.maxPersonas, 5);
  });

  test('la BD local siembra el catálogo completo de métodos de pago', () async {
    SqliteDbBackend.initFFI();
    final dir = await Directory.systemTemp.createTemp('hostel_metodos_');
    final backend = SqliteDbBackend('${dir.path}/lycoris_metodos.db');
    await backend.open();
    addTearDown(() async {
      await backend.db.close();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    await ensureMetodosPago(backend);
    final metodos = await HosteleriaRepository(backend).cuentas.metodosPago();
    expect(metodos, hasLength(MetodoPago.catalogo.length));
    expect(
      metodos.map((m) => m.codigo),
      containsAll(MetodoPago.catalogo.map((m) => m.codigo)),
    );
    final efectivo =
        metodos.singleWhere((m) => m.codigo == MetodoPago.efectivo);
    expect(efectivo.requiereMontoRecibido, isTrue);
    final zelle = metodos.singleWhere((m) => m.codigo == MetodoPago.zelle);
    expect(zelle.esBs, isFalse);
    final pagoMovil =
        metodos.singleWhere((m) => m.codigo == MetodoPago.pagoMovilBs);
    expect(pagoMovil.esBs, isTrue);
    expect(pagoMovil.requisitos, contains(MetodoPagoRequisito.telefono));

    // Es idempotente: una segunda siembra no duplica filas.
    expect(await ensureMetodosPago(backend), 0);
    expect(await backend.executeSql('SELECT id FROM hosteleria_metodos_pago'),
        hasLength(MetodoPago.catalogo.length));
  });

  test('la tasa de cambio local se guarda y se lee', () async {
    SqliteDbBackend.initFFI();
    final dir = await Directory.systemTemp.createTemp('hostel_tasa_');
    final backend = SqliteDbBackend('${dir.path}/lycoris_tasa.db');
    await backend.open();
    addTearDown(() async {
      await backend.db.close();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    final repo = HosteleriaRepository(backend).cuentas;
    expect(await repo.tasaCambio(), 0);
    await repo.guardarTasaCambio(36.5432);
    expect(await repo.tasaCambio(), closeTo(36.5432, 0.00001));
    expect(await repo.tasaCambioActualizadaEn(), isNotEmpty);
  });
}
