import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:control_entradas_salidas/core/models/hosteleria_models.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_sqlite_backend.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hosteleria_repository.dart';
import 'package:control_entradas_salidas/features/hosteleria/presentation/forms/huesped_draft.dart';

/// Prueba la misma búsqueda que usa el diálogo de acompañante: al encontrar un
/// huésped registrado, el draft debe conservar su id para no duplicarlo.
void main() {
  test('el acompañante registrado se busca por cédula y se precarga', () async {
    SqliteDbBackend.initFFI();
    final dir = await Directory.systemTemp.createTemp('hostel_acomp_');
    final backend = SqliteDbBackend('${dir.path}/lycoris_acomp.db');
    await backend.open();
    addTearDown(() async {
      await backend.db.close();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    final repo = HosteleriaRepository(backend);
    final registrado = await repo.saveHuesped(
      nombre: 'María',
      apellido: 'López',
      tipoDocumento: DocumentoTipo.cedula,
      numeroDocumento: 'V-44444444',
    );

    final encontrado = await repo.buscarHuespedPorDocumento('V-44444444');
    expect(encontrado, isNotNull);
    final draft = HuespedDraft.desde(encontrado!);
    expect(draft.huespedId, registrado.id);
    expect(draft.nombre, 'María');
    expect(draft.apellido, 'López');
    expect(draft.numeroDocumento, 'V-44444444');
  });
}
