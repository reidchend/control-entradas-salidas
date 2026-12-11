/// Catálogo de métodos de pago de Hostelería y resultado del cobro.
///
/// El POS de restaurante trabaja con el dólar como moneda de referencia; aquí
/// se conserva la misma idea: el libro de cuentas siempre guarda importes en
/// USD y cada método declara si el cliente paga en dólares o en bolívares.
/// La conversión se hace con la tasa guardada en `hosteleria_settings`.
library;

import 'dart:convert';

/// Monedas que acepta el modal de pagos.
abstract final class PagoMoneda {
  static const usd = 'USD';
  static const bs = 'BS';

  static String simbolo(String moneda) => moneda == bs ? 'Bs' : r'$';

  static String etiqueta(String moneda) =>
      moneda == bs ? 'Bolívares' : 'Dólares';
}

abstract final class MetodoPagoRequisito {
  static const montoRecibido = 'monto_recibido';
  static const referencia = 'referencia';
  static const telefono = 'telefono';
  static const titular = 'titular';
  static const banco = 'banco';
  static const ultimosDigitos = 'ultimos_digitos';
  static const correo = 'correo';

  static const etiquetas = <String, String>{
    montoRecibido: 'Monto recibido del cliente',
    referencia: 'Número de referencia',
    telefono: 'Teléfono emisor',
    titular: 'Nombre del titular',
    banco: 'Banco emisor',
    ultimosDigitos: 'Últimos 4 dígitos de la tarjeta',
    correo: 'Correo de la cuenta',
  };

  static String etiqueta(String key) => etiquetas[key] ?? key;

  /// Campos que no son el monto y que el recepcionista debe completar.
  static bool esDato(String key) => key != montoRecibido;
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
  static const String zelle = 'zelle';
  static const String binance = 'binance';
  static const String efectivoBs = 'efectivo_bs';
  static const String pagoMovilBs = 'pago_movil_bs';
  static const String puntoVentaBs = 'punto_venta_bs';
  static const String transferenciaBs = 'transferencia_bs';

  /// Catálogo que se ofrece en el modal. El orden es el que ve el recepcionista.
  static const List<MetodoPago> catalogo = [
    MetodoPago(
      codigo: efectivo,
      nombre: 'Efectivo \$',
      requisitos: [MetodoPagoRequisito.montoRecibido],
    ),
    MetodoPago(
      codigo: zelle,
      nombre: 'Zelle',
      requisitos: [
        MetodoPagoRequisito.montoRecibido,
        MetodoPagoRequisito.referencia,
        MetodoPagoRequisito.correo,
      ],
    ),
    MetodoPago(
      codigo: binance,
      nombre: 'Binance',
      requisitos: [
        MetodoPagoRequisito.montoRecibido,
        MetodoPagoRequisito.referencia,
      ],
    ),
    MetodoPago(
      codigo: efectivoBs,
      nombre: 'Efectivo Bs',
      requisitos: [MetodoPagoRequisito.montoRecibido],
    ),
    MetodoPago(
      codigo: pagoMovilBs,
      nombre: 'Pago Móvil Bs',
      requisitos: [
        MetodoPagoRequisito.montoRecibido,
        MetodoPagoRequisito.referencia,
        MetodoPagoRequisito.telefono,
        MetodoPagoRequisito.banco,
      ],
    ),
    MetodoPago(
      codigo: puntoVentaBs,
      nombre: 'Punto de Venta Bs',
      // El Punto de Venta se registra solo con el monto cobrado: no hace falta
      // pedir número de referencia ni los últimos 4 dígitos de la tarjeta.
      requisitos: [MetodoPagoRequisito.montoRecibido],
    ),
    MetodoPago(
      codigo: transferenciaBs,
      nombre: 'Transferencia Bs',
      requisitos: [
        MetodoPagoRequisito.montoRecibido,
        MetodoPagoRequisito.referencia,
        MetodoPagoRequisito.titular,
        MetodoPagoRequisito.banco,
      ],
    ),
  ];

  /// Método mínimo garantizado aunque la BD de producción aún no tenga la
  /// tabla de métodos de pago migrada.
  static const MetodoPago efectivoPorDefecto = MetodoPago(
    codigo: efectivo,
    nombre: 'Efectivo \$',
    requisitos: [MetodoPagoRequisito.montoRecibido],
  );

  /// Devuelve el método del catálogo (o uno genérico si el código es nuevo).
  static MetodoPago porCodigo(String codigo) {
    for (final m in catalogo) {
      if (m.codigo == codigo) return m;
    }
    return MetodoPago(
      codigo: codigo,
      nombre: codigo,
      requisitos: const [MetodoPagoRequisito.montoRecibido],
    );
  }

  /// Nombre legible para el historial y los resúmenes.
  static String nombreDe(String codigo) => porCodigo(codigo).nombre;

  bool get requiereMontoRecibido =>
      requisitos.contains(MetodoPagoRequisito.montoRecibido);

  /// Los métodos terminados en `_bs` se cobran en bolívares.
  bool get esBs => codigo.endsWith('_bs');

  bool get esUsd => !esBs;

  String get moneda => esBs ? PagoMoneda.bs : PagoMoneda.usd;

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
    final codigo = (m['codigo'] as String?) ?? efectivo;
    return MetodoPago(
      codigo: codigo,
      nombre: (m['nombre'] as String?) ?? nombreDe(codigo),
      requisitos: requisitos,
      activo: activo is bool ? activo : (activo as int?) != 0,
    );
  }
}

/// Una línea de cobro dentro de una operación con uno o varios métodos.
///
/// [montoUsd] es siempre el importe que entra al libro de cuentas. Para los
/// métodos en bolívares, [montoOriginal] guarda lo que el cliente pagó en Bs y
/// [tasa] la tasa aplicada.
class LineaPago {
  const LineaPago({
    required this.metodo,
    required this.montoUsd,
    required this.montoOriginal,
    required this.moneda,
    this.tasa = 0,
    this.datos = const {},
  });

  final String metodo;
  final double montoUsd;
  final double montoOriginal;
  final String moneda;
  final double tasa;
  final Map<String, String> datos;

  bool get esBs => moneda == PagoMoneda.bs;
  bool get esUsd => moneda == PagoMoneda.usd;

  MetodoPago get catalogo => MetodoPago.porCodigo(metodo);
}

/// Resultado del cobro realizado en el paso 2 del check-in o desde cuentas.
class PagoCheckin {
  const PagoCheckin({
    required this.metodo,
    required this.montoRecibido,
    this.usarSaldoFavor = false,
    this.pagarDeudasAnteriores = false,
    this.cuentaIds,
    this.lineas = const [],
    this.sesionId,
    this.usuarioId,
  });

  final String metodo;
  final double montoRecibido;

  /// Turno y operador que registran el cobro. Si se omiten, el repositorio usa
  /// la sesión activa ([HostelTurnoSesion]); permiten fijarlos en pruebas.
  final int? sesionId;
  final int? usuarioId;

  /// Aplica el saldo a favor de estancias anteriores al costo de esta.
  final bool usarSaldoFavor;

  /// Cierra también las deudas pendientes de estancias anteriores.
  final bool pagarDeudasAnteriores;

  /// Cuentas seleccionadas por el usuario para aplicar este pago.
  /// Si es null se aplica a todas las deudas pendientes del cliente.
  final List<int>? cuentaIds;

  /// Desglose por método de pago. Si está vacío se usa [metodo] y
  /// [montoRecibido] como una sola línea (compatibilidad con llamadas viejas).
  final List<LineaPago> lineas;

  /// Total entregado por el cliente, sumando todos los métodos.
  double get montoLineas =>
      lineas.fold<double>(0, (sum, linea) => sum + linea.montoUsd);

  double get montoTotal => lineas.isEmpty ? montoRecibido : montoLineas;

  bool get tienePago => montoTotal > 0.005 || usarSaldoFavor;
}
