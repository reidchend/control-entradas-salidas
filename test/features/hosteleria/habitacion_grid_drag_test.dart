import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:control_entradas_salidas/core/models/habitacion_models.dart';
import 'package:control_entradas_salidas/core/models/hosteleria_models.dart';
import 'package:control_entradas_salidas/core/theme/app_theme.dart';
import 'package:control_entradas_salidas/features/hosteleria/presentation/widgets/habitacion_grid.dart';

void main() {
  testWidgets('arrastrar una reserva a otra tarjeta la cambia de habitación',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final ahora = DateTime.now();
    final inicio = DateTime(ahora.year, ahora.month, ahora.day);
    const habA = Habitacion(
      id: 1,
      numero: '01',
      tipo: 'Doble',
      capacidad: 2,
      estado: EstadoHabitacion.libre,
    );
    const habB = Habitacion(
      id: 2,
      numero: '02',
      tipo: 'Doble',
      capacidad: 2,
      estado: EstadoHabitacion.libre,
    );
    final reserva = HostelReserva(
      id: 7,
      habitacionId: habA.id,
      huespedId: 5,
      fechaIngreso: inicio,
      fechaSalida: inicio.add(const Duration(days: 1)),
      estado: HostelReservaEstado.reservada,
      huespedNombre: 'Ana Pérez',
    );

    HostelReserva? movida;
    Habitacion? destino;

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(mode: ThemeMode.light).theme,
        home: Scaffold(
          body: HabitacionGrid(
            habitaciones: const [habA, habB],
            reservasPorHabitacion: {habA.id: reserva},
            onTap: (_) {},
            onCambiarEstado: (_) {},
            onVerCuentas: (_) {},
            onMoverReserva: (r, h) {
              movida = r;
              destino = h;
            },
          ),
        ),
      ),
    );

    final origen = tester.getCenter(find.text('HAB 01'));
    final fin = tester.getCenter(find.text('HAB 02'));
    await tester.dragFrom(origen, fin - origen);
    await tester.pumpAndSettle();

    expect(movida?.id, reserva.id);
    expect(destino?.id, habB.id);

    // Desmontar para cancelar el ticker periódico del grid.
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('tocar una tarjeta con reserva la sigue abriendo',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final ahora = DateTime.now();
    final inicio = DateTime(ahora.year, ahora.month, ahora.day);
    const habA = Habitacion(
      id: 1,
      numero: '01',
      tipo: 'Doble',
      capacidad: 2,
      estado: EstadoHabitacion.libre,
    );
    final reserva = HostelReserva(
      id: 7,
      habitacionId: habA.id,
      huespedId: 5,
      fechaIngreso: inicio,
      fechaSalida: inicio.add(const Duration(days: 1)),
      estado: HostelReservaEstado.reservada,
      huespedNombre: 'Ana Pérez',
    );

    Habitacion? abierta;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(mode: ThemeMode.light).theme,
        home: Scaffold(
          body: HabitacionGrid(
            habitaciones: const [habA],
            reservasPorHabitacion: {habA.id: reserva},
            onTap: (h) => abierta = h,
            onCambiarEstado: (_) {},
            onVerCuentas: (_) {},
            onMoverReserva: (_, __) {},
          ),
        ),
      ),
    );

    await tester.tap(find.text('HAB 01'));
    await tester.pumpAndSettle();

    expect(abierta?.id, habA.id);
    await tester.pumpWidget(const SizedBox());
  });
}
