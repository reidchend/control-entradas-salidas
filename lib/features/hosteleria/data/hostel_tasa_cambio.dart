/// Tasa de cambio USD→Bs y catálogo de métodos de pago de Hostelería.
library;

import 'hostel_db_backend.dart';
import 'metodo_pago_models.dart';

class HostelTasaCambio {
  HostelTasaCambio(this._db);

  final HostelDbBackend _db;

  /// Métodos de pago activos. Si la BD de producción aún no tiene la tabla,
  /// se devuelve el catálogo completo para no bloquear el cobro.
  Future<List<MetodoPago>> metodosPago() async {
    try {
      final rows = await _db.executeSql(
        'SELECT codigo, nombre, requisitos, activo FROM hosteleria_metodos_pago '
        'WHERE activo = 1 ORDER BY id',
      );
      if (rows.isEmpty) return MetodoPago.catalogo;
      return rows.map(MetodoPago.fromMap).toList();
    } catch (_) {
      return MetodoPago.catalogo;
    }
  }

  /// Tasa de cambio USD -> Bs (0 si no se configuró).
  ///
  /// Primero busca la tasa local de Hostelería. Si todavía no existe (por
  /// ejemplo, una BD de producción sin la migración de `hosteleria_settings`),
  /// reutiliza la tasa del POS de restaurante (`pos_settings`) para que toda la
  /// app muestre el mismo valor.
  Future<double> tasaCambio() async {
    final local = await _tasaLocal();
    if (local > 0) return local;
    return _tasaPos();
  }

  Future<double> _tasaLocal() async {
    try {
      final rows = await _db.executeSql(
        "SELECT value FROM hosteleria_settings WHERE key = 'tasa_cambio' "
        'LIMIT 1',
      );
      if (rows.isEmpty) return 0;
      return double.tryParse((rows.first['value'] as String?) ?? '') ?? 0;
    } catch (_) {
      return 0;
    }
  }

  Future<double> _tasaPos() async {
    try {
      final rows = await _db.executeSql(
        "SELECT value FROM pos_settings WHERE key = 'tasa_cambio' LIMIT 1",
      );
      if (rows.isEmpty) return 0;
      return double.tryParse((rows.first['value'] as String?) ?? '') ?? 0;
    } catch (_) {
      return 0;
    }
  }

  Future<String> tasaCambioActualizadaEn() async {
    try {
      final rows = await _db.executeSql(
        "SELECT value FROM hosteleria_settings "
        "WHERE key = 'tasa_cambio_actualizada_en' LIMIT 1",
      );
      if (rows.isNotEmpty) return ((rows.first['value'] as String?) ?? '');
    } catch (_) {
      // Sigue con la fecha del POS.
    }
    try {
      final rows = await _db.executeSql(
        "SELECT value FROM pos_settings "
        "WHERE key = 'tasa_cambio_actualizada_en' LIMIT 1",
      );
      return rows.isEmpty ? '' : ((rows.first['value'] as String?) ?? '');
    } catch (_) {
      return '';
    }
  }

  /// Guarda la tasa que se usará para mostrar/cobrar en bolívares.
  ///
  /// Intenta primero en la tabla local. Si la BD de producción aún no la
  /// tiene, guarda en `pos_settings` (compartida con el POS) para no perder
  /// el cambio.
  Future<void> guardarTasaCambio(double tasa) async {
    if (tasa <= 0) {
      throw ArgumentError.value(tasa, 'tasa', 'Debe ser mayor que 0');
    }
    final ahora = DateTime.now().toIso8601String();
    try {
      await _guardarSetting('tasa_cambio', tasa.toStringAsFixed(4), ahora);
      await _guardarSetting('tasa_cambio_actualizada_en', ahora, ahora);
    } catch (_) {
      await _guardarSettingPos('tasa_cambio', tasa.toStringAsFixed(4));
      await _guardarSettingPos('tasa_cambio_actualizada_en', ahora);
    }
  }

  Future<void> _guardarSetting(
    String key,
    String value,
    String actualizadoEn,
  ) async {
    final filas = await _db.executeSql(
      'SELECT id FROM hosteleria_settings WHERE key = \$1 LIMIT 1',
      params: [key],
    );
    if (filas.isEmpty) {
      await _db.insert('hosteleria_settings', {
        'key': key,
        'value': value,
        'actualizado_en': actualizadoEn,
      });
    } else {
      await _db.updateById('hosteleria_settings', filas.first['id'] as int, {
        'value': value,
        'actualizado_en': actualizadoEn,
      });
    }
  }

  Future<void> _guardarSettingPos(String key, String value) async {
    await _db.executeCommand(
      'INSERT INTO pos_settings (key, value) VALUES (\$1, \$2) '
      'ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value',
      params: [key, value],
    );
  }
}
