import 'package:flutter/material.dart';

import '../../../../core/models/hosteleria_models.dart';
import '../../../../core/models/pos_models.dart';
import '../../data/cuenta_models.dart';
import '../../data/hosteleria_repository.dart';
import '../../data/metodo_pago_models.dart';
import '../forms/huesped_draft.dart';
import '../widgets/checkin_acompanantes_seccion.dart';
import '../widgets/checkin_cliente_seccion.dart';
import '../widgets/checkin_estadia_seccion.dart';
import '../widgets/checkin_estancias_anteriores_card.dart';
import '../widgets/checkin_pago_paso.dart';
import '../widgets/checkin_seccion_ui.dart';
import '../widgets/huesped_form.dart';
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
///
/// La UI por secciones vive en `presentation/widgets/checkin_*.dart`; este
/// archivo conserva el estado y las operaciones (guardar cliente, preparar
/// el cobro, confirmar la estancia).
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

  String get _titulo => switch (widget.modo) {
        CheckinModo.reserva => 'Nueva reserva',
        CheckinModo.checkinDirecto => 'Check-in directo',
        CheckinModo.checkinDesdeReserva => 'Check-in',
      };

  String get _accion => switch (widget.modo) {
        CheckinModo.reserva => 'Reservar',
        _ => 'Registrar check-in',
      };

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
                ? CheckinPagoPaso(
                    habitacion: _habitacion,
                    modalidad: _modalidad,
                    noches: _noches,
                    costoEstanciaActual: _costoEstanciaActual,
                    montoBase: _montoBase,
                    totalAPagar: _totalAPagar,
                    metodosPago: _metodosPago,
                    creditoFavor: _creditoFavor,
                    tasaCambio: _tasaCambio,
                    tasaActualizadaEn: _tasaActualizadaEn,
                    error: _error,
                    pendientesAnteriores: _pendientesAnteriores,
                    deudasSeleccionadas: _deudasAnterioresSeleccionadas,
                    usarSaldoFavor: _usarSaldoFavor,
                    deudaAnteriorSeleccionada: _deudaAnterior,
                    favorAnterior: _favorAnterior,
                    onLineasChanged: (lineas) =>
                        setState(() => _lineas = lineas),
                    onEditarTasa: _editarTasa,
                    onToggleDeuda: (id, v) => setState(() {
                      if (v ?? false) {
                        _deudasAnterioresSeleccionadas.add(id);
                      } else {
                        _deudasAnterioresSeleccionadas.remove(id);
                      }
                    }),
                    onUsarSaldoFavorChanged: (v) =>
                        setState(() => _usarSaldoFavor = v),
                  )
                : SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (usarBuscador) ...[
                          if (_habitacion != null)
                            ResumenHabitacionFila(habitacion: _habitacion!),
                          const SizedBox(height: 12),
                          ClienteIdentificacionSeccion(
                            tipoDoc: _tipoDoc,
                            docCtrl: _docCtrl,
                            docFocus: _docFocus,
                            buscando: _buscandoDocumento,
                            guardando: _guardando,
                            clienteListo: _clienteListo,
                            clienteExistente: _clienteExistente,
                            titularEtiqueta: _titular.etiqueta,
                            formVersion: _formVersion,
                            error: _errorCliente ? _error : '',
                            onTipoDocChanged: (v) => setState(() {
                              _tipoDoc = v;
                              _titular.tipoDocumento = v;
                            }),
                            onDocChanged: (v) {
                              _titular.numeroDocumento = v;
                              _titular.tipoDocumento = _tipoDoc;
                            },
                            onBuscar: _buscarHuespedPorDocumento,
                            onLimpiar: _limpiarCliente,
                          ),
                        ],
                        if (mostrarFormulario) ...[
                          const SizedBox(height: 16),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: CheckinPanelSeccion(
                                  children: [
                                    const SeccionTitulo(
                                        titulo: 'Datos del titular'),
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
                                child: CheckinPanelSeccion(
                                  children: [
                                    AcompanantesSeccion(
                                      acompanantes: _acompanantes,
                                      personas: _personas,
                                      capacidad: _capacidad,
                                      guardando: _guardando,
                                      onAgregar: _agregarAcompanante,
                                      onEditar: _editarAcompanante,
                                      onEliminar: (i) => setState(
                                          () => _acompanantes.removeAt(i)),
                                    ),
                                    const SizedBox(height: 16),
                                    VehiculosSeccion(
                                      vehiculos: _vehiculos,
                                      guardando: _guardando,
                                      onAgregar: _agregarVehiculo,
                                      onEditar: _editarVehiculo,
                                      onEliminar: (i) => setState(
                                          () => _vehiculos.removeAt(i)),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: CheckinPanelSeccion(
                                  children: [
                                    EstadiaSeccion(
                                      habitaciones: widget.habitaciones,
                                      habitacion: _habitacion,
                                      habitacionFija: widget.habitacionFija ??
                                          widget.reservaExistente,
                                      grupos: _grupos,
                                      grupoId: _grupoId,
                                      cargandoGrupos: _cargandoGrupos,
                                      guardando: _guardando,
                                      ingreso: _ingreso,
                                      salida: _salida,
                                      modalidad: _modalidad,
                                      bloqueHoras: _bloqueHoras,
                                      noches: _noches,
                                      onHabitacionChanged: (id) => setState(
                                          () => _habitacion = widget
                                              .habitaciones
                                              .firstWhere((h) => h.id == id)),
                                      onGrupoChanged: (id) =>
                                          setState(() => _grupoId = id),
                                      onNuevoGrupo: _nuevoGrupo,
                                      onModalidadChanged: (m) => setState(() {
                                        _modalidad = m;
                                        if (m == ModalidadEstancia.noche) {
                                          _syncNochesDesdeSalida();
                                        }
                                      }),
                                      onIngresoChanged: (d) => setState(() {
                                        _ingreso = d;
                                        _syncSalidaDesdeNoches();
                                      }),
                                      onSalidaChanged: (d) => setState(() {
                                        _salida = d;
                                        _syncNochesDesdeSalida();
                                      }),
                                      onNochesChanged: (n) => setState(() {
                                        _noches = n;
                                        _syncSalidaDesdeNoches();
                                      }),
                                      onBloqueChanged: (v) =>
                                          setState(() => _bloqueHoras = v),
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
                          const PistaDocumento(),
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
}
