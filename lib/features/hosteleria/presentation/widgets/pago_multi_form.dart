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
///
/// La UI desglosada vive en `pago_metodo_tile.dart`,
/// `pago_metodo_formulario.dart`, `pago_lineas_lista.dart`,
/// `pago_tasa_banner.dart` y `pago_resumen_totales.dart`.
library;

import 'package:flutter/material.dart';

import '../../data/metodo_pago_models.dart';
import 'pago_lineas_lista.dart';
import 'pago_metodo_formulario.dart';
import 'pago_metodo_tile.dart';
import 'pago_resumen_totales.dart';
import 'pago_tasa_banner.dart';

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
  void initState() {
    super.initState();
    // Reconstruye el formulario en cada tecla para que el texto de conversión
    // del monto (helperText) se mantenga al día.
    _montoCtrl.addListener(_rebuild);
  }

  @override
  void dispose() {
    _montoCtrl.removeListener(_rebuild);
    _montoCtrl.dispose();
    _disposeDatos();
    super.dispose();
  }

  void _rebuild() {
    if (mounted) setState(() {});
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
        PagoTasaBanner(
          tasa: widget.tasa,
          tasaActualizadaEn: widget.tasaActualizadaEn,
          onEditarTasa: widget.onEditarTasa,
        ),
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
                    child: MetodoTile(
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
          PagoMetodoFormulario(
            metodo: _metodoAbierto!,
            tasa: widget.tasa,
            entradaBs: _entradaBs,
            montoCtrl: _montoCtrl,
            error: _error,
            controlDato: (requisito) => _controlDato(_metodoAbierto!, requisito),
            onCerrar: _cerrarFormulario,
            onCambiarEntrada: _cambiarEntrada,
            onAgregar: _agregarLinea,
          ),
        ],
        if (_lineas.isNotEmpty) ...[
          const SizedBox(height: 12),
          PagoLineasLista(
            lineas: _lineas,
            tasa: widget.tasa,
            onQuitar: _quitarLinea,
          ),
        ],
        const SizedBox(height: 12),
        PagoResumenTotales(
          total: widget.total,
          credito: widget.credito,
          totalCobros: _totalLineas,
          restante: _restante,
          sobra: _sobra,
        ),
      ],
    );
  }
}
