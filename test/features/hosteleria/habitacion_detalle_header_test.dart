import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:control_entradas_salidas/core/models/habitacion_models.dart';
import 'package:control_entradas_salidas/core/models/hosteleria_models.dart';
import 'package:control_entradas_salidas/core/theme/app_theme.dart';
import 'package:control_entradas_salidas/features/hosteleria/presentation/widgets/habitacion_detalle_header.dart';

void main() {
  testWidgets('el modal ocupado ofrece editar la ficha del titular',
      (tester) async {
    var editado = 0;
    final ahora = DateTime.now();
    const habitacion = Habitacion(
      id: 1,
      numero: '03',
      piso: 'PB',
      tipo: 'Matrimonial',
      capacidad: 2,
    );
    final reserva = HostelReserva(
      id: 7,
      habitacionId: 1,
      huespedId: 5,
      fechaIngreso: ahora,
      fechaSalida: ahora.add(const Duration(days: 1)),
      estado: HostelReservaEstado.ocupada,
      huespedNombre: 'Ana Pérez',
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(mode: ThemeMode.light).theme,
        home: Scaffold(
          body: HabitacionDetalleHeader(
            habitacion: habitacion,
            reserva: reserva,
            onEditarTitular: () => editado++,
          ),
        ),
      ),
    );

    expect(find.text('Ana Pérez'), findsOneWidget);
    await tester.tap(find.text('Editar'));
    expect(editado, 1);
  });
}
