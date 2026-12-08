import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:control_entradas_salidas/features/hosteleria/data/hostel_sqlite_backend.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hosteleria_repository.dart';

void main() {
  test('moverReserva cambia de habitación y evita choques de fechas', () async {
    SqliteDbBackend.initFFI();
    final dir = await Directory.systemTemp.createTemp('hostel_mover_');
    final backend = SqliteDbBackend('${dir.path}/lycoris_mover.db');
    await backend.open();
    addTearDown(() async {
      await backend.db.close();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    final repo = HosteleriaRepository(backend);
    final ahora = DateTime.now();
    final ingreso = DateTime(ahora.year, ahora.month, ahora.day);
    final salida = ingreso.add(const Duration(days: 1));
    final creado = ahora.toIso8601String();

    Future<int> crearHabitacion(String numero) =>
        backend.insert('habitaciones', {
          'numero': numero,
          'piso': 'PB',
          'tipo': 'Doble',
          'activo': 1,
          'estado': 'libre',
          'creado_en': creado,
        });

    final habA = await crearHabitacion('01');
    final habB = await crearHabitacion('02');

    final titular = await repo.saveHuesped(nombre: 'Ana', apellido: 'Pérez');
    final reserva = await repo.crearEstancia(
      habitacionId: habA,
      fechaIngreso: ingreso,
      fechaSalida: salida,
      titular: titular,
      capacidadMax: 2,
    );

    await repo.moverReserva(reservaId: reserva.id, nuevaHabitacionId: habB);
    var actual = (await repo.getReservas()).single;
    expect(actual.habitacionId, habB);

    // Otra reserva en la habitación original con las mismas fechas.
    final otro = await repo.saveHuesped(nombre: 'Luis', apellido: 'Gómez');
    await repo.crearEstancia(
      habitacionId: habA,
      fechaIngreso: ingreso,
      fechaSalida: salida,
      titular: otro,
      capacidadMax: 2,
    );

    await expectLater(
      repo.moverReserva(reservaId: reserva.id, nuevaHabitacionId: habA),
      throwsA(isA<Exception>()),
    );
    actual = (await repo.getReservas()).firstWhere((r) => r.id == reserva.id);
    expect(actual.habitacionId, habB);
  });
}
