import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:control_entradas_salidas/core/models/hosteleria_models.dart';
import 'package:control_entradas_salidas/core/theme/app_theme.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_sqlite_backend.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hosteleria_repository.dart';
import 'package:control_entradas_salidas/features/hosteleria/presentation/widgets/personas_estancia_card.dart';

void main() {
  test('el repositorio devuelve el acompañante guardado en la estancia',
      () async {
    SqliteDbBackend.initFFI();
    final dir = await Directory.systemTemp.createTemp('hostel_personas_');
    final backend = SqliteDbBackend('${dir.path}/lycoris_personas.db');
    await backend.open();
    addTearDown(() async {
      await backend.db.close();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    final repo = HosteleriaRepository(backend);
    final habId = await backend.insert('habitaciones', {
      'numero': '05',
      'piso': 'PB',
      'tipo': 'Triple',
      'activo': 1,
      'estado': 'libre',
      'creado_en': DateTime.now().toIso8601String(),
    });
    final titular = await repo.saveHuesped(
      nombre: 'Ana',
      apellido: 'Pérez',
      tipoDocumento: DocumentoTipo.cedula,
      numeroDocumento: 'V-11111111',
    );
    final acompanante = await repo.saveHuesped(
      nombre: 'Luis',
      apellido: 'Gómez',
      tipoDocumento: DocumentoTipo.cedula,
      numeroDocumento: 'V-22222222',
    );
    final ahora = DateTime.now();
    final reserva = await repo.crearEstancia(
      habitacionId: habId,
      fechaIngreso: ahora,
      fechaSalida: ahora.add(const Duration(days: 1)),
      titular: titular,
      acompanantes: [acompanante],
      capacidadMax: 3,
      ocupar: true,
    );

    final personas = await repo.getPersonasDeReserva(reserva.id);

    expect(personas, hasLength(2));
    final acompanantes = personas.where((p) => !p.esTitular).toList();
    expect(acompanantes, hasLength(1));
    expect(acompanantes.single.huesped?.nombreCompleto, 'Luis Gómez');
    expect(acompanantes.single.huesped?.documento, 'V-22222222');

    // Un acompañante que llega después se puede sumar a la estancia.
    final tardio = await repo.saveHuesped(
      nombre: 'Marta',
      apellido: 'Ruiz',
      tipoDocumento: DocumentoTipo.cedula,
      numeroDocumento: 'V-33333333',
    );
    await repo.agregarAcompananteAReserva(
      reservaId: reserva.id,
      acompanante: tardio,
      capacidadMax: 3,
    );
    expect(await repo.getPersonasDeReserva(reserva.id), hasLength(3));

    // No se permite superar la capacidad de la habitación.
    final extra = await repo.saveHuesped(
      nombre: 'Pedro',
      apellido: 'Díaz',
      tipoDocumento: DocumentoTipo.cedula,
      numeroDocumento: 'V-44444444',
    );
    await expectLater(
      repo.agregarAcompananteAReserva(
        reservaId: reserva.id,
        acompanante: extra,
        capacidadMax: 3,
      ),
      throwsA(isA<Exception>()),
    );

    // Un vehículo que llega después también se agrega.
    await repo.agregarVehiculoAReserva(
      reservaId: reserva.id,
      vehiculo: const HostelVehiculoInput(
        placa: 'abc-123',
        modelo: 'Toyota Corolla',
      ),
    );
    final vehiculos = await repo.getVehiculosDeReserva(reserva.id);
    expect(vehiculos, hasLength(1));
    expect(vehiculos.single.placa, 'ABC-123');
    expect(vehiculos.single.modelo, 'Toyota Corolla');
  });

  testWidgets('la tarjeta muestra el nombre y documento del acompañante',
      (tester) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const acompanante = HostelPersona(
      id: 1,
      reservaId: 10,
      huespedId: 2,
      rol: 'acompanante',
      huesped: HostelHuesped(
        id: 2,
        nombre: 'Luis',
        apellido: 'Gómez',
        tipoDocumento: DocumentoTipo.cedula,
        numeroDocumento: 'V-22222222',
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(mode: ThemeMode.light).theme,
        home: const Scaffold(
          body: SingleChildScrollView(
            padding: EdgeInsets.all(16),
            child: PersonasEstanciaContenido(personas: [acompanante]),
          ),
        ),
      ),
    );

    expect(find.text('Acompañantes'), findsOneWidget);
    expect(find.text('Luis Gómez'), findsOneWidget);
    expect(find.text('Documento: V-22222222'), findsOneWidget);
    expect(find.text('Sin acompañantes registrados.'), findsNothing);
  });

  testWidgets('sin acompañantes lo indica de forma explícita', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(mode: ThemeMode.light).theme,
        home: const Scaffold(
          body: PersonasEstanciaContenido(personas: []),
        ),
      ),
    );

    expect(find.text('Sin acompañantes registrados.'), findsOneWidget);
  });

  testWidgets('permite agregar acompañante y vehículo desde la tarjeta',
      (tester) async {
    var acompanantes = 0;
    var vehiculos = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(mode: ThemeMode.light).theme,
        home: Scaffold(
          body: PersonasEstanciaContenido(
            personas: const [
              HostelPersona(
                id: 1,
                reservaId: 10,
                huespedId: 1,
                rol: 'titular',
              ),
            ],
            capacidadMax: 2,
            onAgregarAcompanante: () => acompanantes++,
            onAgregarVehiculo: () => vehiculos++,
          ),
        ),
      ),
    );

    await tester.tap(find.text('Agregar acompañante'));
    await tester.tap(find.text('Agregar vehículo'));

    expect(acompanantes, 1);
    expect(vehiculos, 1);
  });

  testWidgets('bloquea agregar acompañante cuando la capacidad está completa',
      (tester) async {
    var acompanantes = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(mode: ThemeMode.light).theme,
        home: Scaffold(
          body: PersonasEstanciaContenido(
            personas: const [
              HostelPersona(
                id: 1,
                reservaId: 10,
                huespedId: 1,
                rol: 'titular',
              ),
              HostelPersona(
                id: 2,
                reservaId: 10,
                huespedId: 2,
                rol: 'acompanante',
              ),
            ],
            capacidadMax: 2,
            puedeAgregarAcompanante: false,
            onAgregarAcompanante: () => acompanantes++,
            onAgregarVehiculo: () {},
          ),
        ),
      ),
    );

    await tester.tap(find.text('Agregar acompañante'), warnIfMissed: false);

    expect(acompanantes, 0);
    expect(
      find.text('Capacidad completa: 2/2 personas.'),
      findsOneWidget,
    );
  });
}
