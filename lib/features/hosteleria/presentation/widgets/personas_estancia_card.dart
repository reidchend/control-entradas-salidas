/// Acompañantes y vehículos registrados en una estancia.
///
/// [PersonasEstanciaCard] los carga desde `hosteleria_reserva_personas` y
/// `hosteleria_vehiculos`; [PersonasEstanciaContenido] es la parte visual y
/// recibe los datos ya cargados (también se usa en pruebas de widget).
library;

import 'package:flutter/material.dart';

import '../../../../core/models/hosteleria_models.dart';
import '../../data/hosteleria_repository.dart';
import '../forms/huesped_draft.dart';
import '../dialogs/acompanante_dialog.dart';
import '../dialogs/agregar_vehiculo_dialog.dart';
import '../dialogs/editar_huesped_dialog.dart';

class PersonasEstanciaCard extends StatefulWidget {
  const PersonasEstanciaCard({
    super.key,
    required this.reserva,
    required this.repo,
    this.capacidadMax = 0,
    this.onChanged,
  });

  final HostelReserva reserva;
  final HosteleriaRepository repo;

  /// Capacidad máxima de la habitación (titular + acompañantes).
  /// `0` o negativo significa sin límite conocido.
  final int capacidadMax;

  /// Se llama después de agregar una persona o un vehículo.
  final VoidCallback? onChanged;

  @override
  State<PersonasEstanciaCard> createState() => _PersonasEstanciaCardState();
}

class _PersonasEstanciaCardState extends State<PersonasEstanciaCard> {
  bool _cargando = true;
  bool _agregando = false;
  String? _error;
  List<HostelPersona> _personas = const [];
  List<HostelVehiculo> _vehiculos = const [];

  bool get _puedeAgregarAcompanante =>
      widget.capacidadMax <= 0 || _personas.length < widget.capacidadMax;

  @override
  void initState() {
    super.initState();
    _cargarDatos(mostrarCarga: true);
  }

  Future<void> _cargarDatos({bool mostrarCarga = false}) async {
    if (mostrarCarga && mounted) {
      setState(() {
        _cargando = true;
        _error = null;
      });
    }
    try {
      final personas =
          await widget.repo.getPersonasDeReserva(widget.reserva.id);
      final vehiculos =
          await widget.repo.getVehiculosDeReserva(widget.reserva.id);
      if (!mounted) return;
      setState(() {
        _personas = personas;
        _vehiculos = vehiculos;
        _cargando = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'No se pudieron cargar los acompañantes: $e';
        _cargando = false;
      });
    }
  }

  Future<void> _agregarAcompanante() async {
    if (_agregando) return;
    if (!_puedeAgregarAcompanante) {
      _mensaje(
        'Capacidad completa: la habitación permite '
        '${widget.capacidadMax} persona(s).',
      );
      return;
    }
    final draft = await showAcompananteDialog(context, repo: widget.repo);
    if (draft == null || !mounted) return;
    setState(() => _agregando = true);
    try {
      final huesped = await _guardarDraft(draft);
      await widget.repo.agregarAcompananteAReserva(
        reservaId: widget.reserva.id,
        acompanante: huesped,
        capacidadMax: widget.capacidadMax,
      );
      await _cargarDatos();
      widget.onChanged?.call();
    } catch (e) {
      if (!mounted) return;
      _mensaje('No se pudo agregar el acompañante: $e');
    } finally {
      if (mounted) setState(() => _agregando = false);
    }
  }

  Future<void> _agregarVehiculo() async {
    if (_agregando) return;
    final vehiculo = await showAgregarVehiculoDialog(context);
    if (vehiculo == null || !mounted) return;
    setState(() => _agregando = true);
    try {
      await widget.repo.agregarVehiculoAReserva(
        reservaId: widget.reserva.id,
        vehiculo: vehiculo,
      );
      await _cargarDatos();
      widget.onChanged?.call();
    } catch (e) {
      if (!mounted) return;
      _mensaje('No se pudo agregar el vehículo: $e');
    } finally {
      if (mounted) setState(() => _agregando = false);
    }
  }

  Future<void> _editarPersona(HostelPersona persona) async {
    final huesped = persona.huesped;
    if (huesped == null) return;
    final guardado = await showEditarHuespedDialog(
      context,
      repo: widget.repo,
      huesped: huesped,
      titulo: 'Editar acompañante',
    );
    if (!guardado || !mounted) return;
    await _cargarDatos();
    widget.onChanged?.call();
  }

  Future<HostelHuesped> _guardarDraft(HuespedDraft d) =>
      widget.repo.saveHuesped(
        id: d.huespedId,
        nombre: d.nombre,
        apellido: d.apellido,
        tipoDocumento: d.tipoDocumento,
        numeroDocumento: d.numeroDocumento,
        fechaNacimiento: d.fechaNacimiento,
        estadoCivil: d.estadoCivil,
        nacionalidad: d.nacionalidad,
        profesion: d.profesion,
        procedencia: d.procedencia,
        destino: d.destino,
        telefono: d.telefono,
        correo: d.correo,
        notas: d.notas,
      );

  void _mensaje(String mensaje) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(mensaje)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PersonasEstanciaContenido(
      personas: _personas,
      vehiculos: _vehiculos,
      cargando: _cargando,
      error: _error,
      agregando: _agregando,
      puedeAgregarAcompanante: _puedeAgregarAcompanante,
      capacidadMax: widget.capacidadMax,
      onAgregarAcompanante: _agregarAcompanante,
      onAgregarVehiculo: _agregarVehiculo,
      onEditarPersona: _editarPersona,
    );
  }
}

class PersonasEstanciaContenido extends StatelessWidget {
  const PersonasEstanciaContenido({
    super.key,
    required this.personas,
    this.vehiculos = const [],
    this.cargando = false,
    this.error,
    this.agregando = false,
    this.puedeAgregarAcompanante = true,
    this.capacidadMax = 0,
    this.onAgregarAcompanante,
    this.onAgregarVehiculo,
    this.onEditarPersona,
  });

  final List<HostelPersona> personas;
  final List<HostelVehiculo> vehiculos;
  final bool cargando;
  final String? error;
  final bool agregando;
  final bool puedeAgregarAcompanante;
  final int capacidadMax;
  final VoidCallback? onAgregarAcompanante;
  final VoidCallback? onAgregarVehiculo;
  final void Function(HostelPersona persona)? onEditarPersona;

  bool get _mostrarAcciones =>
      !cargando && error == null && onAgregarAcompanante != null;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final texto = Theme.of(context).textTheme;
    final acompanantes = personas
        .where((p) => !p.esTitular && p.huesped != null)
        .toList(growable: false);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.28),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.groups_outlined, size: 20, color: scheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Acompañantes',
                  style: texto.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
              ),
              if (!cargando && error == null)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                  decoration: BoxDecoration(
                    color: scheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${acompanantes.length}',
                    style: texto.labelSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: scheme.onSecondaryContainer,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (cargando)
            Row(
              children: [
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 10),
                Text(
                  'Cargando acompañantes…',
                  style: texto.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            )
          else if (error != null)
            Text(
              error!,
              style: texto.bodySmall?.copyWith(color: scheme.error),
            )
          else if (acompanantes.isEmpty)
            Text(
              'Sin acompañantes registrados.',
              style: texto.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            )
          else
            for (final persona in acompanantes)
              _PersonaRow(
                persona: persona,
                onEditar: onEditarPersona == null
                    ? null
                    : () => onEditarPersona!(persona),
              ),
          if (!cargando && error == null && vehiculos.isNotEmpty) ...[
            Divider(height: 22, color: scheme.outlineVariant),
            Row(
              children: [
                Icon(Icons.directions_car_outlined,
                    size: 18, color: scheme.primary),
                const SizedBox(width: 8),
                Text(
                  vehiculos.length == 1
                      ? 'Vehículo'
                      : 'Vehículos (${vehiculos.length})',
                  style: texto.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            for (final v in vehiculos)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Text(
                  (v.modelo == null || v.modelo!.trim().isEmpty)
                      ? v.placa
                      : '${v.placa} · ${v.modelo}',
                  style: texto.bodyMedium?.copyWith(
                    color: scheme.onSurface,
                  ),
                ),
              ),
          ],
          if (_mostrarAcciones) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: agregando || !puedeAgregarAcompanante
                      ? null
                      : onAgregarAcompanante,
                  icon: const Icon(Icons.person_add_alt_1_outlined, size: 18),
                  label: const Text('Agregar acompañante'),
                ),
                OutlinedButton.icon(
                  onPressed: agregando ? null : onAgregarVehiculo,
                  icon: const Icon(Icons.directions_car_outlined, size: 18),
                  label: const Text('Agregar vehículo'),
                ),
              ],
            ),
            if (!puedeAgregarAcompanante && capacidadMax > 0) ...[
              const SizedBox(height: 6),
              Text(
                'Capacidad completa: ${personas.length}/$capacidadMax personas.',
                style: texto.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _PersonaRow extends StatelessWidget {
  const _PersonaRow({required this.persona, this.onEditar});

  final HostelPersona persona;
  final VoidCallback? onEditar;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final texto = Theme.of(context).textTheme;
    final h = persona.huesped;
    final nombre = h?.nombreCompleto ?? '';
    final doc = h?.documento;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          CircleAvatar(
            radius: 15,
            backgroundColor: scheme.primaryContainer,
            child: Text(
              _iniciales(nombre),
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: scheme.onPrimaryContainer,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  nombre.isEmpty ? 'Acompañante sin nombre' : nombre,
                  style: texto.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
                  ),
                ),
                if (doc != null && doc.trim().isNotEmpty)
                  Text(
                    'Documento: $doc',
                    style: texto.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          if (onEditar != null)
            IconButton(
              tooltip: 'Editar acompañante',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.edit_outlined, size: 18),
              onPressed: onEditar,
            ),
        ],
      ),
    );
  }
}

String _iniciales(String nombre) {
  final partes =
      nombre.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (partes.isEmpty) return '?';
  return partes.take(2).map((p) => p[0].toUpperCase()).join();
}
