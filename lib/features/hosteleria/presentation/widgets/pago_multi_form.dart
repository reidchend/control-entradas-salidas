/// Panel de cobro con uno o varios métodos de pago.
///
/// Flujo pensado para el mostrador:
/// 1. Se muestra un grid con todos los métodos activos y su moneda.
/// 2. Al tocar una tarjeta se abre el formulario de ese método.
/// 3. Cada cobro confirmado se acumula en una lista.
/// 4. El total se puede cubrir con varios métodos y, si sobra, queda como
///    saldo a favor del cliente.
///
/// La moneda del libro siempre es el dólar. Los métodos en bolívares guardan
/// el monto original en Bs y su equivalente en USD usando [tasa].
library;

import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formato_moneda.dart';
import '../../data/metodo_pago_models.dart';
import 'metodo_pago_visual.dart';

class PagoMultiForm extends StatefulWidget {
  const PagoMultiForm({
    super.key,
    required this.metodos,
    required this.total,
    required this.tasa,
    required this.onLineasChanged,
    this.credito = 0,
    this.onEditarTasa,
    this.tasaActualizadaEn = '',
    this.titulo = '¿Cómo paga el cliente?',
    this.subtitulo =
        'Toque un método para cargar el formulario. Puede combinar varios.',
  });

  final List<MetodoPago> metodos;

  /// Total de la deuda que se está cobrando (en USD).
  final double total;

  /// Saldo a favor que se aplicará además de los cobros.
  final double credito;

  /// Tasa Bs por dólar (0 si todavía no se configuró).
  final double tasa;
  final String tasaActualizadaEn;

  /// Se llama cada vez que se agrega o elimina una línea de cobro.
  final ValueChanged<List<LineaPago>> onLineasChanged;

  /// Abre el diálogo para cambiar la tasa. Si es null no se muestra el botón.
  final VoidCallback? onEditarTasa;

  final String titulo;
  final String subtitulo;

  @override
  State<PagoMultiForm> createState() => _PagoMultiFormState();
}

class _PagoMultiFormState extends State<PagoMultiForm> {
  final TextEditingController _montoCtrl = TextEditingController();
  final Map<String, TextEditingController> _datosCtrl = {};

  List<LineaPago> _lineas = const [];
  String? _codigoAbierto;
  bool _entradaBs = false;
  String _error = '';

  MetodoPago? get _metodoAbierto {
    for (final m in widget.metodos) {
      if (m.codigo == _codigoAbierto) return m;
    }
    return null;
  }

  double get _totalLineas =>
      _lineas.fold<double>(0, (sum, linea) => sum + linea.montoUsd);

  double get _restante => widget.total - widget.credito - _totalLineas;
  double get _sobra => _restante < 0 ? -_restante : 0;

  @override
  void dispose() {
    _montoCtrl.dispose();
    _disposeDatos();
    super.dispose();
  }

  void _disposeDatos() {
    for (final ctrl in _datosCtrl.values) {
      ctrl.dispose();
    }
    _datosCtrl.clear();
  }

  TextEditingController _controlDato(MetodoPago metodo, String requisito) {
    final clave = '${metodo.codigo}|$requisito';
    return _datosCtrl.putIfAbsent(clave, TextEditingController.new);
  }

  void _abrirFormulario(MetodoPago metodo) {
    for (final requisito in metodo.requisitos) {
      if (!MetodoPagoRequisito.esDato(requisito)) continue;
      _controlDato(metodo, requisito).clear();
    }
    setState(() {
      _codigoAbierto = metodo.codigo;
      _entradaBs = metodo.esBs;
      _error = '';
      final sugerido = _restante > 0.005 ? _restante : 0.0;
      if (sugerido <= 0) {
        _montoCtrl.text = '';
      } else if (metodo.esBs && widget.tasa > 0) {
        _montoCtrl.text = (sugerido * widget.tasa).toStringAsFixed(2);
      } else {
        _montoCtrl.text = sugerido.toStringAsFixed(2);
      }
    });
  }

  void _cerrarFormulario() {
    setState(() {
      _codigoAbierto = null;
      _entradaBs = false;
      _error = '';
      _montoCtrl.clear();
    });
  }

  void _cambiarEntrada(bool bs) {
    final actual =
        double.tryParse(_montoCtrl.text.trim().replaceAll(',', '.')) ?? 0;
    if (actual > 0 && widget.tasa > 0) {
      final convertido = bs ? actual * widget.tasa : actual / widget.tasa;
      _montoCtrl.text = convertido.toStringAsFixed(2);
    }
    setState(() => _entradaBs = bs);
  }

  double get _montoOriginal =>
      double.tryParse(_montoCtrl.text.trim().replaceAll(',', '.')) ?? 0;

  /// Convierte lo escrito al importe en USD que se guarda en el libro.
  double get _montoUsd {
    final monto = _montoOriginal;
    final metodo = _metodoAbierto;
    if (metodo == null) return 0;
    if (!metodo.esBs) return monto;
    if (widget.tasa <= 0) return 0;
    if (_entradaBs) return monto / widget.tasa;
    return monto;
  }

  double _redondear(double valor) => (valor * 100).roundToDouble() / 100;

  void _agregarLinea() {
    final metodo = _metodoAbierto;
    if (metodo == null) return;
    if (_montoOriginal <= 0) {
      setState(() => _error = 'Escriba el monto que entrega el cliente.');
      return;
    }
    if (metodo.esBs && widget.tasa <= 0) {
      setState(() => _error = 'Configure la tasa de cambio para cobrar en Bs.');
      return;
    }
    final datos = <String, String>{};
    for (final requisito in metodo.requisitos) {
      if (!MetodoPagoRequisito.esDato(requisito)) continue;
      final valor = _controlDato(metodo, requisito).text.trim();
      if (valor.isEmpty) {
        setState(() =>
            _error = 'Complete "${MetodoPagoRequisito.etiqueta(requisito)}".');
        return;
      }
      datos[requisito] = valor;
    }

    final usd = _redondear(_montoUsd);
    if (usd <= 0) {
      setState(() => _error = 'El monto no produce un importe válido en USD.');
      return;
    }
    final original = metodo.esBs
        ? _redondear(_entradaBs ? _montoOriginal : _montoOriginal * widget.tasa)
        : _redondear(_montoOriginal);

    setState(() {
      _lineas = [
        ..._lineas,
        LineaPago(
          metodo: metodo.codigo,
          montoUsd: usd,
          montoOriginal: original,
          moneda: metodo.moneda,
          tasa: metodo.esBs ? widget.tasa : 0,
          datos: datos,
        ),
      ];
      _error = '';
    });
    _cerrarFormulario();
    widget.onLineasChanged(_lineas);
  }

  void _quitarLinea(int index) {
    setState(() {
      _lineas = [..._lineas]..removeAt(index);
    });
    widget.onLineasChanged(_lineas);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.titulo,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
        ),
        const SizedBox(height: 2),
        Text(
          widget.subtitulo,
          style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 10),
        _tasaBanner(),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            final ancho = constraints.maxWidth;
            final columnas = ancho >= 720
                ? 4
                : ancho >= 480
                    ? 3
                    : 2;
            const separacion = 10.0;
            final itemWidth = (ancho - separacion * (columnas - 1)) / columnas;
            return Wrap(
              spacing: separacion,
              runSpacing: separacion,
              children: [
                for (final metodo in widget.metodos)
                  SizedBox(
                    width: itemWidth,
                    height: 88,
                    child: _MetodoTile(
                      metodo: metodo,
                      seleccionado: _codigoAbierto == metodo.codigo,
                      tasa: widget.tasa,
                      onTap: () => _abrirFormulario(metodo),
                    ),
                  ),
              ],
            );
          },
        ),
        if (_metodoAbierto != null) ...[
          const SizedBox(height: 10),
          _formulario(_metodoAbierto!),
        ],
        if (_lineas.isNotEmpty) ...[
          const SizedBox(height: 12),
          _listaLineas(),
        ],
        const SizedBox(height: 12),
        _resumen(),
      ],
    );
  }

  Widget _tasaBanner() {
    final scheme = Theme.of(context).colorScheme;
    final sinTasa = widget.tasa <= 0;
    final color =
        sinTasa ? appColor(context, 'warning') : scheme.onSurfaceVariant;
    final fecha = DateTime.tryParse(widget.tasaActualizadaEn);
    final fechaTexto = fecha == null
        ? ''
        : ' · ${fecha.day.toString().padLeft(2, '0')}/'
            '${fecha.month.toString().padLeft(2, '0')} '
            '${fecha.hour.toString().padLeft(2, '0')}:'
            '${fecha.minute.toString().padLeft(2, '0')}';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.30)),
      ),
      child: Row(
        children: [
          Icon(Icons.currency_exchange, size: 17, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              sinTasa
                  ? 'Tasa sin configurar: los métodos en Bs están bloqueados.'
                  : 'Tasa: Bs ${formatoTasa(widget.tasa)} por \$'
                      '$fechaTexto · los montos se muestran en USD y Bs.',
              style: TextStyle(fontSize: 11.5, color: color),
            ),
          ),
          if (widget.onEditarTasa != null)
            TextButton(
              onPressed: widget.onEditarTasa,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              child: Text(sinTasa ? 'Configurar' : 'Cambiar'),
            ),
        ],
      ),
    );
  }

  Widget _formulario(MetodoPago metodo) {
    final scheme = Theme.of(context).colorScheme;
    final color = MetodoPagoVisual.color(metodo.codigo);
    final conversion = _conversionTexto(metodo);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.30),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 15,
                backgroundColor: color.withValues(alpha: 0.16),
                child: Icon(
                  MetodoPagoVisual.icono(metodo.codigo),
                  size: 17,
                  color: color,
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Cobrar con ${metodo.nombre}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                    Text(
                      MetodoPagoVisual.descripcion(metodo.codigo),
                      style: TextStyle(
                        fontSize: 10.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Cerrar formulario',
                visualDensity: VisualDensity.compact,
                onPressed: _cerrarFormulario,
                icon: const Icon(Icons.close, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (metodo.esBs) ...[
            Row(
              children: [
                SegmentedButton<bool>(
                  style: const ButtonStyle(
                    visualDensity: VisualDensity.compact,
                  ),
                  segments: const [
                    ButtonSegment(value: true, label: Text('Bs')),
                    ButtonSegment(value: false, label: Text(r'$')),
                  ],
                  selected: {_entradaBs},
                  onSelectionChanged: (v) => _cambiarEntrada(v.first),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _entradaBs
                        ? 'Escriba el monto en bolívares'
                        : 'Escriba el monto en dólares',
                    style: TextStyle(
                      fontSize: 11,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
          ],
          TextField(
            controller: _montoCtrl,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Monto recibido',
              hintText: '0.00',
              prefixText: metodo.esBs && _entradaBs ? 'Bs ' : r'$ ',
              border: const OutlineInputBorder(),
              helperText: conversion,
              helperMaxLines: 2,
            ),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _agregarLinea(),
          ),
          for (final requisito in metodo.requisitos)
            if (MetodoPagoRequisito.esDato(requisito))
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: TextField(
                  controller: _controlDato(metodo, requisito),
                  keyboardType: _teclado(requisito),
                  maxLength: requisito == MetodoPagoRequisito.ultimosDigitos
                      ? 4
                      : null,
                  decoration: InputDecoration(
                    labelText: MetodoPagoRequisito.etiqueta(requisito),
                    border: const OutlineInputBorder(),
                    counterText: '',
                  ),
                ),
              ),
          if (_error.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              _error,
              style: TextStyle(color: scheme.error, fontSize: 12),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: _cerrarFormulario,
                child: const Text('Cancelar'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed:
                    metodo.esBs && widget.tasa <= 0 ? null : _agregarLinea,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Agregar cobro'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _conversionTexto(MetodoPago metodo) {
    final monto = _montoOriginal;
    if (monto <= 0) return 'El importe se verá en USD y Bs.';
    if (metodo.esBs) {
      if (widget.tasa <= 0) return 'Falta configurar la tasa de cambio.';
      if (_entradaBs) {
        return '≈ ${formatoMoneda(monto / widget.tasa)} · '
            'tasa ${formatoTasa(widget.tasa)} Bs/\$';
      }
      return '≈ Bs ${formatoBolivares(monto * widget.tasa)} · '
          'tasa ${formatoTasa(widget.tasa)} Bs/\$';
    }
    if (widget.tasa > 0) {
      return '≈ Bs ${formatoBolivares(monto * widget.tasa)} · '
          'tasa ${formatoTasa(widget.tasa)} Bs/\$';
    }
    return 'Los métodos en Bs necesitan la tasa de cambio.';
  }

  TextInputType _teclado(String requisito) => switch (requisito) {
        MetodoPagoRequisito.telefono ||
        MetodoPagoRequisito.ultimosDigitos =>
          TextInputType.number,
        MetodoPagoRequisito.correo => TextInputType.emailAddress,
        _ => TextInputType.text,
      };

  Widget _listaLineas() {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.25),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 4),
            child: Text(
              'Cobros de esta operación (${_lineas.length})',
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
            ),
          ),
          for (var i = 0; i < _lineas.length; i++) _lineaCobro(i, _lineas[i]),
          const Divider(height: 12),
          Row(
            children: [
              const SizedBox(width: 2),
              const Expanded(
                child: Text(
                  'Total en cobros',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
                ),
              ),
              Text(
                formatoMoneda(_totalLineas),
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 13.5,
                ),
              ),
              const SizedBox(width: 40),
            ],
          ),
        ],
      ),
    );
  }

  Widget _lineaCobro(int index, LineaPago linea) {
    final scheme = Theme.of(context).colorScheme;
    final color = MetodoPagoVisual.color(linea.metodo);
    final detalle = linea.esBs
        ? 'Bs ${formatoBolivares(linea.montoOriginal)}'
            '${linea.montoUsd > 0 ? ' ≈ ${formatoMoneda(linea.montoUsd)}' : ''}'
        : formatoMoneda(linea.montoOriginal) +
            (widget.tasa > 0 && linea.montoOriginal > 0
                ? ' ≈ Bs ${formatoBolivares(linea.montoOriginal * widget.tasa)}'
                : '');
    final extras = linea.datos.values.where((v) => v.trim().isNotEmpty);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Icon(
            MetodoPagoVisual.icono(linea.metodo),
            size: 17,
            color: color,
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  linea.catalogo.nombre,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  extras.isEmpty ? detalle : '$detalle · ${extras.join(' · ')}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          Text(
            formatoMoneda(linea.montoUsd),
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
          IconButton(
            tooltip: 'Quitar cobro',
            visualDensity: VisualDensity.compact,
            onPressed: () => _quitarLinea(index),
            icon: Icon(Icons.close, size: 16, color: scheme.error),
          ),
        ],
      ),
    );
  }

  Widget _resumen() {
    final scheme = Theme.of(context).colorScheme;
    final cubierto = _restante <= 0.005;
    late final IconData icono;
    late final Color color;
    late final String texto;
    if (widget.total <= 0.005) {
      (icono, color, texto) = (
        Icons.check_circle_outline,
        appColor(context, 'success'),
        'No se necesita cobro: el saldo a favor cubre la deuda.',
      );
    } else if (cubierto && _sobra > 0.005) {
      (icono, color, texto) = (
        Icons.account_balance_wallet_outlined,
        appColor(context, 'info'),
        'Sobra ${formatoMoneda(_sobra)}. Quedará como saldo a favor.',
      );
    } else if (cubierto) {
      (icono, color, texto) = (
        Icons.check_circle_outline,
        appColor(context, 'success'),
        'Cobro completo. La deuda seleccionada queda saldada.',
      );
    } else if (_totalLineas <= 0.005) {
      (icono, color, texto) = (
        Icons.info_outline,
        scheme.onSurfaceVariant,
        'Agregue uno o varios cobros para cubrir la deuda.',
      );
    } else {
      (icono, color, texto) = (
        Icons.warning_amber_outlined,
        appColor(context, 'warning'),
        'Faltan ${formatoMoneda(_restante)}. Quedarán como deuda.',
      );
    }

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            children: [
              _filaTotal('Total a cubrir', formatoMoneda(widget.total)),
              if (widget.credito > 0.005)
                _filaTotal(
                  'Saldo a favor aplicado',
                  '- ${formatoMoneda(widget.credito)}',
                  color: appColor(context, 'success'),
                ),
              if (_lineas.isNotEmpty)
                _filaTotal('Cobros agregados', formatoMoneda(_totalLineas)),
              _filaTotal(
                _restante < 0 ? 'Sobra' : 'Restante',
                formatoMoneda(_restante.abs()),
                color: cubierto ? appColor(context, 'success') : scheme.error,
                bold: true,
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: color.withValues(alpha: 0.35)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icono, size: 18, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  texto,
                  style: TextStyle(color: color, fontSize: 12.5),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _filaTotal(
    String label,
    String valor, {
    Color? color,
    bool bold = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: scheme.onSurfaceVariant,
                fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
          Text(
            valor,
            style: TextStyle(
              fontSize: bold ? 14 : 12.5,
              fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
              color: color ?? scheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }
}

class _MetodoTile extends StatelessWidget {
  const _MetodoTile({
    required this.metodo,
    required this.seleccionado,
    required this.tasa,
    required this.onTap,
  });

  final MetodoPago metodo;
  final bool seleccionado;
  final double tasa;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = MetodoPagoVisual.color(metodo.codigo);
    final bloqueado = metodo.esBs && tasa <= 0;
    return Material(
      color: seleccionado
          ? color.withValues(alpha: 0.16)
          : scheme.surfaceContainerHighest.withValues(alpha: 0.28),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: seleccionado
                  ? color
                  : scheme.outlineVariant.withValues(alpha: 0.7),
              width: seleccionado ? 1.6 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 14,
                    backgroundColor: color.withValues(alpha: 0.18),
                    child: Icon(
                      MetodoPagoVisual.icono(metodo.codigo),
                      size: 16,
                      color: color,
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: (metodo.esBs
                              ? appColor(context, 'info')
                              : appColor(context, 'success'))
                          .withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      metodo.esBs ? 'Bs' : 'USD',
                      style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                        color: metodo.esBs
                            ? appColor(context, 'info')
                            : appColor(context, 'success'),
                      ),
                    ),
                  ),
                ],
              ),
              const Spacer(),
              Text(
                metodo.nombre,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.1,
                  fontWeight: FontWeight.w700,
                  color: bloqueado ? scheme.onSurfaceVariant : scheme.onSurface,
                ),
              ),
              if (bloqueado)
                Text(
                  'Falta la tasa',
                  style: TextStyle(
                    fontSize: 9,
                    color: appColor(context, 'warning'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
