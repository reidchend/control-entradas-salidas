import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:control_entradas_salidas/core/models/habitacion_models.dart';
import 'package:control_entradas_salidas/core/models/hosteleria_models.dart';
import 'package:control_entradas_salidas/core/theme/app_theme.dart';
import 'package:control_entradas_salidas/features/hosteleria/presentation/widgets/habitacion_grid.dart';

void main() {
  testWidgets(
      'la tarjeta ocupada con deuda no desborda en pantalla de telefono',
      (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final ahora = DateTime.now();
    final habitacion = const Habitacion(
      id: 1,
      numero: '03',
      piso: 'PB',
      tipo: 'Matrimonial',
      capacidad: 2,
      estado: EstadoHabitacion.libre,
    );
    final reserva = HostelReserva(
      id: 7,
      habitacionId: 1,
      huespedId: 5,
      fechaIngreso: ahora.subtract(const Duration(days: 1)),
      fechaSalida: DateTime(ahora.year, ahora.month, ahora.day),
      estado: HostelReservaEstado.ocupada,
      huespedNombre: 'Ana Pérez',
      personasAlojadas: 2,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(mode: ThemeMode.light).theme,
        home: Scaffold(
          body: HabitacionGrid(
            habitaciones: [habitacion],
            reservasPorHabitacion: {habitacion.id: reserva},
            deudaPorReserva: {reserva.id: 1234.56},
            onTap: (_) {},
            onCambiarEstado: (_) {},
            onVerCuentas: (_) {},
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.textContaining('Deuda'), findsOneWidget);
    expect(find.text('Sale hoy'), findsOneWidget);
    expect(find.text('Ana Pérez'), findsOneWidget);

    // Desmontar para cancelar el ticker periódico del grid.
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
      'la tarjeta muestra el chip del grupo cuando la reserva tiene uno',
      (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final ahora = DateTime.now();
    final habitacion = const Habitacion(
      id: 2,
      numero: '05',
      piso: '1',
      tipo: 'Matrimonial',
      capacidad: 2,
      estado: EstadoHabitacion.libre,
    );
    final reserva = HostelReserva(
      id: 8,
      habitacionId: 2,
      huespedId: 6,
      fechaIngreso: ahora.subtract(const Duration(days: 1)),
      fechaSalida: DateTime(ahora.year, ahora.month, ahora.day),
      estado: HostelReservaEstado.ocupada,
      huespedNombre: 'Ana Pérez',
      grupoId: 3,
      grupoNombre: 'Empresa XYZ',
      grupoColor: '#4CAF50',
      personasAlojadas: 2,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(mode: ThemeMode.light).theme,
        home: Scaffold(
          body: HabitacionGrid(
            habitaciones: [habitacion],
            reservasPorHabitacion: {habitacion.id: reserva},
            deudaPorReserva: const {},
            onTap: (_) {},
            onCambiarEstado: (_) {},
            onVerCuentas: (_) {},
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.text('Empresa XYZ'), findsOneWidget);

    // Desmontar para cancelar el ticker periódico del grid.
    await tester.pumpWidget(const SizedBox());
  });
}
