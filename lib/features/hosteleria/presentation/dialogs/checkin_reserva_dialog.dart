import 'package:flutter/material.dart';

import '../../../../core/models/hosteleria_models.dart';
import '../../../../core/models/pos_models.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formato_moneda.dart';
import '../../data/cuenta_models.dart';
import '../../data/hosteleria_repository.dart';
import '../../data/metodo_pago_models.dart';
import '../forms/huesped_draft.dart';
import '../widgets/huesped_form.dart';
import '../widgets/pago_multi_form.dart';
import 'acompanante_dialog.dart';
import 'grupo_form_dialog.dart';
import 'tasa_cambio_dialog.dart';
import 'vehiculo_dialog.dart';

/// Modo de operación del diálogo de estancia.
enum CheckinModo {
  /// Crear una reserva a futuro (sin ocupar la habitación).
  reserva,

  /// Check-in directo (sin reserva previa): ocupa de inmediato.
  checkinDirecto,

  /// Check-in a partir de una reserva existente.
  checkinDesdeReserva,
}

/// Diálogo orquestador de reserva/check-in con datos completos del titular,
/// acompañantes (limitados por la capacidad del tipo de habitación) y
/// vehículos. Retorna `true` si se guardó.
Future<bool> showCheckinReservaDialog(
  BuildContext context, {
  required HosteleriaRepository repo,
  required List<Habitacion> habitaciones,
  CheckinModo modo = CheckinModo.reserva,
  Habitacion? habitacionFija,
  HostelReserva? reservaExistente,
  HostelHuesped? titularExistente,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => _CheckinReservaDialog(
      repo: repo,
      habitaciones: habitaciones,
      modo: modo,
      habitacionFija: habitacionFija,
      reservaExistente: reservaExistente,
      titularExistente: titularExistente,
    ),
  );
  return ok ?? false;
}

class _CheckinReservaDialog extends StatefulWidget {
  const _CheckinReservaDialog({
    required this.repo,
    required this.habitaciones,
    required this.modo,
    this.habitacionFija,
    this.reservaExistente,
    this.titularExistente,
  });

  final HosteleriaRepository repo;
  final List<Habitacion> habitaciones;
  final CheckinModo modo;
  final Habitacion? habitacionFija;
  final HostelReserva? reservaExistente;
  final HostelHuesped? titularExistente;

  @override
  State<_CheckinReservaDialog> createState() => _CheckinReservaDialogState();
}

class _CheckinReservaDialogState extends State<_CheckinReservaDialog> {
  Habitacion? _habitacion;
  HuespedDraft _titular = HuespedDraft();
  final List<HuespedDraft> _acompanantes = [];
  final List<HostelVehiculoInput> _vehiculos = [];
  late DateTime _ingreso;
  late DateTime _salida;
  ModalidadEstancia _modalidad = ModalidadEstancia.noche;
  int _bloqueHoras = 3;
  int _noches = 1;

  /// Grupo de habitaciones al que se asignará esta estancia (opcional).
  int? _grupoId;
  List<HostelGrupo> _grupos = const [];
  bool _cargandoGrupos = false;
  bool _cargado = false;
  bool _guardando = false;
  String _error = '';

  /// 1 = datos de los clientes; 2 = pago de la habitación (solo check-in).
  int _paso = 1;
  // En check-in: primero se guardan los datos del cliente y luego se habilitan
  // "Siguiente" (cobrar) y "Finalizar" (dejar pendiente).
  bool _datosClienteGuardados = false;
  bool _cargandoPago = false;
  List<MetodoPago> _metodosPago = const [MetodoPago.efectivoPorDefecto];
  List<LineaPago> _lineas = const [];
  double _tasaCambio = 0;
  String _tasaActualizadaEn = '';
  double _costoHabitacion = 0;

  /// Saldos pendientes de estancias anteriores del titular.
  List<CuentaItem> _pendientesAnteriores = const [];
  bool _usarSaldoFavor = false;
  final Set<int> _deudasAnterioresSeleccionadas = <int>{};
  bool _buscandoDocumento = false;

  /// `true` si el error actual proviene del buscador de documento y debe
  /// mostrarse junto a ese campo (en vez de junto al botón de confirmar).
  bool _errorCliente = false;

  /// Campo de documento del buscador (reserva nueva y check-in directo).
  final TextEditingController _docCtrl = TextEditingController();

  /// Tipo de documento seleccionado en el buscador.
  String _tipoDoc = DocumentoTipo.cedula;

  /// `true` cuando ya se buscó el cliente y se puede mostrar el resto del
  /// formulario. En modos con titular/reserva previa arranca en `true`.
  bool _clienteListo = false;

  /// `true` si el documento buscado pertenece a un cliente ya registrado.
  bool _clienteExistente = false;

  /// Fuerza la reconstrucción de `HuespedForm` al reemplazar el draft.
  int _formVersion = 0;

  bool get _ocupaAhora => widget.modo != CheckinModo.reserva;
  bool get _esCheckin => widget.modo != CheckinModo.reserva;

  double get _totalLineas =>
      _lineas.fold<double>(0, (sum, linea) => sum + linea.montoUsd);

  Iterable<CuentaItem> get _deudasAnteriores =>
      _pendientesAnteriores.where((c) => c.esDeuda && c.saldoPendiente > 0.005);

  double get _deudaAnterior => _deudasAnteriores
      .where((c) => _deudasAnterioresSeleccionadas.contains(c.id))
      .fold(0.0, (sum, c) => sum + c.saldoPendiente);

  double get _favorAnterior => _pendientesAnteriores
      .where((c) => c.esFavor)
      .fold(0.0, (sum, c) => sum + c.saldoPendiente);

  /// Costo de la estancia más las deudas anteriores seleccionadas.
  double get _montoBase {
    final base = _modalidad == ModalidadEstancia.noche
        ? _costoHabitacion * (_noches < 1 ? 1 : _noches)
        : _costoHabitacion;
    return base + _deudaAnterior;
  }

  /// Saldo a favor que se aplicará al cobro actual (sin pasarse del total).
  double get _creditoFavor {
    if (!_usarSaldoFavor) return 0;
    return _favorAnterior < _montoBase ? _favorAnterior : _montoBase;
  }

  /// Monto que debe cubrirse con los cobros del paso 2.
  double get _totalAPagar {
    final total = _montoBase - _creditoFavor;
    return total < 0 ? 0 : total;
  }

  double get _costoEstanciaActual => _modalidad == ModalidadEstancia.noche
      ? _costoHabitacion * (_noches < 1 ? 1 : _noches)
      : _costoHabitacion;

  int get _capacidad => _habitacion?.maxPersonas ?? 1;
  int get _personas => 1 + _acompanantes.length;
  bool get _puedeAgregar => _personas < _capacidad;

  /// Focus para el campo de documento del buscador.
  final FocusNode _docFocus = FocusNode();

  /// El buscador por documento se usa siempre que se crea una estancia nueva
  /// (reserva o check-in directo). Al editar una reserva existente o recibir
  /// un titular ya cargado, se mantiene el formulario completo como antes.
  bool get _usarBuscadorDocumento =>
      widget.reservaExistente == null && widget.titularExistente == null;

  @override
  void initState() {
    super.initState();
    _ingreso = DateTime.now();
    _salida = DateTime.now().add(const Duration(days: 1));
    _clienteListo = !_usarBuscadorDocumento;
    _clienteExistente = widget.titularExistente != null;
    final t = widget.titularExistente;
    if (t != null) {
      _docCtrl.text = t.documento ?? '';
      _tipoDoc = t.tipoDocumento ?? DocumentoTipo.cedula;
    }
    _init();
    // Dar foco al documento cuando el primer paso es identificar al cliente.
    if (_usarBuscadorDocumento) {
      Future.delayed(Duration.zero, () => _docFocus.requestFocus());
    }
  }

  @override
  void dispose() {
    _docCtrl.dispose();
    _docFocus.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    final r = widget.reservaExistente;
    if (widget.habitacionFija != null) {
      _habitacion = widget.habitacionFija;
    } else if (r != null) {
      final match =
          widget.habitaciones.where((h) => h.id == r.habitacionId).toList();
      _habitacion = match.isEmpty ? null : match.first;
    }
    if (r != null) {
      _ingreso = r.fechaIngreso;
      _salida = r.fechaSalida;
      _modalidad = r.modalidad;
      _bloqueHoras = r.bloqueHoras ?? 3;
      final diff = _salida
          .difference(DateTime(_ingreso.year, _ingreso.month, _ingreso.day))
          .inDays;
      _noches = diff < 1 ? 1 : diff;
      try {
        var huesped = widget.titularExistente;
        huesped ??= await widget.repo.getHuespedById(r.huespedId);
        if (huesped != null) {
          _titular = HuespedDraft.desde(huesped);
          _docCtrl.text = huesped.documento ?? '';
          _tipoDoc = huesped.tipoDocumento ?? DocumentoTipo.cedula;
        }
        final personas = await widget.repo.getPersonasDeReserva(r.id);
        for (final p in personas) {
          if (p.rol == 'titular') continue;
          final h = p.huesped;
          if (h != null) _acompanantes.add(HuespedDraft.desde(h));
        }
        final vehiculos = await widget.repo.getVehiculosDeReserva(r.id);
        _vehiculos.addAll(vehiculos
            .map((v) => HostelVehiculoInput(placa: v.placa, modelo: v.modelo)));
      } catch (e) {
        _error = 'No se pudieron cargar los datos: $e';
      }
    }
    // El grupo se pinta con el diálogo: la carga se hace aparte para no
    // bloquear el formulario si la tabla aún no existe o la BD tarda.
    _grupoId = r?.grupoId;
    if (!mounted) return;
    setState(() => _cargado = true);
    _cargarGrupos();
  }

  Future<void> _cargarGrupos() async {
    try {
      final grupos = await widget.repo.getGrupos();
      if (!mounted) return;
      setState(() {
        _grupos = grupos;
        if (_grupoId != null && grupos.every((g) => g.id != _grupoId)) {
          _grupoId = null;
        }
      });
    } catch (_) {
      // Si la tabla de grupos aún no existe, se omite el selector.
      if (!mounted) return;
      setState(() => _grupos = const []);
    }
  }

  /// Busca un huésped por número de documento en la base de datos.
  Future<void> _buscarHuespedPorDocumento() async {
    final doc = _docCtrl.text.trim();
    if (doc.isEmpty) {
      setState(() {
        _errorCliente = true;
        _error = 'Escriba el número de documento del cliente.';
      });
      _docFocus.requestFocus();
      return;
    }
    setState(() {
      _buscandoDocumento = true;
      _errorCliente = false;
      _error = '';
    });
    try {
      final huesped = await widget.repo.buscarHuespedPorDocumento(doc);
      if (!mounted) return;
      setState(() {
        _buscandoDocumento = false;
        _clienteListo = true;
        _formVersion++;
        if (huesped != null) {
          // Encontrado: precargar todos sus datos.
          _titular = HuespedDraft.desde(huesped);
          _tipoDoc = huesped.tipoDocumento ?? DocumentoTipo.cedula;
          _clienteExistente = true;
        } else {
          // No encontrado: conservar el documento escrito y pedir el resto.
          _titular = HuespedDraft()
            ..tipoDocumento = _tipoDoc
            ..numeroDocumento = doc;
          _clienteExistente = false;
        }
        _docCtrl.text = _titular.numeroDocumento;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _buscandoDocumento = false;
        _errorCliente = true;
        _error = 'Error al buscar: $e';
      });
    }
  }

  /// Limpia el cliente cargado y vuelve al paso de búsqueda por documento.
  void _limpiarCliente() {
    setState(() {
      _clienteListo = false;
      _clienteExistente = false;
      _titular = HuespedDraft();
      _tipoDoc = DocumentoTipo.cedula;
      _docCtrl.clear();
      _errorCliente = false;
      _error = '';
      _formVersion++;
    });
    _docFocus.requestFocus();
  }

  Future<void> _agregarAcompanante() async {
    if (!_puedeAgregar) return;
    final d = await showAcompananteDialog(context, repo: widget.repo);
    if (d != null) setState(() => _acompanantes.add(d));
  }

  Future<void> _editarAcompanante(int i) async {
    final d = await showAcompananteDialog(
      context,
      repo: widget.repo,
      inicial: _acompanantes[i],
    );
    if (d != null) setState(() => _acompanantes[i] = d);
  }

  Future<void> _agregarVehiculo() async {
    final v = await showVehiculoDialog(context);
    if (v != null) setState(() => _vehiculos.add(v));
  }

  Future<void> _editarVehiculo(int i) async {
    final v = await showVehiculoDialog(context, inicial: _vehiculos[i]);
    if (v != null) setState(() => _vehiculos[i] = v);
  }

  Future<void> _fecha(bool ingreso) async {
    final base = ingreso ? _ingreso : _salida;
    final primera =
        ingreso ? DateTime.now() : _ingreso.add(const Duration(days: 1));
    final d = await showDatePicker(
      context: context,
      initialDate: base.isAfter(primera) ? base : primera,
      firstDate: ingreso ? DateTime.now() : primera,
      lastDate: DateTime.now().add(const Duration(days: 366)),
    );
    if (d == null) return;
    setState(() {
      if (ingreso) {
        _ingreso = d;
        _syncSalidaDesdeNoches();
      } else {
        _salida = d;
        _syncNochesDesdeSalida();
      }
    });
  }

  void _syncSalidaDesdeNoches() {
    if (_modalidad == ModalidadEstancia.horas) return;
    final inDate = DateTime(_ingreso.year, _ingreso.month, _ingreso.day);
    final noches = _noches < 1 ? 1 : _noches;
    _noches = noches;
    _salida = inDate.add(Duration(days: noches));
  }

  void _syncNochesDesdeSalida() {
    if (_modalidad == ModalidadEstancia.horas) return;
    final inDate = DateTime(_ingreso.year, _ingreso.month, _ingreso.day);
    final outDate = DateTime(_salida.year, _salida.month, _salida.day);
    var diff = outDate.difference(inDate).inDays;
    if (diff < 1) diff = 1;
    _noches = diff;
    _salida = inDate.add(Duration(days: _noches));
  }

  Future<HostelHuesped> _guardar(HuespedDraft d) => widget.repo.saveHuesped(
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

  /// Valida el paso 1 (clientes, acompañantes y habitación).
  bool _validarDatos() {
    setState(() {
      _error = '';
      _errorCliente = false;
    });
    if (_usarBuscadorDocumento && !_clienteListo) {
      setState(
          () => _error = 'Busque o registre al cliente antes de continuar.');
      _docFocus.requestFocus();
      return false;
    }
    // El documento se captura en el buscador: sincronizarlo con el titular.
    if (_usarBuscadorDocumento) {
      _titular.numeroDocumento = _docCtrl.text.trim();
      _titular.tipoDocumento = _tipoDoc;
    }
    if (_habitacion == null) {
      setState(() => _error = 'Seleccione una habitación.');
      return false;
    }
    final errTitular = _titular.errorValidacion;
    if (errTitular != null) {
      setState(() => _error = 'Titular: $errTitular');
      return false;
    }
    for (var i = 0; i < _acompanantes.length; i++) {
      final err = _acompanantes[i].errorValidacion;
      if (err != null) {
        setState(() => _error = 'Acompañante ${i + 1}: $err');
        return false;
      }
    }
    if (_personas > _capacidad) {
      setState(() =>
          _error = 'La habitación permite $_capacidad persona(s) como máximo.');
      return false;
    }
    return true;
  }

  /// Pasa al paso 2 cargando los métodos de pago y el costo vigente.
  Future<void> _siguiente() async {
    if (!_datosClienteGuardados) {
      setState(() => _error = 'Primero guarde los datos del cliente.');
      return;
    }
    if (!_validarDatos()) return;
    setState(() => _cargandoPago = true);
    try {
      final metodos = await widget.repo.cuentas.metodosPago();
      final costo = await widget.repo.costoPorHabitacion(_habitacion!.id);
      final tasa = await widget.repo.cuentas.tasaCambio();
      final tasaFecha = await widget.repo.cuentas.tasaCambioActualizadaEn();
      final anteriores = _titular.huespedId == null
          ? <CuentaItem>[]
          : await widget.repo.cuentas.pendientesPorHuesped(
              _titular.huespedId!,
              excluirReservaId: widget.reservaExistente?.id,
            );
      if (!mounted) return;
      setState(() {
        _metodosPago = metodos.where((m) => m.activo).toList();
        if (_metodosPago.isEmpty) {
          _metodosPago = const [MetodoPago.efectivoPorDefecto];
        }
        _tasaCambio = tasa;
        _tasaActualizadaEn = tasaFecha;
        _lineas = const [];
        _costoHabitacion = costo;
        _pendientesAnteriores = anteriores;
        // El saldo a favor se aplica por defecto; se puede desmarcar.
        _usarSaldoFavor = anteriores.any((c) => c.esFavor);
        _deudasAnterioresSeleccionadas.clear();
        _cargandoPago = false;
        _paso = 2;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _cargandoPago = false;
        _error = 'No se pudo preparar el cobro: $e';
      });
    }
  }

  /// Guarda los datos del cliente (paso 1) y habilita Siguiente/Finalizar.
  Future<void> _guardarDatosCliente() async {
    if (!_validarDatos()) return;
    setState(() => _guardando = true);
    try {
      final titular = await _guardar(_titular);
      if (!mounted) return;
      setState(() {
        _titular.huespedId = titular.id;
        _datosClienteGuardados = true;
        _guardando = false;
        _error = '';
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Datos del cliente guardados.')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _guardando = false;
        _error = 'No se pudieron guardar los datos: $e';
      });
    }
  }

  /// Finaliza el check-in. En el paso 1 no hay pago y queda pendiente por
  /// cancelar; en el paso 2 se envía el cobro para calcular deuda/saldo.
  Future<void> _finalizar() async {
    if (!_datosClienteGuardados) {
      setState(() => _error = 'Primero guarde los datos del cliente.');
      return;
    }
    PagoCheckin? pago;
    // En el paso 2 solo se registra el cobro si hay líneas o saldo a favor.
    // Sin ninguno de los dos, "Finalizar" deja la cuenta pendiente.
    if (_paso == 2 && (_totalLineas > 0.005 || _creditoFavor > 0.005)) {
      pago = PagoCheckin(
        metodo: _lineas.isNotEmpty ? _lineas.first.metodo : MetodoPago.efectivo,
        montoRecibido: _totalLineas,
        usarSaldoFavor: _usarSaldoFavor,
        pagarDeudasAnteriores: _deudasAnterioresSeleccionadas.isNotEmpty,
        cuentaIds: _deudasAnterioresSeleccionadas.toList(),
        lineas: _lineas,
      );
    }
    await _confirmar(pago: pago);
  }

  /// Abre el diálogo de tasa y la guarda en la configuración local.
  Future<void> _editarTasa() async {
    final nueva = await showTasaCambioDialog(
      context,
      inicial: _tasaCambio,
      actualizadaEn: _tasaActualizadaEn,
    );
    if (nueva == null || nueva <= 0 || !mounted) return;
    try {
      await widget.repo.cuentas.guardarTasaCambio(nueva);
      final fecha = await widget.repo.cuentas.tasaCambioActualizadaEn();
      if (!mounted) return;
      setState(() {
        _tasaCambio = nueva;
        _tasaActualizadaEn = fecha;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'No se pudo guardar la tasa: $e');
    }
  }

  Future<void> _confirmar({PagoCheckin? pago}) async {
    if (!_validarDatos()) return;
    setState(() => _guardando = true);
    try {
      final titular = await _guardar(_titular);
      final acompanantes = <HostelHuesped>[];
      for (final d in _acompanantes) {
        acompanantes.add(await _guardar(d));
      }
      final r = widget.reservaExistente;
      final esHoras = _modalidad == ModalidadEstancia.horas;
      if (widget.modo == CheckinModo.checkinDesdeReserva && r != null) {
        await widget.repo.realizarCheckInCompleto(
          reservaId: r.id,
          titular: titular,
          acompanantes: acompanantes,
          vehiculos: _vehiculos,
          capacidadMax: _capacidad,
          modalidad: _modalidad,
          bloqueHoras: esHoras ? _bloqueHoras : null,
          noches: _noches,
          // La misma observación capturada en el formulario pasa a la
          // estancia para que se vea en el modal de habitación ocupada.
          notas: _titular.notas,
          pago: pago,
          grupoId: _grupoId,
        );
      } else {
        await widget.repo.crearEstancia(
          habitacionId: _habitacion!.id,
          fechaIngreso: _ingreso,
          fechaSalida: esHoras ? _ingreso : _salida,
          titular: titular,
          acompanantes: acompanantes,
          vehiculos: _vehiculos,
          capacidadMax: _capacidad,
          ocupar: _ocupaAhora,
          modalidad: _modalidad,
          bloqueHoras: esHoras ? _bloqueHoras : null,
          noches: _noches,
          notas: _titular.notas,
          pago: pago,
          grupoId: _grupoId,
        );
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _guardando = false;
        _error = 'Error al guardar: $e';
      });
    }
  }

  String _fmt(DateTime d) => '${d.day.toString().padLeft(2, '0')}/'
      '${d.month.toString().padLeft(2, '0')}/${d.year}';

  String get _titulo => switch (widget.modo) {
        CheckinModo.reserva => 'Nueva reserva',
        CheckinModo.checkinDirecto => 'Check-in directo',
        CheckinModo.checkinDesdeReserva => 'Check-in',
      };

  String get _accion => switch (widget.modo) {
        CheckinModo.reserva => 'Reservar',
        _ => 'Registrar check-in',
      };

  /// Encierra una de las tres columnas para separarlas visualmente.
  Widget _panelSeccion({required List<Widget> children}) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.28),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.75),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final usarBuscador = _usarBuscadorDocumento;
    final mostrarFormulario = !usarBuscador || _clienteListo;
    final titulo = _esCheckin ? '$_titulo · Paso $_paso de 2' : _titulo;
    final bloqueado = _guardando ||
        !_cargado ||
        (usarBuscador && !_clienteListo) ||
        _cargandoPago;

    return AlertDialog(
      title: Text(titulo),
      content: SizedBox(
        width: 1040,
        child: !_cargado
            ? const SizedBox(
                height: 120, child: Center(child: CircularProgressIndicator()))
            : _paso == 2 && _esCheckin
                ? _pasoPago()
                : SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (usarBuscador) ...[
                          _resumenHabitacion(),
                          const SizedBox(height: 12),
                          _seccionCliente(),
                        ],
                        if (mostrarFormulario) ...[
                          const SizedBox(height: 16),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: _panelSeccion(
                                  children: [
                                    const _Seccion(titulo: 'Datos del titular'),
                                    const SizedBox(height: 8),
                                    HuespedForm(
                                      key: ValueKey(_formVersion),
                                      draft: _titular,
                                      mostrarDocumento: !usarBuscador,
                                      autofocus:
                                          usarBuscador && !_clienteExistente,
                                      onChanged: () => setState(() {}),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _panelSeccion(
                                  children: [
                                    _seccionAcompanantes(),
                                    const SizedBox(height: 16),
                                    _seccionVehiculos(),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _panelSeccion(
                                  children: [
                                    const _Seccion(titulo: 'Estadía'),
                                    const SizedBox(height: 8),
                                    _habitacionSelector(),
                                    const SizedBox(height: 12),
                                    _grupoSelector(),
                                    const SizedBox(height: 12),
                                    _modalidadSelector(),
                                    const SizedBox(height: 12),
                                    if (_modalidad ==
                                        ModalidadEstancia.noche) ...[
                                      Row(
                                        children: [
                                          Expanded(
                                              child: _fechaBoton(
                                                  'Entrada',
                                                  _ingreso,
                                                  () => _fecha(true))),
                                          const SizedBox(width: 8),
                                          Expanded(
                                              child: _fechaBoton(
                                                  'Salida',
                                                  _salida,
                                                  () => _fecha(false))),
                                        ],
                                      ),
                                      const SizedBox(height: 12),
                                      _selectorNoches(),
                                    ] else
                                      Row(
                                        children: [
                                          Expanded(
                                              child: _fechaBoton(
                                                  'Entrada',
                                                  _ingreso,
                                                  () => _fecha(true))),
                                          const SizedBox(width: 8),
                                          Expanded(child: _bloqueSelector()),
                                        ],
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          if (_error.isNotEmpty && !_errorCliente) ...[
                            const SizedBox(height: 12),
                            SelectableText(_error,
                                style: TextStyle(
                                    color:
                                        Theme.of(context).colorScheme.error)),
                          ],
                        ] else ...[
                          const SizedBox(height: 16),
                          _pistaDocumento(),
                        ],
                      ],
                    ),
                  ),
      ),
      actions: [
        // En check-in, paso 1: antes de guardar solo "Cancelar" y "Guardar".
        // Después de guardar se muestran "Siguiente" (cobrar) y "Finalizar"
        // (dejar la cuenta pendiente).
        if (!_esCheckin) ...[
          TextButton(
            onPressed: _guardando ? null : () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: bloqueado ? null : () => _confirmar(),
            child: Text(_guardando ? 'Guardando…' : _accion),
          ),
        ] else if (_paso == 1 && !_datosClienteGuardados) ...[
          TextButton(
            onPressed: _guardando ? null : () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: bloqueado ? null : _guardarDatosCliente,
            child: Text(_guardando ? 'Guardando…' : 'Guardar'),
          ),
        ] else if (_paso == 1) ...[
          TextButton(
            onPressed: bloqueado ? null : _finalizar,
            child: Text(_guardando ? 'Guardando…' : 'Finalizar'),
          ),
          FilledButton(
            onPressed: bloqueado ? null : _siguiente,
            child: const Text('Siguiente'),
          ),
        ] else ...[
          TextButton(
            onPressed: bloqueado ? null : () => setState(() => _paso = 1),
            child: const Text('Volver'),
          ),
          FilledButton(
            onPressed: bloqueado ? null : _finalizar,
            child: Text(_guardando ? 'Guardando…' : 'Finalizar'),
          ),
        ],
      ],
    );
  }

  /// Paso 2: cobro con uno o varios métodos y resumen del resultado.
  Widget _pasoPago() {
    final scheme = Theme.of(context).colorScheme;

    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _resumenHabitacion(),
          const SizedBox(height: 14),
          const _Seccion(titulo: 'Pago de la habitación'),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(_modalidad == ModalidadEstancia.noche
                          ? 'Costo de la estancia ($_noches noche${_noches == 1 ? '' : 's'})'
                          : 'Costo de la estancia'),
                      Text(
                        formatoMoneda(_costoEstanciaActual),
                        style: const TextStyle(
                            fontSize: 17, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                  if (_montoBase != _costoEstanciaActual) ...[
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Total a pagar ahora',
                            style: TextStyle(color: scheme.onSurfaceVariant)),
                        Text(
                          formatoMoneda(_totalAPagar),
                          style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                              color: scheme.primary),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          _historialAnterior(),
          const SizedBox(height: 12),
          PagoMultiForm(
            metodos: _metodosPago,
            total: _montoBase,
            credito: _creditoFavor,
            tasa: _tasaCambio,
            tasaActualizadaEn: _tasaActualizadaEn,
            onLineasChanged: (lineas) => setState(() => _lineas = lineas),
            onEditarTasa: _editarTasa,
          ),
          if (_error.isNotEmpty) ...[
            const SizedBox(height: 10),
            SelectableText(_error,
                style: TextStyle(color: scheme.error, fontSize: 12.5)),
          ],
        ],
      ),
    );
  }

  /// Muestra deudas/saldos de estancias anteriores y permite decidir si se
  /// aplican al cobro de la estancia actual.
  Widget _historialAnterior() {
    if (_pendientesAnteriores.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.history, size: 18, color: scheme.primary),
                const SizedBox(width: 6),
                const Text('Estancias anteriores',
                    style: TextStyle(fontWeight: FontWeight.w600)),
              ],
            ),
            const SizedBox(height: 8),
            for (final c in _pendientesAnteriores)
              if (c.esFavor)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.account_balance_wallet_outlined,
                      size: 20, color: appColor(context, 'success')),
                  title: Text(c.etiquetaTraslado,
                      style: const TextStyle(fontSize: 12.5)),
                  subtitle: Text(c.descripcion,
                      style: TextStyle(
                          fontSize: 11, color: scheme.onSurfaceVariant)),
                  trailing: Text(formatoMoneda(c.saldoPendiente),
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                )
              else
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: _deudasAnterioresSeleccionadas.contains(c.id),
                  onChanged: (v) => setState(() {
                    if (v ?? false) {
                      _deudasAnterioresSeleccionadas.add(c.id);
                    } else {
                      _deudasAnterioresSeleccionadas.remove(c.id);
                    }
                  }),
                  title: Text(c.etiquetaTraslado,
                      style: const TextStyle(fontSize: 12.5)),
                  subtitle: Text(c.descripcion,
                      style: TextStyle(
                          fontSize: 11, color: scheme.onSurfaceVariant)),
                  secondary: Text(formatoMoneda(c.saldoPendiente),
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
            if (_favorAnterior > 0)
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                value: _usarSaldoFavor,
                onChanged: (v) => setState(() => _usarSaldoFavor = v ?? false),
                title: const Text('Usar saldo a favor para pagar'),
                subtitle: Text(formatoMoneda(_favorAnterior)),
              ),
            if (_deudaAnterior > 0)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Deudas anteriores seleccionadas: ${formatoMoneda(_deudaAnterior)}',
                  style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: appColor(context, 'warning')),
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Estos saldos se reflejarán en la cuenta de esta estancia con '
                'su día o turno.',
                style:
                    TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Encabezado compacto con la habitación fija (cuando viene de una tarjeta).
  Widget _resumenHabitacion() {
    final h = _habitacion;
    if (h == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Icon(Icons.meeting_room_outlined, size: 18, color: scheme.primary),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            'Habitación ${h.numero}'
            '${h.tipo != null ? ' · ${h.tipo}' : ''} '
            '(cap. ${h.maxPersonas})',
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: scheme.onSurface,
            ),
          ),
        ),
      ],
    );
  }

  /// Paso 1: identificación del cliente por documento (reserva o check-in).
  Widget _seccionCliente() {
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
                  key: ValueKey('tipo-doc-$_formVersion'),
                  initialValue: DocumentoTipo.opciones.contains(_tipoDoc)
                      ? _tipoDoc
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
                  onChanged: _guardando
                      ? null
                      : (v) => setState(() {
                            _tipoDoc = v ?? DocumentoTipo.cedula;
                            _titular.tipoDocumento = _tipoDoc;
                          }),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 230,
                child: TextField(
                  controller: _docCtrl,
                  focusNode: _docFocus,
                  autofocus: !_clienteListo,
                  enabled: !_guardando,
                  textInputAction: TextInputAction.search,
                  textCapitalization: TextCapitalization.characters,
                  decoration: InputDecoration(
                    labelText: 'N° de documento',
                    hintText: 'Ej: V-12345678',
                    border: const OutlineInputBorder(),
                    helperText: _clienteListo
                        ? 'Enter para buscar otro cliente'
                        : 'Enter para buscar',
                    helperMaxLines: 1,
                    suffixIcon: _buscandoDocumento
                        ? const Padding(
                            padding: EdgeInsets.all(12),
                            child: SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        : IconButton(
                            tooltip: 'Buscar cliente',
                            icon: const Icon(Icons.search),
                            onPressed:
                                _guardando ? null : _buscarHuespedPorDocumento,
                          ),
                  ),
                  onChanged: (v) {
                    _titular.numeroDocumento = v;
                    _titular.tipoDocumento = _tipoDoc;
                  },
                  onSubmitted: (_) => _buscarHuespedPorDocumento(),
                ),
              ),
              if (_clienteExistente) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: _bannerCliente(
                    color: appColor(context, 'success'),
                    icon: Icons.verified_user_outlined,
                    texto: 'Cliente registrado: ${_titular.etiqueta}. '
                        'Revise o actualice sus datos.',
                    accion: TextButton(
                      onPressed: _guardando ? null : _limpiarCliente,
                      child: const Text('Cambiar'),
                    ),
                  ),
                ),
              ] else if (_clienteListo) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: _bannerCliente(
                    color: appColor(context, 'info'),
                    icon: Icons.person_add_alt_1_outlined,
                    texto:
                        'Cliente nuevo: complete los datos para registrarlo.',
                  ),
                ),
              ],
            ],
          ),
          if (_error.isNotEmpty && _errorCliente) ...[
            const SizedBox(height: 10),
            SelectableText(
              _error,
              style: TextStyle(color: scheme.error),
            ),
          ],
        ],
      ),
    );
  }

  Widget _bannerCliente({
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

  /// Ayuda mostrada mientras no se ha buscado el documento del cliente.
  Widget _pistaDocumento() {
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

  Widget _habitacionSelector() {
    final fija = widget.habitacionFija ?? widget.reservaExistente;
    if (fija != null) {
      final h = _habitacion;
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
      initialValue: _habitacion?.id,
      decoration: const InputDecoration(
        labelText: 'Habitación',
        border: OutlineInputBorder(),
      ),
      items: [
        for (final h in widget.habitaciones)
          DropdownMenuItem(
            value: h.id,
            child:
                Text('${h.numero} · ${h.tipo ?? ''} (cap. ${h.maxPersonas})'),
          ),
      ],
      onChanged: (id) => setState(() {
        _habitacion = widget.habitaciones.firstWhere((h) => h.id == id);
      }),
    );
  }

  /// Selector del grupo de habitaciones (empresa/evento) al que pertenece la
  /// estancia, con opción de crear uno nuevo sin salir del diálogo.
  Widget _grupoSelector() {
    final valor = _grupoId != null && _grupos.any((g) => g.id == _grupoId)
        ? _grupoId
        : null;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: DropdownButtonFormField<int?>(
            key: ValueKey('grupo-${_grupos.length}-$valor'),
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
              for (final g in _grupos)
                DropdownMenuItem<int?>(
                  value: g.id,
                  child: Text(g.nombre, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged:
                _guardando ? null : (id) => setState(() => _grupoId = id),
          ),
        ),
        const SizedBox(width: 6),
        IconButton(
          tooltip: 'Nuevo grupo',
          onPressed: _guardando || _cargandoGrupos ? null : _nuevoGrupo,
          icon: _cargandoGrupos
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

  Future<void> _nuevoGrupo() async {
    setState(() => _cargandoGrupos = true);
    try {
      final grupo = await showGrupoFormDialog(
        context,
        repo: widget.repo,
      );
      if (grupo == null || !mounted) {
        if (mounted) setState(() => _cargandoGrupos = false);
        return;
      }
      final grupos = await widget.repo.getGrupos();
      if (!mounted) return;
      setState(() {
        _grupos = grupos;
        _grupoId = grupo.id;
        _cargandoGrupos = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _cargandoGrupos = false;
        _error = 'No se pudo crear el grupo: $e';
      });
    }
  }

  Widget _fechaBoton(String label, DateTime fecha, VoidCallback onTap) {
    return OutlinedButton.icon(
      icon: const Icon(Icons.calendar_today, size: 16),
      label: Text('$label: ${_fmt(fecha)}'),
      onPressed: _guardando ? null : onTap,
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
      selected: {_modalidad},
      onSelectionChanged: (s) {
        if (_guardando) return;
        setState(() {
          _modalidad = s.first;
          if (_modalidad == ModalidadEstancia.noche) {
            _syncNochesDesdeSalida();
          }
        });
      },
    );
  }

  Widget _selectorNoches() {
    final noches = _noches < 1 ? 1 : _noches;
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
                  onPressed: _guardando || noches <= 1
                      ? null
                      : () => setState(() {
                            _noches = noches - 1;
                            _syncSalidaDesdeNoches();
                          }),
                ),
                Expanded(
                  child: Text(
                    '$noches noche${noches == 1 ? '' : 's'}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.add_circle_outline),
                  tooltip: 'Más noches',
                  onPressed: _guardando
                      ? null
                      : () => setState(() {
                            _noches = noches + 1;
                            _syncSalidaDesdeNoches();
                          }),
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
    final valor = opciones.contains(_bloqueHoras) ? _bloqueHoras : 3;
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
      onChanged:
          _guardando ? null : (v) => setState(() => _bloqueHoras = v ?? 3),
    );
  }

  Widget _seccionAcompanantes() {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: _Seccion(titulo: 'Acompañantes ($_personas/$_capacidad)'),
            ),
            const SizedBox(width: 4),
            TextButton.icon(
              onPressed:
                  _guardando || !_puedeAgregar ? null : _agregarAcompanante,
              icon: const Icon(Icons.person_add_alt, size: 18),
              label: const Text('Agregar'),
            ),
          ],
        ),
        if (_acompanantes.isEmpty)
          Text('Sin acompañantes.',
              style: TextStyle(color: scheme.outline, fontSize: 13)),
        for (var i = 0; i < _acompanantes.length; i++)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.person_outline),
            title: Text(_acompanantes[i].etiqueta),
            subtitle: _acompanantes[i].numeroDocumento.isEmpty
                ? null
                : Text(_acompanantes[i].numeroDocumento),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.edit_outlined, size: 20),
                  onPressed: _guardando ? null : () => _editarAcompanante(i),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline, size: 20),
                  onPressed: _guardando
                      ? null
                      : () => setState(() => _acompanantes.removeAt(i)),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _seccionVehiculos() {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(child: _Seccion(titulo: 'Vehículos')),
            const SizedBox(width: 4),
            TextButton.icon(
              onPressed: _guardando ? null : _agregarVehiculo,
              icon: const Icon(Icons.directions_car, size: 18),
              label: const Text('Agregar'),
            ),
          ],
        ),
        if (_vehiculos.isEmpty)
          Text('Sin vehículos.',
              style: TextStyle(color: scheme.outline, fontSize: 13)),
        for (var i = 0; i < _vehiculos.length; i++)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.directions_car_outlined),
            title: Text(_vehiculos[i].placa),
            subtitle: (_vehiculos[i].modelo ?? '').isEmpty
                ? null
                : Text(_vehiculos[i].modelo!),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.edit_outlined, size: 20),
                  onPressed: _guardando ? null : () => _editarVehiculo(i),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline, size: 20),
                  onPressed: _guardando
                      ? null
                      : () => setState(() => _vehiculos.removeAt(i)),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Seccion extends StatelessWidget {
  const _Seccion({required this.titulo});
  final String titulo;

  @override
  Widget build(BuildContext context) {
    return Text(
      titulo,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context)
          .textTheme
          .titleSmall
          ?.copyWith(fontWeight: FontWeight.w600),
    );
  }
}
