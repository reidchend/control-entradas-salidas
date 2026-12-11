import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/usuarios_providers.dart';
import '../../../core/models/pos_cierre_models.dart';
import '../../../core/models/usuario.dart';
import 'hostel_turno_models.dart';
import 'hosteleria_providers.dart'
    show
        hostelTurnoAbiertoProvider,
        hostelTurnosRepoProvider,
        hostelUsuariosEnTurnoProvider,
        hostelUsuariosSqliteProvider,
        verificarPinLocal;

/// Sesión activa de Hostelería: usuario + turno compartido al que se unió.
///
/// La caja/turno se comporta como en el POS: un solo turno abierto a la vez,
/// con un aperturista y participantes que entran con su PIN. Salir ("Cambiar
/// usuario") no cierra el turno; solo el aperturista puede cerrarlo.
class HostelSesionActiva {
  const HostelSesionActiva({
    required this.usuario,
    required this.sesionId,
    this.esAperturista = false,
    this.aperturistaNombre,
    this.participantes = const [],
  });

  final Usuario usuario;
  final int sesionId;

  /// El usuario actual abrió el turno (único que puede cerrarlo).
  final bool esAperturista;
  final String? aperturistaNombre;
  final List<HostelParticipanteTurno> participantes;

  /// `false` cuando la base aún no tiene el DDL de turnos (modo legado) o el
  /// usuario desarrollador entra sin caja.
  bool get tieneTurno => sesionId > 0;

  bool get puedeCerrarTurno => tieneTurno && esAperturista;
}

/// Resultado del intento de iniciar sesión / unirse a un turno.
enum HostelLoginResult {
  /// Se abrió un turno nuevo (el usuario queda como aperturista).
  nueva,

  /// Se retomó / unió al turno abierto existente.
  retomada,

  /// Compatibilidad: sesión iniciada (nueva o retomada).
  ok,

  /// El PIN era incorrecto (no se hizo nada).
  pinIncorrecto,

  /// La base local/central no está disponible.
  sinBase,
}

/// Aviso transitorio que el login muestra una sola vez (p. ej. "el turno se
/// cerró en otra terminal"). Lo deja la revalidación antes de expulsar al
/// usuario; el login lo lee, lo muestra y lo limpia.
final avisoHostelSesionProvider = StateProvider<String?>((ref) => null);

/// Sesión de Hostelería con turnos compartidos.
///
/// En modo pruebas valida el PIN contra `hosteleria_usuarios` (SQLite local).
/// Si la base todavía no tiene las tablas de turnos (producción sin DDL), la
/// sesión sigue funcionando en modo legado: valida el PIN y opera sin caja.
final hostelSessionProvider =
    NotifierProvider<HostelSessionNotifier, HostelSesionActiva?>(
        HostelSessionNotifier.new);

class HostelSessionNotifier extends Notifier<HostelSesionActiva?> {
  DateTime? _ultimoToque;

  @override
  HostelSesionActiva? build() => null;

  /// Valida el PIN (si el usuario lo tiene) y:
  /// - Si [sesionId] viene definido, se une a ESE turno.
  /// - Si no, se une al turno abierto; si no hay ninguno, abre uno nuevo.
  Future<HostelLoginResult> iniciarSesion(
    Usuario usuario, {
    String? pin,
    int? sesionId,
  }) async {
    // Modo Postgres: verificar PIN contra el directorio central.
    final usuariosRepo = ref.read(usuariosRepoProvider);
    if (usuariosRepo != null) {
      if (usuario.pinHash != null && usuario.pinHash!.isNotEmpty) {
        if (pin == null || pin.isEmpty) return HostelLoginResult.pinIncorrecto;
        if (!await usuariosRepo.verificarPin(usuario, pin)) {
          return HostelLoginResult.pinIncorrecto;
        }
      }
    } else {
      // Modo pruebas (SQLite local): buscar usuario en hosteleria_usuarios
      // y verificar PIN localmente.
      final usuariosLocales =
          await ref.read(hostelUsuariosSqliteProvider.future);
      final local = usuariosLocales.firstWhere(
        (u) => u.id == usuario.id,
        orElse: () => Usuario(
          id: usuario.id,
          nombre: usuario.nombre,
          pinHash: null,
          nivel: usuario.nivel,
          activo: true,
          modulos: const {'hosteleria'},
        ),
      );
      if (!local.activo) return HostelLoginResult.pinIncorrecto;
      if (local.pinHash != null && local.pinHash!.isNotEmpty) {
        if (pin == null || pin.isEmpty) return HostelLoginResult.pinIncorrecto;
        if (!verificarPinLocal(pin, local.pinHash)) {
          return HostelLoginResult.pinIncorrecto;
        }
      }
    }

    final repo = ref.read(hostelTurnosRepoProvider);
    if (repo == null) return _activarSinTurno(usuario);

    // Producción sin DDL o usuario desarrollador: operar sin caja/turno.
    final disponible = await repo.disponible();
    if (!disponible || usuario.esDesarrollador) {
      return _activarSinTurno(usuario);
    }

    if (sesionId != null && sesionId > 0) {
      await repo.unirseATurno(sesionId, usuario.id);
      await _activar(usuario, sesionId);
      return HostelLoginResult.retomada;
    }

    final abierto = await repo.getTurnoAbierto();
    if (abierto != null) {
      await repo.unirseATurno(abierto.id, usuario.id);
      await _activar(usuario, abierto.id);
      return HostelLoginResult.retomada;
    }

    final int nuevoId;
    try {
      nuevoId = await repo.abrirTurno(usuario.id, origen: 'hosteleria');
    } catch (e) {
      // Carrera: otra terminal abrió el turno entre la consulta y el alta.
      // El índice único lo impide; nos unimos al ganador.
      final existente = await repo.getTurnoAbierto();
      if (existente == null) rethrow;
      await repo.unirseATurno(existente.id, usuario.id);
      await _activar(usuario, existente.id);
      return HostelLoginResult.retomada;
    }
    await _activar(usuario, nuevoId);
    return HostelLoginResult.nueva;
  }

  /// Abre un turno nuevo o se une al que ya esté abierto (misma regla que el
  /// POS: un solo turno a la vez). Se conserva para el botón "Abrir turno".
  Future<HostelLoginResult> abrirTurno(Usuario usuario, {String? pin}) {
    return iniciarSesion(usuario, pin: pin);
  }

  /// Une al usuario al turno indicado desde la vista Turnos.
  Future<HostelLoginResult> unirseATurno(
    Usuario usuario,
    int sesionId, {
    String? pin,
  }) {
    return iniciarSesion(usuario, pin: pin, sesionId: sesionId);
  }

  HostelLoginResult _activarSinTurno(Usuario usuario) {
    HostelTurnoSesion.limpiar();
    _ultimoToque = null;
    state = HostelSesionActiva(usuario: usuario, sesionId: 0);
    return HostelLoginResult.ok;
  }

  Future<void> _activar(Usuario usuario, int sesionId) async {
    final repo = ref.read(hostelTurnosRepoProvider);
    var participantes = const <HostelParticipanteTurno>[];
    String? nombreAperturista;
    var esAperturista = false;
    if (repo != null) {
      participantes = await repo.getParticipantes(sesionId);
      final sesion = await repo.getSesionPorId(sesionId);
      esAperturista = sesion?.usuarioId == usuario.id;
      for (final p in participantes) {
        if (p.esAperturista) {
          nombreAperturista = p.nombre;
          break;
        }
      }
      nombreAperturista ??=
          await repo.getUsuarioNombre(sesion?.usuarioId ?? usuario.id);
    }
    _ultimoToque = DateTime.now();
    HostelTurnoSesion.activar(sesion: sesionId, usuario: usuario.id);
    state = HostelSesionActiva(
      usuario: usuario,
      sesionId: sesionId,
      esAperturista: esAperturista,
      aperturistaNombre: nombreAperturista,
      participantes: participantes,
    );
    ref.invalidate(hostelTurnoAbiertoProvider);
    ref.invalidate(hostelUsuariosEnTurnoProvider);
  }

  /// Cierra la sesión local y vuelve al login.
  /// El turno/caja ya fue cerrado y persistido en la transacción de cierre;
  /// aquí solo se limpia el estado local.
  Future<void> cerrarSesion() async {
    state = null;
    _ultimoToque = null;
    HostelTurnoSesion.limpiar();
    ref.invalidate(hostelTurnoAbiertoProvider);
    ref.invalidate(hostelUsuariosEnTurnoProvider);
  }

  /// Sale del turno sin cerrarlo (Cambiar usuario). El turno queda abierto
  /// para que otro usuario se una o para retomarlo más tarde.
  Future<void> salirDelTurno() async {
    final s = state;
    state = null;
    _ultimoToque = null;
    HostelTurnoSesion.limpiar();
    if (s == null || s.sesionId <= 0) return;
    final repo = ref.read(hostelTurnosRepoProvider);
    try {
      await repo?.salirTurno(s.sesionId, s.usuario.id);
    } catch (_) {
      // Si falla la marca de salida no bloqueamos el cambio de usuario: el
      // turno sigue abierto y el heartbeat dejará de actualizarse.
    }
    ref.invalidate(hostelTurnoAbiertoProvider);
    ref.invalidate(hostelUsuariosEnTurnoProvider);
  }

  /// Persiste el cierre y limpia la sesión local (solo aperturista).
  Future<void> finalizarTurno(CierreCaja cierre) async {
    final repo = ref.read(hostelTurnosRepoProvider);
    if (repo == null) throw StateError('Base de datos no disponible');
    await repo.finalizarCierreYTurno(cierre);
    await cerrarSesion();
  }

  /// Revalida contra BD que el turno siga abierto. Si OTRA terminal lo cerró,
  /// limpia la sesión local y deja un aviso para el login: así esta terminal
  /// deja de operar con un turno cerrado (sus cobros quedarían huérfanos).
  ///
  /// También manda un heartbeat al participante (máx. 1 vez por minuto).
  Future<bool> revalidarSesion() async {
    final s = state;
    if (s == null || s.sesionId <= 0) return true;
    final repo = ref.read(hostelTurnosRepoProvider);
    if (repo == null) return true;
    final bool abierta;
    try {
      abierta = await repo.sesionAbierta(s.sesionId);
    } catch (e) {
      // Error de red/BD: no expulsar al recepcionista por un fallo transitorio.
      debugPrint('[hosteleria] no se pudo revalidar el turno: $e');
      return true;
    }
    if (!abierta) {
      ref.read(avisoHostelSesionProvider.notifier).state =
          'El turno se cerró en otra terminal. Vuelve a iniciar sesión.';
      await cerrarSesion();
      return false;
    }
    final ahora = DateTime.now();
    final ultimo = _ultimoToque;
    if (ultimo == null || ahora.difference(ultimo).inSeconds >= 60) {
      _ultimoToque = ahora;
      try {
        await repo.tocarParticipante(s.sesionId, s.usuario.id);
      } catch (_) {
        // Heartbeat best-effort: no debe romper la operación.
      }
    }
    return true;
  }
}
