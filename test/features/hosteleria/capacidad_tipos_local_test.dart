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

  test('la BD local siembra Efectivo con su requisito de monto recibido',
      () async {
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
    expect(metodos, hasLength(1));
    expect(metodos.single.codigo, MetodoPago.efectivo);
    expect(metodos.single.requiereMontoRecibido, isTrue);
  });
}
