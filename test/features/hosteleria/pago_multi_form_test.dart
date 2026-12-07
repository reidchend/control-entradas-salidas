import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:control_entradas_salidas/features/hosteleria/data/metodo_pago_models.dart';
import 'package:control_entradas_salidas/features/hosteleria/presentation/widgets/pago_multi_form.dart';

void main() {
  testWidgets('el grid abre el formulario y acumula cobros de varios métodos',
      (tester) async {
    tester.view.physicalSize = const Size(900, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final lineas = <LineaPago>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: PagoMultiForm(
                metodos: MetodoPago.catalogo,
                total: 25,
                tasa: 36.5,
                onLineasChanged: (value) {
                  lineas
                    ..clear()
                    ..addAll(value);
                },
              ),
            ),
          ),
        ),
      ),
    );

    // Primera vista: las tarjetas de todos los métodos, sin formulario.
    expect(find.text('Efectivo \$'), findsOneWidget);
    expect(find.text('Pago Móvil Bs'), findsOneWidget);
    expect(find.text('Cobrar con Efectivo \$'), findsNothing);

    await tester.tap(find.text('Efectivo \$'));
    await tester.pumpAndSettle();
    expect(find.text('Cobrar con Efectivo \$'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, '10');
    await tester.pump();
    await tester.tap(find.text('Agregar cobro'));
    await tester.pumpAndSettle();

    expect(lineas, hasLength(1));
    expect(lineas.single.metodo, MetodoPago.efectivo);
    expect(lineas.single.montoUsd, 10);
    expect(find.text('Cobros de esta operación (1)'), findsOneWidget);

    // Segundo método en bolívares: 547,50 Bs a tasa 36,50 son 15 USD.
    await tester.tap(find.text('Pago Móvil Bs'));
    await tester.pumpAndSettle();
    final campos = find.byType(TextField);
    await tester.enterText(campos.at(0), '547.50');
    await tester.enterText(campos.at(1), '123456');
    await tester.enterText(campos.at(2), '04141234567');
    await tester.enterText(campos.at(3), 'Banesco');
    await tester.pump();
    expect(find.textContaining('≈ 15,00'), findsOneWidget);
    await tester.tap(find.text('Agregar cobro'));
    await tester.pumpAndSettle();

    expect(lineas, hasLength(2));
    expect(lineas.last.metodo, MetodoPago.pagoMovilBs);
    expect(lineas.last.montoOriginal, 547.50);
    expect(lineas.last.montoUsd, closeTo(15, 0.01));
    expect(lineas.last.datos[MetodoPagoRequisito.referencia], '123456');
    expect(find.textContaining('Cobro completo'), findsOneWidget);
  });
}
