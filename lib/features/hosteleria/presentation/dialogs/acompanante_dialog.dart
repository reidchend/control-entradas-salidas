import 'package:flutter/material.dart';

import '../../../../core/models/hosteleria_models.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/hosteleria_repository.dart';
import '../forms/huesped_draft.dart';
import '../widgets/huesped_form.dart';

/// Diálogo para capturar/editar los datos de un acompañante.
///
/// Igual que el check-in del titular, empieza buscando por documento: si el
/// acompañante ya está registrado se cargan sus datos (y su id, para no
/// duplicarlo al guardar); si no existe se conserva el documento y se pide el
/// resto. Retorna el [HuespedDraft] aceptado o `null` si se cancela.
Future<HuespedDraft?> showAcompananteDialog(
  BuildContext context, {
  required HosteleriaRepository repo,
  HuespedDraft? inicial,
}) {
  return showDialog<HuespedDraft>(
    context: context,
    builder: (_) => _AcompananteDialog(repo: repo, inicial: inicial),
  );
}

class _AcompananteDialog extends StatefulWidget {
  const _AcompananteDialog({
    required this.repo,
    this.inicial,
  });

  final HosteleriaRepository repo;
  final HuespedDraft? inicial;

  @override
  State<_AcompananteDialog> createState() => _AcompananteDialogState();
}

class _AcompananteDialogState extends State<_AcompananteDialog> {
  late final HuespedDraft _draft;
  final _docCtrl = TextEditingController();
  final _docFocus = FocusNode();

  String _tipoDoc = DocumentoTipo.cedula;
  bool _buscando = false;
  bool _listo = false;
  bool _existente = false;
  String _errorBusqueda = '';
  String _error = '';

  /// Fuerza la reconstrucción de [HuespedForm] al reemplazar el draft.
  int _formVersion = 0;

  /// Editando un acompañante ya agregado se muestra el formulario directo;
  /// al agregar uno nuevo siempre se pasa primero por la búsqueda.
  bool get _desdeBusqueda => widget.inicial == null;

  @override
  void initState() {
    super.initState();
    final ini = widget.inicial;
    if (ini != null) {
      _draft = ini.copia();
      _docCtrl.text = _draft.numeroDocumento;
      _tipoDoc = ini.tipoDocumento;
      _listo = true;
      _existente = ini.huespedId != null;
    } else {
      _draft = HuespedDraft();
      Future.delayed(Duration.zero, () => _docFocus.requestFocus());
    }
  }

  @override
  void dispose() {
    _docCtrl.dispose();
    _docFocus.dispose();
    super.dispose();
  }

  Future<void> _buscar() async {
    final doc = _docCtrl.text.trim();
    if (doc.isEmpty) {
      setState(() {
        _errorBusqueda = 'Escriba el número de documento del acompañante.';
      });
      _docFocus.requestFocus();
      return;
    }
    setState(() {
      _buscando = true;
      _errorBusqueda = '';
    });
    try {
      // Mismo método que usa el check-in del titular.
      final huesped = await widget.repo.buscarHuespedPorDocumento(doc);
      if (!mounted) return;
      setState(() {
        _buscando = false;
        _listo = true;
        _formVersion++;
        if (huesped != null) {
          _draft = HuespedDraft.desde(huesped);
          _existente = true;
        } else {
          _draft = HuespedDraft()
            ..tipoDocumento = _tipoDoc
            ..numeroDocumento = doc;
          _existente = false;
        }
        _docCtrl.text = _draft.numeroDocumento;
        _error = '';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _buscando = false;
        _errorBusqueda = 'Error al buscar: $e';
      });
    }
  }

  void _cambiar() {
    setState(() {
      _listo = false;
      _existente = false;
      _draft = HuespedDraft();
      _tipoDoc = DocumentoTipo.cedula;
      _docCtrl.clear();
      _errorBusqueda = '';
      _error = '';
      _formVersion++;
    });
    _docFocus.requestFocus();
  }

  void _aceptar() {
    final err = _draft.errorValidacion;
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    // El buscador ya dejó el documento correcto en el draft (el del huésped
    // existente o el escrito para uno nuevo); no lo sobrescribimos para no
    // perder el tipo de documento cargado.
    Navigator.pop(context, _draft);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bannerColor =
        _existente ? appColor(context, 'success') : scheme.primary;
    return AlertDialog(
      title: Text(_listo ? 'Datos del acompañante' : 'Buscar acompañante'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!_listo) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color:
                        scheme.surfaceContainerHighest.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: scheme.outlineVariant),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.badge_outlined,
                              size: 18, color: scheme.primary),
                          const SizedBox(width: 6),
                          const Text('Identificación del acompañante',
                              style: TextStyle(fontWeight: FontWeight.w600)),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 150,
                            child: DropdownButtonFormField<String>(
                              initialValue:
                                  DocumentoTipo.opciones.contains(_tipoDoc)
                                      ? _tipoDoc
                                      : DocumentoTipo.cedula,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Tipo',
                                border: OutlineInputBorder(),
                                contentPadding: EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 14),
                              ),
                              items: [
                                for (final t in DocumentoTipo.opciones)
                                  DropdownMenuItem(
                                    value: t,
                                    child: Text(DocumentoTipo.label(t),
                                        overflow: TextOverflow.ellipsis),
                                  ),
                              ],
                              onChanged: _buscando
                                  ? null
                                  : (v) => setState(
                                        () => _tipoDoc =
                                            v ?? DocumentoTipo.cedula,
                                      ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: _docCtrl,
                              focusNode: _docFocus,
                              autofocus: true,
                              enabled: !_buscando,
                              textInputAction: TextInputAction.search,
                              textCapitalization: TextCapitalization.characters,
                              decoration: InputDecoration(
                                labelText: 'N° de documento',
                                hintText: 'Ej: V-12345678',
                                border: const OutlineInputBorder(),
                                helperText:
                                    'Escriba el documento y presione Enter',
                                suffixIcon: _buscando
                                    ? const Padding(
                                        padding: EdgeInsets.all(12),
                                        child: SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                              strokeWidth: 2),
                                        ),
                                      )
                                    : IconButton(
                                        tooltip: 'Buscar acompañante',
                                        icon: const Icon(Icons.search),
                                        onPressed: _buscar,
                                      ),
                              ),
                              onChanged: (v) {
                                _draft.numeroDocumento = v;
                                _draft.tipoDocumento = _tipoDoc;
                              },
                              onSubmitted: (_) => _buscar(),
                            ),
                          ),
                        ],
                      ),
                      if (_errorBusqueda.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(_errorBusqueda,
                            style: TextStyle(color: scheme.error)),
                      ],
                    ],
                  ),
                ),
              ] else ...[
                Container(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                  decoration: BoxDecoration(
                    color: bannerColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                    border:
                        Border.all(color: bannerColor.withValues(alpha: 0.4)),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _existente
                            ? Icons.verified_user_outlined
                            : Icons.person_add_alt_1_outlined,
                        size: 18,
                        color: bannerColor,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _existente
                              ? 'Acompañante registrado: ${_draft.etiqueta}. '
                                  'Se cargaron sus datos.'
                              : 'Acompañante nuevo: complete los datos '
                                  'para registrarlo.',
                          style: const TextStyle(fontSize: 12.5),
                        ),
                      ),
                      TextButton(
                        onPressed: _cambiar,
                        child: const Text('Cambiar'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                HuespedForm(
                  key: ValueKey(_formVersion),
                  draft: _draft,
                  mostrarDocumento: !_desdeBusqueda,
                  autofocus: !_existente,
                  onChanged: () => setState(() {}),
                ),
              ],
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
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        if (_listo)
          FilledButton(
            onPressed: _aceptar,
            child: const Text('Aceptar'),
          )
        else
          FilledButton.icon(
            onPressed: _buscando ? null : _buscar,
            icon: const Icon(Icons.search),
            label: const Text('Buscar'),
          ),
      ],
    );
  }
}
