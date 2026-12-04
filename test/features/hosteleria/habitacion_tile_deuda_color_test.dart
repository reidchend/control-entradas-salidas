import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:control_entradas_salidas/core/models/habitacion_models.dart';
import 'package:control_entradas_salidas/core/models/hosteleria_models.dart';
import 'package:control_entradas_salidas/core/theme/app_theme.dart';
import 'package:control_entradas_salidas/features/hosteleria/presentation/widgets/habitacion_tile.dart';

void main() {
  const habitacion = Habitacion(
    id: 1,
    numero: '03',
    piso: 'PB',
    tipo: 'Matrimonial',
    capacidad: 2,
    estado: EstadoHabitacion.libre,
  );

  HostelReserva reserva({
    required HostelReservaEstado estado,
  }) {
    final ahora = DateTime.now();
    return HostelReserva(
      id: 7,
      habitacionId: habitacion.id,
      huespedId: 5,
      fechaIngreso: ahora,
      fechaSalida: ahora.add(const Duration(days: 1)),
      estado: estado,
      huespedNombre: 'Ana Pérez',
      personasAlojadas: 1,
    );
  }

  Future<Color> colorDeFondo(
    WidgetTester tester, {
    required HostelReservaEstado estado,
    double? deuda,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(mode: ThemeMode.light).theme,
        home: Scaffold(
          body: HabitacionTile(
            habitacion: habitacion,
            reserva: reserva(estado: estado),
            deudaPendiente: deuda,
            onTap: () {},
            onCambiarEstado: (_) {},
            onVerCuentas: () {},
          ),
        ),
      ),
    );

    final material = tester.widget<Material>(
      find
          .descendant(
            of: find.byType(HabitacionTile),
            matching: find.byType(Material),
          )
          .first,
    );
    return material.color!;
  }

  testWidgets('la deuda pendiente usa el estilo de tarjeta con acento amarillo',
      (tester) async {
    final conDeuda = await colorDeFondo(
      tester,
      estado: HostelReservaEstado.ocupada,
      deuda: 1234.56,
    );
    final context = tester.element(find.byType(HabitacionTile));
    final scheme = Theme.of(context).colorScheme;

    // Mismo tratamiento que las demás tarjetas: fondo tenue + borde de color,
    // pero en amarillo (no el naranja de reservada).
    expect(
      conDeuda,
      Color.alphaBlend(
        appColor(context, 'deuda').withValues(alpha: 0.30),
        scheme.surfaceContainer,
      ),
    );
    expect(conDeuda.r, greaterThan(0.9));
    expect(conDeuda.g, greaterThan(0.85));
    expect(conDeuda.b, lessThan(0.8));

    // El contenido (número de habitación) usa el color de texto normal del
    // tema, no el amarillo del fondo.
    final hab = tester.widget<Text>(find.text('HAB 03'));
    expect(hab.style?.color, scheme.onSurface);
    expect(hab.style?.color, isNot(appColor(context, 'deuda_borde')));
  });

  testWidgets('una reservada sin deuda no usa el amarillo de deuda',
      (tester) async {
    final conDeuda = await colorDeFondo(
      tester,
      estado: HostelReservaEstado.ocupada,
      deuda: 1234.56,
    );
    final reservada = await colorDeFondo(
      tester,
      estado: HostelReservaEstado.reservada,
    );

    expect(reservada, isNot(conDeuda));
    // La reservada conserva su naranja (warning), no el amarillo intenso.
    final context = tester.element(find.byType(HabitacionTile));
    expect(
      reservada,
      Color.alphaBlend(
        appColor(context, 'warning').withValues(alpha: 0.10),
        Theme.of(context).colorScheme.surfaceContainer,
      ),
    );
  });
}
