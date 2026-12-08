import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:control_entradas_salidas/core/models/hosteleria_models.dart';
import 'package:control_entradas_salidas/features/hosteleria/presentation/widgets/habitacion_detalle_datos.dart';

void main() {
  HostelReserva reserva({
    required HostelReservaEstado estado,
    ModalidadEstancia modalidad = ModalidadEstancia.noche,
  }) {
    final ahora = DateTime.now();
    return HostelReserva(
      id: 1,
      habitacionId: 1,
      huespedId: 1,
      fechaIngreso: ahora,
      fechaSalida: ahora.add(const Duration(days: 1)),
      estado: estado,
      modalidad: modalidad,
      bloqueHoras: modalidad == ModalidadEstancia.horas ? 3 : null,
    );
  }

  Widget app(HostelReserva r) => MaterialApp(
        home: Scaffold(
          body:
              SingleChildScrollView(child: HabitacionDetalleDatos(reserva: r)),
        ),
      );

  testWidgets('la estancia ocupada no repite la modalidad', (tester) async {
    await tester.pumpWidget(app(reserva(estado: HostelReservaEstado.ocupada)));

    expect(find.text('Modalidad'), findsNothing);
    expect(find.text('Noche'), findsNothing);
    expect(find.text('Entrada prevista'), findsNothing);

    // La estancia ocupada muestra primero el ingreso y luego la salida.
    expect(find.text('Ingreso (check-in)'), findsOneWidget);
    expect(find.text('Salida (check-out)'), findsOneWidget);
    final xIngreso = tester.getTopLeft(find.text('Ingreso (check-in)')).dx;
    final xSalida = tester.getTopLeft(find.text('Salida (check-out)')).dx;
    expect(xIngreso, lessThan(xSalida));
  });

  testWidgets('la reserva conserva el detalle de la modalidad', (tester) async {
    await tester.pumpWidget(
      app(
        reserva(
          estado: HostelReservaEstado.reservada,
          modalidad: ModalidadEstancia.horas,
        ),
      ),
    );

    expect(find.text('Modalidad'), findsOneWidget);
    expect(find.text('OP 3 h'), findsOneWidget);
  });
}
