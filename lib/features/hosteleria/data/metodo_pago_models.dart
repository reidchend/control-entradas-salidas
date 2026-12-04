/// Catálogo simple de métodos de pago de Hostelería.
///
/// Por ahora solo se procesa Efectivo. La tabla ya guarda los requisitos para
/// que en el futuro se puedan agregar otros métodos sin cambiar la UI.
library;

import 'dart:convert';

abstract final class MetodoPagoRequisito {
  static const montoRecibido = 'monto_recibido';

  static const etiquetas = <String, String>{
    montoRecibido: 'Monto recibido del cliente',
  };

  static String etiqueta(String key) => etiquetas[key] ?? key;
}

class MetodoPago {
  const MetodoPago({
    required this.codigo,
    required this.nombre,
    this.requisitos = const [],
    this.activo = true,
  });

  final String codigo;
  final String nombre;
  final List<String> requisitos;
  final bool activo;

  static const String efectivo = 'efectivo';

  /// Método mínimo garantizado aunque la BD de producción aún no tenga la
  /// tabla de métodos de pago migrada.
  static const MetodoPago efectivoPorDefecto = MetodoPago(
    codigo: efectivo,
    nombre: 'Efectivo',
    requisitos: [MetodoPagoRequisito.montoRecibido],
  );

  bool get requiereMontoRecibido =>
      requisitos.contains(MetodoPagoRequisito.montoRecibido);

  factory MetodoPago.fromMap(Map<String, dynamic> m) {
    final raw = m['requisitos'];
    final List<String> requisitos;
    if (raw is List) {
      requisitos = raw.map((e) => e.toString()).toList();
    } else if (raw is String && raw.trim().isNotEmpty) {
      final decoded = jsonDecode(raw);
      requisitos = decoded is List
          ? decoded.map((e) => e.toString()).toList()
          : <String>[];
    } else {
      requisitos = <String>[];
    }
    final activo = m['activo'];
    return MetodoPago(
      codigo: (m['codigo'] as String?) ?? efectivo,
      nombre: (m['nombre'] as String?) ?? 'Efectivo',
      requisitos: requisitos,
      activo: activo is bool ? activo : (activo as int?) != 0,
    );
  }
}

/// Resultado del cobro realizado en el paso 2 del check-in.
class PagoCheckin {
  const PagoCheckin({
    required this.metodo,
    required this.montoRecibido,
    this.usarSaldoFavor = false,
    this.pagarDeudasAnteriores = false,
    this.cuentaIds,
  });

  final String metodo;
  final double montoRecibido;

  /// Aplica el saldo a favor de estancias anteriores al costo de esta.
  final bool usarSaldoFavor;

  /// Cierra también las deudas pendientes de estancias anteriores.
  final bool pagarDeudasAnteriores;

  /// Cuentas seleccionadas por el usuario para aplicar este pago.
  /// Si es null se aplica a todas las deudas pendientes del cliente.
  final List<int>? cuentaIds;
}
