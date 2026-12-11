/// Modelos de turnos compartidos de Hostelería.
///
/// Replican el modelo del POS: un solo turno abierto a la vez, con un
/// aperturista y varios participantes que entran con su PIN. El turno agrupa
/// los cobros de hostelería y se cierra desde la cuenta del aperturista.
library;

/// Sesión/turno de caja de Hostelería (`hosteleria_sesiones`).
class HostelSesion {
  const HostelSesion({
    required this.id,
    required this.usuarioId,
    this.abiertaEn,
    this.cerradaEn,
    this.cajaInicial = 0,
    this.cajaFinal,
    this.origenApertura = 'pc',
    this.cerradaPorUsuarioId,
    this.syncUuid,
  });

  final int id;

  /// Usuario que abrió el turno (aperturista).
  final int usuarioId;
  final String? abiertaEn;
  final String? cerradaEn;
  final double cajaInicial;
  final double? cajaFinal;
  final String origenApertura;

  /// Usuario que ejecutó el cierre (normalmente el aperturista).
  final int? cerradaPorUsuarioId;
  final String? syncUuid;

  bool get abierta => cerradaEn == null;

  factory HostelSesion.fromMap(Map<String, dynamic> m) => HostelSesion(
        id: m['id'] as int,
        usuarioId: m['usuario_id'] as int,
        abiertaEn: _texto(m['abierta_en']),
        cerradaEn: _texto(m['cerrada_en']),
        cajaInicial: (m['caja_inicial'] as num?)?.toDouble() ?? 0,
        cajaFinal: (m['caja_final'] as num?)?.toDouble(),
        origenApertura: (m['origen_apertura'] as String?) ?? 'pc',
        cerradaPorUsuarioId: (m['cerrada_por_usuario_id'] as num?)?.toInt(),
        syncUuid: m['sync_uuid'] as String?,
      );

  Map<String, dynamic> toMap() => {
        if (id > 0) 'id': id,
        'usuario_id': usuarioId,
        'abierta_en': abiertaEn,
        'cerrada_en': cerradaEn,
        'caja_inicial': cajaInicial,
        'caja_final': cajaFinal,
        'origen_apertura': origenApertura,
        'cerrada_por_usuario_id': cerradaPorUsuarioId,
        'sync_uuid': syncUuid,
      };
}

/// Usuario que participa de un turno compartido de Hostelería.
class HostelParticipanteTurno {
  const HostelParticipanteTurno({
    required this.usuarioId,
    required this.nombre,
    this.esAperturista = false,
    this.unidoEn,
    this.ultimaActividadEn,
    this.salioEn,
    this.cobros = 0,
    this.total = 0,
  });

  final int usuarioId;
  final String nombre;

  /// Abrió el turno. Solo esta persona puede cerrarlo.
  final bool esAperturista;
  final String? unidoEn;
  final String? ultimaActividadEn;
  final String? salioEn;

  /// Cobros registrados por este usuario dentro del turno.
  final int cobros;
  final double total;

  /// Sigue dentro del turno (no eligió "Cambiar usuario").
  bool get enTurno => salioEn == null;

  /// Actividad reciente (heartbeat del polling).
  bool get enLinea {
    final v = ultimaActividadEn;
    if (v == null || !enTurno) return false;
    final dt = DateTime.tryParse(v);
    if (dt == null) return false;
    return DateTime.now().difference(dt).inMinutes < 5;
  }
}

/// Turno abierto con su aperturista y participantes.
class HostelTurnoAbierto {
  const HostelTurnoAbierto({
    required this.sesion,
    required this.aperturistaNombre,
    this.participantes = const [],
    this.cobros = 0,
    this.totalCobrado = 0,
  });

  final HostelSesion sesion;
  final String aperturistaNombre;
  final List<HostelParticipanteTurno> participantes;
  final int cobros;
  final double totalCobrado;

  int get id => sesion.id;
  String? get abiertaEn => sesion.abiertaEn;

  Set<int> get usuariosEnTurno => {
        for (final p in participantes)
          if (p.enTurno) p.usuarioId,
      };
}

/// Resumen de un turno cerrado para las listas del login.
typedef HostelTurnoCerradoResumen = ({
  HostelSesion sesion,
  String? usuarioNombre,
  int cobros,
  double totalCobrado,
});

/// Turno activo a nivel de proceso.
///
/// Los cobros de hostelería no se crean desde un único punto (check-in,
/// cuentas, grupos), así que el repositorio de cuentas consulta este holder
/// para etiquetar cada pago con el turno y el operador que lo registró.
/// La sesión lo actualiza al entrar/salir y lo limpia al cerrar.
abstract final class HostelTurnoSesion {
  static int? sesionId;
  static int? usuarioId;

  static void activar({required int sesion, required int usuario}) {
    sesionId = sesion;
    usuarioId = usuario;
  }

  static void limpiar() {
    sesionId = null;
    usuarioId = null;
  }
}

String? _texto(dynamic v) {
  if (v == null) return null;
  if (v is String) return v;
  if (v is DateTime) return v.toIso8601String();
  return v.toString();
}
