import 'package:flutter/material.dart';

import '../../../../core/models/hosteleria_models.dart';
import '../../../../core/models/pos_models.dart';
import '../../data/grupo_models.dart';
import 'checkin_seccion_ui.dart';

String _fmt(DateTime d) => '${d.day.toString().padLeft(2, '0')}/'
    '${d.month.toString().padLeft(2, '0')}/${d.year}';

/// Sección "Estadía" del check-in: habitación, grupo, modalidad (noche/OP),
/// fechas de entrada y salida, noches a cobrar o bloque de horas.
class EstadiaSeccion extends StatelessWidget {
  const EstadiaSeccion({
    super.key,
    required this.habitaciones,
    required this.habitacion,
    this.habitacionFija,
    required this.grupos,
    required this.grupoId,
    required this.cargandoGrupos,
    required this.guardando,
    required this.ingreso,
    required this.salida,
    required this.modalidad,
    required this.bloqueHoras,
    required this.noches,
    required this.onHabitacionChanged,
    required this.onGrupoChanged,
    required this.onNuevoGrupo,
    required this.onModalidadChanged,
    required this.onIngresoChanged,
    required this.onSalidaChanged,
    required this.onNochesChanged,
    required this.onBloqueChanged,
  });

  final List<Habitacion> habitaciones;
  final Habitacion? habitacion;

  /// Habitación o reserva que fija la selección (sin dropdown).
  final Object? habitacionFija;

  final List<HostelGrupo> grupos;
  final int? grupoId;
  final bool cargandoGrupos;
  final bool guardando;
  final DateTime ingreso;
  final DateTime salida;
  final ModalidadEstancia modalidad;
  final int bloqueHoras;
  final int noches;
  final ValueChanged<int> onHabitacionChanged;
  final ValueChanged<int?> onGrupoChanged;
  final VoidCallback onNuevoGrupo;
  final ValueChanged<ModalidadEstancia> onModalidadChanged;
  final ValueChanged<DateTime> onIngresoChanged;
  final ValueChanged<DateTime> onSalidaChanged;
  final ValueChanged<int> onNochesChanged;
  final ValueChanged<int> onBloqueChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SeccionTitulo(titulo: 'Estadía'),
        const SizedBox(height: 8),
        _habitacionSelector(),
        const SizedBox(height: 12),
        _grupoSelector(),
        const SizedBox(height: 12),
        _modalidadSelector(),
        const SizedBox(height: 12),
        if (modalidad == ModalidadEstancia.noche) ...[
          Row(
            children: [
              Expanded(
                  child: _fechaBoton(
                      'Entrada', ingreso, () => _pedirFecha(context, true))),
              const SizedBox(width: 8),
              Expanded(
                  child: _fechaBoton(
                      'Salida', salida, () => _pedirFecha(context, false))),
            ],
          ),
          const SizedBox(height: 12),
          _selectorNoches(),
        ] else
          Row(
            children: [
              Expanded(
                  child: _fechaBoton(
                      'Entrada', ingreso, () => _pedirFecha(context, true))),
              const SizedBox(width: 8),
              Expanded(child: _bloqueSelector()),
            ],
          ),
      ],
    );
  }

  Future<void> _pedirFecha(BuildContext context, bool esIngreso) async {
    final base = esIngreso ? ingreso : salida;
    final primera =
        esIngreso ? DateTime.now() : ingreso.add(const Duration(days: 1));
    final d = await showDatePicker(
      context: context,
      initialDate: base.isAfter(primera) ? base : primera,
      firstDate: esIngreso ? DateTime.now() : primera,
      lastDate: DateTime.now().add(const Duration(days: 366)),
    );
    if (d == null) return;
    if (esIngreso) {
      onIngresoChanged(d);
    } else {
      onSalidaChanged(d);
    }
  }

  Widget _habitacionSelector() {
    final fija = habitacionFija;
    if (fija != null) {
      final h = habitacion;
      return InputDecorator(
        decoration: const InputDecoration(
          labelText: 'Habitación',
          border: OutlineInputBorder(),
        ),
        child: Text(h == null
            ? 'Habitación'
            : '${h.numero}${h.tipo != null ? ' · ${h.tipo}' : ''} '
                '(cap. ${h.maxPersonas})'),
      );
    }
    return DropdownButtonFormField<int>(
      initialValue: habitacion?.id,
      decoration: const InputDecoration(
        labelText: 'Habitación',
        border: OutlineInputBorder(),
      ),
      items: [
        for (final h in habitaciones)
          DropdownMenuItem(
            value: h.id,
            child:
                Text('${h.numero} · ${h.tipo ?? ''} (cap. ${h.maxPersonas})'),
          ),
      ],
      onChanged: (id) {
        if (id != null) onHabitacionChanged(id);
      },
    );
  }

  /// Selector del grupo de habitaciones (empresa/evento) al que pertenece la
  /// estancia, con opción de crear uno nuevo sin salir del diálogo.
  Widget _grupoSelector() {
    final valor = grupoId != null && grupos.any((g) => g.id == grupoId)
        ? grupoId
        : null;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: DropdownButtonFormField<int?>(
            key: ValueKey('grupo-${grupos.length}-$valor'),
            initialValue: valor,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Grupo (opcional)',
              border: OutlineInputBorder(),
              contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            ),
            items: [
              const DropdownMenuItem<int?>(
                value: null,
                child: Text('Sin grupo'),
              ),
              for (final g in grupos)
                DropdownMenuItem<int?>(
                  value: g.id,
                  child: Text(g.nombre, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: guardando ? null : onGrupoChanged,
          ),
        ),
        const SizedBox(width: 6),
        IconButton(
          tooltip: 'Nuevo grupo',
          onPressed: guardando || cargandoGrupos ? null : onNuevoGrupo,
          icon: cargandoGrupos
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.add_circle_outline),
        ),
      ],
    );
  }

  Widget _fechaBoton(String label, DateTime fecha, VoidCallback onTap) {
    return OutlinedButton.icon(
      icon: const Icon(Icons.calendar_today, size: 16),
      label: Text('$label: ${_fmt(fecha)}'),
      onPressed: guardando ? null : onTap,
    );
  }

  Widget _modalidadSelector() {
    return SegmentedButton<ModalidadEstancia>(
      segments: const [
        ButtonSegment(
          value: ModalidadEstancia.noche,
          label: Text('Por noche'),
          icon: Icon(Icons.nights_stay_outlined),
        ),
        ButtonSegment(
          value: ModalidadEstancia.horas,
          label: Text('Por horas (OP)'),
          icon: Icon(Icons.timer_outlined),
        ),
      ],
      selected: {modalidad},
      onSelectionChanged: (s) {
        if (guardando) return;
        onModalidadChanged(s.first);
      },
    );
  }

  Widget _selectorNoches() {
    final n = noches < 1 ? 1 : noches;
    return Row(
      children: [
        Expanded(
          child: InputDecorator(
            decoration: const InputDecoration(
              labelText: 'Noches a cobrar',
              border: OutlineInputBorder(),
              contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            ),
            child: Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.remove_circle_outline),
                  tooltip: 'Menos noches',
                  onPressed: guardando || n <= 1
                      ? null
                      : () => onNochesChanged(n - 1),
                ),
                Expanded(
                  child: Text(
                    '$n noche${n == 1 ? '' : 's'}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.add_circle_outline),
                  tooltip: 'Más noches',
                  onPressed: guardando ? null : () => onNochesChanged(n + 1),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _bloqueSelector() {
    const opciones = [1, 2, 3, 4, 6];
    final valor = opciones.contains(bloqueHoras) ? bloqueHoras : 3;
    return DropdownButtonFormField<int>(
      initialValue: valor,
      decoration: const InputDecoration(
        labelText: 'Bloque',
        border: OutlineInputBorder(),
      ),
      items: const [
        DropdownMenuItem(value: 1, child: Text('1 hora')),
        DropdownMenuItem(value: 2, child: Text('2 horas')),
        DropdownMenuItem(value: 3, child: Text('3 horas (OP)')),
        DropdownMenuItem(value: 4, child: Text('4 horas')),
        DropdownMenuItem(value: 6, child: Text('6 horas')),
      ],
      onChanged: guardando ? null : (v) => onBloqueChanged(v ?? 3),
    );
  }
}
