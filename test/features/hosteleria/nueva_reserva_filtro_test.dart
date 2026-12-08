import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:control_entradas_salidas/core/models/habitacion_models.dart';
import 'package:control_entradas_salidas/features/hosteleria/presentation/dialogs/nueva_reserva_dialog.dart';

void main() {
  const habitaciones = [
    Habitacion(id: 1, numero: '01', tipo: 'Matrimonial'),
    Habitacion(id: 2, numero: '02', tipo: 'Doble'),
    Habitacion(id: 3, numero: '03', tipo: 'Doble'),
    Habitacion(id: 4, numero: '04', tipo: 'Familiar'),
  ];

  test('la reserva omite las habitaciones ocupadas', () {
    final disponibles = habitacionesParaReserva(
      habitaciones: habitaciones,
      idsOcupadas: {2},
    );

    expect(disponibles.map((h) => h.id), [1, 3, 4]);
  });

  test('la reserva filtra por tipo de habitación', () {
    final disponibles = habitacionesParaReserva(
      habitaciones: habitaciones,
      idsOcupadas: {2},
      tipo: 'doble',
    );

    expect(disponibles.map((h) => h.id), [3]);
  });

  test('los tipos disponibles se listan sin repetir y ordenados', () {
    expect(
      tiposHabitacionParaReserva(habitaciones),
      ['Doble', 'Familiar', 'Matrimonial'],
    );
  });

  testWidgets('antes de reservar se pregunta el tipo de habitación',
      (tester) async {
    String? elegido;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              elegido = await showTipoHabitacionReservaDialog(
                context,
                tipos: const ['Matrimonial', 'Doble'],
              );
            },
            child: const Text('Abrir reserva'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir reserva'));
    await tester.pumpAndSettle();

    expect(find.text('Tipo de habitación'), findsOneWidget);
    await tester.tap(find.text('Doble'));
    await tester.pumpAndSettle();

    expect(elegido, 'Doble');
  });

  testWidgets('la opción Todas mantiene todas las habitaciones',
      (tester) async {
    String? elegido;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              elegido = await showTipoHabitacionReservaDialog(
                context,
                tipos: const ['Matrimonial', 'Doble'],
              );
            },
            child: const Text('Abrir reserva'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir reserva'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Todas'));
    await tester.pumpAndSettle();

    expect(elegido, '');
  });
}
