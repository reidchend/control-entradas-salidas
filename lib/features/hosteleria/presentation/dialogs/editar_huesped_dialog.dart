/// Edición de la ficha de un huésped ya registrado (por ejemplo, el titular
/// de una estancia en curso). Devuelve `true` si se guardaron los cambios.
library;

import 'package:flutter/material.dart';

import '../../../../core/models/hosteleria_models.dart';
import '../../../../core/utils/modal_sizing.dart';
import '../../data/hosteleria_repository.dart';
import '../forms/huesped_draft.dart';
import '../widgets/huesped_form.dart';

Future<bool> showEditarHuespedDialog(
  BuildContext context, {
  required HosteleriaRepository repo,
  required HostelHuesped huesped,
  String titulo = 'Editar ficha de registro',
}) async {
  final guardado = await showDialog<bool>(
    context: context,
    builder: (_) => _EditarHuespedDialog(
      repo: repo,
      huesped: huesped,
      titulo: titulo,
    ),
  );
  return guardado ?? false;
}

class _EditarHuespedDialog extends StatefulWidget {
  const _EditarHuespedDialog({
    required this.repo,
    required this.huesped,
    required this.titulo,
  });

  final HosteleriaRepository repo;
  final HostelHuesped huesped;
  final String titulo;

  @override
  State<_EditarHuespedDialog> createState() => _EditarHuespedDialogState();
}

class _EditarHuespedDialogState extends State<_EditarHuespedDialog> {
  late final HuespedDraft _draft;
  bool _guardando = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _draft = HuespedDraft.desde(widget.huesped);
  }

  Future<void> _guardar() async {
    final error = _draft.errorValidacion;
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    setState(() {
      _guardando = true;
      _error = '';
    });
    try {
      await widget.repo.saveHuesped(
        id: _draft.huespedId,
        nombre: _draft.nombre,
        apellido: _draft.apellido,
        tipoDocumento: _draft.tipoDocumento,
        numeroDocumento: _draft.numeroDocumento,
        fechaNacimiento: _draft.fechaNacimiento,
        estadoCivil: _draft.estadoCivil,
        nacionalidad: _draft.nacionalidad,
        profesion: _draft.profesion,
        procedencia: _draft.procedencia,
        destino: _draft.destino,
        telefono: _draft.telefono,
        correo: _draft.correo,
        notas: _draft.notas,
      );
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _guardando = false;
        _error = 'No se pudo guardar: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text(widget.titulo),
      content: SizedBox(
        width: modalContentWidth(context, max: 620),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              HuespedForm(
                draft: _draft,
                onChanged: () => setState(() {}),
              ),
              if (_error.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(_error, style: TextStyle(color: scheme.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _guardando ? null : () => Navigator.pop(context, false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _guardando ? null : _guardar,
          child: _guardando
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Guardar cambios'),
        ),
      ],
    );
  }
}
