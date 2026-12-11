/// Catálogo local de tipos de habitación para el modo pruebas.
///
/// Se usa solo cuando la BD SQLite no tiene tipos (por ejemplo, porque esta
/// máquina no puede conectarse a PostgreSQL). Las capacidades son las mismas
/// que el usuario configuró en producción (`tool/cargar_tipos_habitacion.py`).
/// Los costos son valores de ejemplo editable desde Configuración.
library;

import 'dart:convert';

import 'hostel_sqlite_backend.dart';
import 'metodo_pago_models.dart';

const List<({int id, String nombre, int capacidad, double costo})>
    tiposHabitacionSemilla = [
  (id: 1, nombre: 'Individual', capacidad: 1, costo: 20),
  (id: 2, nombre: 'Matrimonial', capacidad: 2, costo: 25),
  (id: 3, nombre: 'Suite', capacidad: 2, costo: 35),
  (id: 4, nombre: 'Doble', capacidad: 3, costo: 30),
  (id: 5, nombre: 'Triple', capacidad: 4, costo: 40),
  (id: 6, nombre: 'Quintuple', capacidad: 5, costo: 50),
];

/// Completa los tipos que falten sin sobrescribir los que ya tenía la BD.
///
/// A los tipos existentes con costo en 0 se les asigna el valor de ejemplo
/// (la BD local de pruebas no tiene otra fuente de precios). Devuelve la
/// cantidad de tipos insertados.
Future<int> ensureTiposHabitacion(SqliteDbBackend db) async {
  final filas =
      await db.executeSql('SELECT id, nombre, costo FROM tipos_habitacion');
  final ids = <int>{};
  final nombres = <String>{};
  final costos = <int, double>{};
  for (final fila in filas) {
    final id = fila['id'];
    if (id is int) ids.add(id);
    final nombre = fila['nombre'];
    if (nombre is String) nombres.add(nombre.trim().toLowerCase());
    if (id is int) costos[id] = (fila['costo'] as num?)?.toDouble() ?? 0;
  }

  var insertados = 0;
  for (final tipo in tiposHabitacionSemilla) {
    final nombre = tipo.nombre.trim().toLowerCase();
    if (ids.contains(tipo.id) || nombres.contains(nombre)) {
      // Solo rellena el costo si nadie lo configuró todavía.
      if ((costos[tipo.id] ?? 0) <= 0 && tipo.costo > 0) {
        await db.updateById('tipos_habitacion', tipo.id, {
          'costo': tipo.costo,
        });
      }
      continue;
    }
    await db.insert('tipos_habitacion', {
      'id': tipo.id,
      'nombre': tipo.nombre,
      'capacidad': tipo.capacidad,
      'costo': tipo.costo,
      'activo': 1,
      'creado_en': DateTime.now().toIso8601String(),
    });
    insertados++;
  }
  return insertados;
}

/// Completa el catálogo de métodos de pago sin duplicar los que ya existen.
///
/// Es idempotente: una BD vieja que solo tenía Efectivo recibe los métodos
/// nuevos, y no se sobrescriben nombres/requisitos configurados a mano.
Future<int> ensureMetodosPago(SqliteDbBackend db) async {
  final filas = await db.executeSql(
    'SELECT codigo, requisitos FROM hosteleria_metodos_pago',
  );
  final existentes = <String, String>{
    for (final fila in filas)
      if (fila['codigo'] is String)
        fila['codigo'] as String: (fila['requisitos'] as String?) ?? '[]',
  };

  var insertados = 0;
  for (final metodo in MetodoPago.catalogo) {
    final requisitosActuales = existentes[metodo.codigo];
    if (requisitosActuales != null) {
      // El Punto de Venta ya no pide referencia ni últimos 4 dígitos. Las
      // bases que se sembraron con los requisitos viejos se actualizan aquí.
      if (metodo.codigo == MetodoPago.puntoVentaBs) {
        final nuevos = jsonEncode(metodo.requisitos);
        if (requisitosActuales != nuevos) {
          await db.executeCommand(
            'UPDATE hosteleria_metodos_pago SET requisitos = \$1 '
            'WHERE codigo = \$2',
            params: [nuevos, metodo.codigo],
          );
        }
      }
      continue;
    }
    await db.insert('hosteleria_metodos_pago', {
      'codigo': metodo.codigo,
      'nombre': metodo.nombre,
      'requisitos': jsonEncode(metodo.requisitos),
      'activo': 1,
      'creado_en': DateTime.now().toIso8601String(),
    });
    insertados++;
  }
  return insertados;
}
