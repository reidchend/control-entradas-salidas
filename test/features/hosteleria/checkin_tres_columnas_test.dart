import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:control_entradas_salidas/core/models/habitacion_models.dart';
import 'package:control_entradas_salidas/core/models/hosteleria_models.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_sqlite_backend.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_sqlite_seed.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hosteleria_repository.dart';
import 'package:control_entradas_salidas/features/hosteleria/presentation/dialogs/checkin_reserva_dialog.dart';

void main() {
  testWidgets('el check-in encierra las tres columnas en contenedores',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 2600);
    tester.view.devicePixelRatio = 1;
    // El test usa la fuente Ahem (más ancha que Roboto); se reduce la escala
    // para medir el layout de los contenedores sin desbordes artificiales.
    tester.platformDispatcher.textScaleFactorTestValue = 0.4;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });

    // La base de datos usa I/O real: se prepara fuera del reloj falso de
    // `testWidgets`, de lo contrario `open()` y las consultas no terminan.
    late final HosteleriaRepository repo;
    late final Habitacion habitacion;
    late final HostelHuesped huesped;
    late final SqliteDbBackend backend;
    late final Directory dir;
    await tester.runAsync(() async {
      SqliteDbBackend.initFFI();
      dir = await Directory.systemTemp.createTemp('hostel_checkin_layout_');
      backend = SqliteDbBackend('${dir.path}/lycoris_checkin.db');
      await backend.open();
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
      repo = HosteleriaRepository(backend);
      huesped = await repo.saveHuesped(
        nombre: 'Ana',
        apellido: 'Pérez',
        tipoDocumento: DocumentoTipo.cedula,
        numeroDocumento: 'V-12345678',
      );
      habitacion =
          (await repo.getHabitaciones()).firstWhere((h) => h.id == habId);
    });
    addTearDown(() async {
      await backend.db.close();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => showCheckinReservaDialog(
                  context,
                  repo: repo,
                  habitaciones: [habitacion],
                  modo: CheckinModo.checkinDirecto,
                  habitacionFija: habitacion,
                  titularExistente: huesped,
                ),
                child: const Text('Abrir check-in'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir check-in'));
    // Se usan pumps manuales: el cursor de los campos de texto mantiene un
    // temporizador de parpadeo que impide que pumpAndSettle termine.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();

    // Las tres secciones siguen visibles y sin excepciones de layout.
    expect(find.text('Estadía'), findsOneWidget);
    expect(find.text('Datos del titular'), findsOneWidget);
    expect(find.textContaining('Acompañantes'), findsOneWidget);
    expect(find.text('Vehículos'), findsOneWidget);

    // Orden visual: titular a la izquierda, acompañantes/vehículos al centro
    // y estadía a la derecha.
    final xTitular = tester.getTopLeft(find.text('Datos del titular')).dx;
    final xAcompanantes =
        tester.getTopLeft(find.textContaining('Acompañantes')).dx;
    final xEstadia = tester.getTopLeft(find.text('Estadía')).dx;
    expect(xTitular, lessThan(xAcompanantes));
    expect(xAcompanantes, lessThan(xEstadia));

    expect(tester.takeException(), isNull);
  });
}
