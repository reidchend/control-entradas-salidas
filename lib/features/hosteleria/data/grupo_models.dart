import '../../../core/models/hosteleria_models.dart';

/// Una estancia dentro de un grupo, con su deuda pendiente.
class GrupoEstancia {
  const GrupoEstancia({
    required this.reserva,
    required this.deuda,
  });

  final HostelReserva reserva;
  final double deuda;

  String get habitacion => reserva.habitacionNumero ?? '—';
  String get huesped => reserva.huespedNombre ?? 'Cliente';
  bool get tieneDeuda => deuda > 0.005;
}

/// Grupo con sus habitaciones agrupadas y el total pendiente.
class GrupoResumen {
  const GrupoResumen({
    required this.grupo,
    required this.estancias,
  });

  final HostelGrupo grupo;
  final List<GrupoEstancia> estancias;

  double get deudaTotal => estancias.fold(0.0, (sum, e) => sum + e.deuda);

  int get habitaciones => estancias.length;

  bool get tieneDeuda => deudaTotal > 0.005;

  /// Estancia cuyo titular es el líder del grupo (si sigue perteneciendo).
  GrupoEstancia? get liderEstancia {
    final id = grupo.liderHuespedId;
    if (id == null) return null;
    for (final estancia in estancias) {
      if (estancia.reserva.huespedId == id) return estancia;
    }
    return null;
  }

  /// Nombre del líder, o `null` si el grupo aún no tiene uno asignado.
  String? get liderNombre => liderEstancia?.huesped;

  bool get tieneLider => liderEstancia != null;
}
