import 'package:flutter/material.dart';

import '../../../../core/models/hosteleria_models.dart';
import '../../../../core/theme/app_theme.dart';

/// Paso 1 del check-in: identificación del cliente por documento.
///
/// El buscador vive en el padre (controlador del diálogo); esta sección pinta
/// el tipo de documento, el campo con búsqueda y el banner del resultado.
class ClienteIdentificacionSeccion extends StatelessWidget {
  const ClienteIdentificacionSeccion({
    super.key,
    required this.tipoDoc,
    required this.docCtrl,
    required this.docFocus,
    required this.buscando,
    required this.guardando,
    required this.clienteListo,
    required this.clienteExistente,
    required this.titularEtiqueta,
    required this.formVersion,
    required this.error,
    required this.onTipoDocChanged,
    required this.onDocChanged,
    required this.onBuscar,
    required this.onLimpiar,
  });

  final String tipoDoc;
  final TextEditingController docCtrl;
  final FocusNode docFocus;
  final bool buscando;
  final bool guardando;
  final bool clienteListo;
  final bool clienteExistente;
  final String titularEtiqueta;
  final int formVersion;
  final String error;
  final ValueChanged<String> onTipoDocChanged;
  final ValueChanged<String> onDocChanged;
  final VoidCallback onBuscar;
  final VoidCallback onLimpiar;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.badge_outlined, size: 18, color: scheme.primary),
              const SizedBox(width: 6),
              Text(
                'Identificación del cliente',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 150,
                child: DropdownButtonFormField<String>(
                  key: ValueKey('tipo-doc-$formVersion'),
                  initialValue: DocumentoTipo.opciones.contains(tipoDoc)
                      ? tipoDoc
                      : DocumentoTipo.cedula,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Tipo',
                    border: OutlineInputBorder(),
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                  ),
                  items: [
                    for (final t in DocumentoTipo.opciones)
                      DropdownMenuItem(
                        value: t,
                        child: Text(
                          DocumentoTipo.label(t),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: guardando
                      ? null
                      : (v) => onTipoDocChanged(v ?? DocumentoTipo.cedula),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 230,
                child: TextField(
                  controller: docCtrl,
                  focusNode: docFocus,
                  autofocus: !clienteListo,
                  enabled: !guardando,
                  textInputAction: TextInputAction.search,
                  textCapitalization: TextCapitalization.characters,
                  decoration: InputDecoration(
                    labelText: 'N° de documento',
                    hintText: 'Ej: V-12345678',
                    border: const OutlineInputBorder(),
                    helperText: clienteListo
                        ? 'Enter para buscar otro cliente'
                        : 'Enter para buscar',
                    helperMaxLines: 1,
                    suffixIcon: buscando
                        ? const Padding(
                            padding: EdgeInsets.all(12),
                            child: SizedBox(
                              width: 18,
                              height: 18,
                              child:
                                  CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        : IconButton(
                            tooltip: 'Buscar cliente',
                            icon: const Icon(Icons.search),
                            onPressed: guardando ? null : onBuscar,
                          ),
                  ),
                  onChanged: onDocChanged,
                  onSubmitted: (_) => onBuscar(),
                ),
              ),
              if (clienteExistente) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: _bannerCliente(
                    context,
                    color: appColor(context, 'success'),
                    icon: Icons.verified_user_outlined,
                    texto: 'Cliente registrado: $titularEtiqueta. '
                        'Revise o actualice sus datos.',
                    accion: TextButton(
                      onPressed: guardando ? null : onLimpiar,
                      child: const Text('Cambiar'),
                    ),
                  ),
                ),
              ] else if (clienteListo) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: _bannerCliente(
                    context,
                    color: appColor(context, 'info'),
                    icon: Icons.person_add_alt_1_outlined,
                    texto:
                        'Cliente nuevo: complete los datos para registrarlo.',
                  ),
                ),
              ],
            ],
          ),
          if (error.isNotEmpty) ...[
            const SizedBox(height: 10),
            SelectableText(
              error,
              style: TextStyle(color: scheme.error),
            ),
          ],
        ],
      ),
    );
  }

  Widget _bannerCliente(
    BuildContext context, {
    required Color color,
    required IconData icon,
    required String texto,
    Widget? accion,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              texto,
              style: TextStyle(
                fontSize: 12.5,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ),
          if (accion != null) accion,
        ],
      ),
    );
  }
}

/// Ayuda mostrada mientras no se ha buscado el documento del cliente.
class PistaDocumento extends StatelessWidget {
  const PistaDocumento({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline, size: 18, color: scheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Busque al cliente por documento para continuar. Si no '
              'existe, se abrirá el formulario para registrarlo.',
              style: TextStyle(
                fontSize: 12.5,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
