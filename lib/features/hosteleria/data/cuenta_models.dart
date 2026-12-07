/// Libro ligero de cuentas de clientes de hostelería.
///
/// Cada fila de `hosteleria_cuentas` es un asiento:
/// - `deuda`  => debe (cargo que aumenta lo que el cliente debe).
/// - `favor`  => haber (crédito o devolución a su favor).
///
/// El saldo del cliente es `Σ(debe pendiente) − Σ(haber pendiente)`.
/// Un pago es la operación que vincula varios asientos con una misma
/// `referencia` y un `pago_id`, así se puede auditar qué cubrió y qué sobrante
/// generó. Se conserva la compatibilidad con los nombres `deuda`/`favor`.
library;

abstract final class CuentaTipo {
  static const deuda = 'deuda';
  static const favor = 'favor';

  static const opciones = [deuda, favor];

  static String label(String v) => v == favor ? 'Saldo a favor' : 'Deuda';
}

abstract final class CuentaEstado {
  static const pendiente = 'pendiente';
  static const pagada = 'pagada';
}

/// Movimiento/cuenta individual de un huésped.
class CuentaItem {
  const CuentaItem({
    required this.id,
    required this.huespedId,
    required this.tipo,
    required this.descripcion,
    required this.monto,
    required this.estado,
    required this.creadoEn,
    this.montoOriginal,
    this.montoPendiente,
    this.pagoId,
    this.referencia,
    this.reservaId,
    this.pagadoEn,
    this.huespedNombre,
    this.huespedDocumento,
  });

  final int id;
  final int huespedId;
  final int? reservaId;
  final String tipo;
  final String descripcion;
  final double monto;
  final double? montoOriginal;
  final double? montoPendiente;

  /// Pago que generó este movimiento (por ejemplo, el sobrante de un cobro).
  final int? pagoId;

  /// Agrupa los asientos de una misma operación.
  final String? referencia;
  final String estado;
  final DateTime? creadoEn;
  final DateTime? pagadoEn;
  final String? huespedNombre;
  final String? huespedDocumento;

  bool get esDeuda => tipo == CuentaTipo.deuda;
  bool get esFavor => tipo == CuentaTipo.favor;
  bool get pendiente => estado == CuentaEstado.pendiente;

  /// Nombres del libro contable. `deuda` equivale a debe, `favor` a haber.
  bool get esDebe => esDeuda;
  bool get esHaber => esFavor;
  String get tipoMovimiento => esDebe ? 'Cargo' : 'Crédito';

  /// Importe original del cargo/crédito, antes de aplicar pagos.
  double get total => montoOriginal ?? monto;

  /// Lo que aún debe (deuda) o puede usar (favor).
  double get saldoPendiente {
    final valor = montoPendiente;
    if (valor != null) return valor < 0 ? 0 : valor;
    return pendiente ? monto : 0;
  }

  /// Parte de este asiento que aún cuenta en el libro.
  double get debe => esDebe ? saldoPendiente : 0;
  double get haber => esHaber ? saldoPendiente : 0;

  factory CuentaItem.fromMap(Map<String, dynamic> m) => CuentaItem(
        id: m['id'] as int,
        huespedId: m['huesped_id'] as int,
        reservaId: m['reserva_id'] as int?,
        tipo: (m['tipo'] as String?) ?? CuentaTipo.deuda,
        descripcion: (m['descripcion'] as String?) ?? '',
        monto: montoDesde(m['monto']),
        montoOriginal:
            m.containsKey('monto_original') && m['monto_original'] != null
                ? montoDesde(m['monto_original'])
                : null,
        montoPendiente:
            m.containsKey('monto_pendiente') && m['monto_pendiente'] != null
                ? montoDesde(m['monto_pendiente'])
                : null,
        pagoId: m['pago_id'] as int?,
        referencia: m['referencia'] as String?,
        estado: (m['estado'] as String?) ?? CuentaEstado.pendiente,
        creadoEn: fechaDesde(m['creado_en']),
        pagadoEn: fechaDesde(m['pagado_en']),
        huespedNombre: m['huesped_nombre'] as String?,
        huespedDocumento: (m['huesped_documento'] as String?) ??
            m['huesped_cedula'] as String?,
      );

  static double montoDesde(dynamic v) {
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v) ?? 0;
    return 0;
  }

  /// SQLite devuelve texto; Postgres devuelve `DateTime` para `timestamptz`.
  static DateTime? fechaDesde(dynamic v) {
    if (v is DateTime) return v;
    if (v == null) return null;
    return DateTime.tryParse(v.toString());
  }
}

/// Total de deuda y saldo a favor de un cliente.
class CuentaResumen {
  const CuentaResumen({
    required this.huespedId,
    required this.nombre,
    required this.documento,
    required this.deuda,
    required this.favor,
    required this.cuentas,
  });

  final int huespedId;
  final String nombre;
  final String? documento;
  final double deuda;
  final double favor;
  final List<CuentaItem> cuentas;

  /// Saldo del libro: `Σ(debe) − Σ(haber)`.
  /// Positivo = deuda pendiente; negativo = saldo a favor.
  double get saldo => debe - haber;
  double get debe => deuda;
  double get haber => favor;
  bool get tieneDeuda => deuda > 0.005;
  bool get tieneFavor => favor > 0.005;

  factory CuentaResumen.fromItems(int huespedId, List<CuentaItem> items) {
    var deuda = 0.0;
    var favor = 0.0;
    for (final c in items) {
      deuda += c.debe;
      favor += c.haber;
    }
    final nombre =
        items.isEmpty ? 'Cliente' : (items.first.huespedNombre ?? 'Cliente');
    return CuentaResumen(
      huespedId: huespedId,
      nombre: nombre,
      documento: items.isEmpty ? null : items.first.huespedDocumento,
      deuda: deuda,
      favor: favor,
      cuentas: items,
    );
  }
}

/// Operación de pago: una transacción con todos sus asientos vinculados.
class PagoItem {
  const PagoItem({
    required this.id,
    required this.huespedId,
    required this.reservaId,
    required this.metodo,
    required this.monto,
    required this.montoEfectivo,
    required this.montoFavor,
    required this.referencia,
    required this.creadoEn,
    required this.aplicaciones,
    required this.generados,
    this.notas,
  });

  final int id;
  final int huespedId;
  final int? reservaId;
  final String metodo;

  /// Total aplicado en la operación (efectivo + saldo a favor usado).
  final double monto;

  /// Dinero entregado en efectivo por el cliente.
  final double montoEfectivo;

  /// Saldo a favor consumido en esta operación.
  final double montoFavor;
  final String? referencia;
  final DateTime? creadoEn;
  final List<AplicacionPago> aplicaciones;

  /// Detalle legible del cobro (moneda original, referencia, banco, etc.).
  final String? notas;

  /// Saldos a favor creados como resultado de este mismo pago.
  final List<AplicacionPago> generados;

  /// Deudas cubiertas por este pago.
  double get totalADeudas => aplicaciones
      .where((a) => !a.esFavor)
      .fold(0.0, (sum, a) => sum + a.monto);

  /// Saldo a favor usado (las aplicaciones lo guardan como tipo `favor`).
  double get totalFavorUsado =>
      aplicaciones.where((a) => a.esFavor).fold(0.0, (sum, a) => sum + a.monto);

  /// Sobrante que quedó a favor del cliente por este pago.
  double get totalGenerado => generados.fold(0.0, (sum, g) => sum + g.monto);

  factory PagoItem.fromMap(
    Map<String, dynamic> m,
    List<AplicacionPago> aplicaciones,
    List<AplicacionPago> generados,
  ) =>
      PagoItem(
        id: m['id'] as int,
        huespedId: m['huesped_id'] as int,
        reservaId: m['reserva_id'] as int?,
        metodo: (m['metodo'] as String?) ?? 'efectivo',
        monto: CuentaItem.montoDesde(m['monto']),
        montoEfectivo: CuentaItem.montoDesde(m['monto_efectivo'] ?? m['monto']),
        montoFavor: CuentaItem.montoDesde(m['monto_favor']),
        referencia: m['referencia'] as String?,
        creadoEn: CuentaItem.fechaDesde(m['creado_en']),
        aplicaciones: aplicaciones,
        generados: generados,
        notas: m['notas'] as String?,
      );
}

/// Parte de un pago aplicada a un asiento concreto.
class AplicacionPago {
  const AplicacionPago({
    required this.cuentaId,
    required this.descripcion,
    required this.monto,
    this.tipo = CuentaTipo.deuda,
  });

  final int cuentaId;
  final String descripcion;
  final double monto;
  final String tipo;

  bool get esFavor => tipo == CuentaTipo.favor;
  bool get esDeuda => tipo == CuentaTipo.deuda;
}

/// Etiqueta breve del origen de una cuenta pendiente, para mostrarla al
/// trasladarla a la estancia actual.
extension CuentaOrigenLabel on CuentaItem {
  String get etiquetaOrigen {
    final fecha = creadoEn == null
        ? ''
        : '${creadoEn!.day.toString().padLeft(2, '0')}/'
            '${creadoEn!.month.toString().padLeft(2, '0')}';
    final esTurno = descripcion.contains('OP ');
    if (esTurno) {
      final partes = descripcion.split('·');
      final turno = partes.length > 1 ? partes.last.trim() : descripcion;
      return 'turno $turno';
    }
    if (fecha.isNotEmpty) return 'día $fecha';
    return descripcion;
  }

  String get etiquetaTraslado => esFavor
      ? 'saldo a favor de $etiquetaOrigen'
      : 'pendiente de $etiquetaOrigen';
}

/// Claves para entender qué movimientos pertenecen a la misma operación.
extension CuentaVinculacion on CuentaItem {
  /// Traslado de una estancia anterior (trae el número de cuenta original).
  bool get esTraslado =>
      descripcion.contains('cuenta #') ||
      descripcion.contains(' de día ') ||
      descripcion.contains(' de turno ');

  /// Abono generado por el check-in o por pagar una deuda desde la lista.
  bool get esAbono => descripcion.startsWith('Pago ');

  /// Saldo a favor generado por un pago mayor al adeudado.
  bool get esSaldoGenerado => descripcion.startsWith('Saldo a favor · ');

  /// Normaliza la descripción para agrupar deuda + abono + exceso.
  ///
  /// Examples:
  /// - `Habitación 03 · Noche` y `Pago Efectivo · Habitación 03 · Noche · …`
  ///   comparten la clave `Habitación 03 · Noche`.
  /// - Los traslados comparten `cuenta-#N` con su pago/original.
  String get claveVinculacion {
    final cuenta = RegExp(r'cuenta #(\d+)').firstMatch(descripcion);
    if (cuenta != null) return 'cuenta-#${cuenta.group(1)}';

    var base = descripcion;
    if (base.startsWith('Pago ')) {
      final partes = base.split(' · ');
      base = partes.length > 1 ? partes.skip(1).join(' · ') : base;
    }
    if (base.startsWith('Saldo a favor · ')) {
      base = base.substring('Saldo a favor · '.length);
    }
    // Quita el sello de tiempo que se agrega a los pagos manuales.
    base = base.replaceFirst(RegExp(r' · \d{4}-\d{2}-\d{2}T.*$'), '');
    return base.trim();
  }
}
