/// Libro ligero de cuentas de clientes de hostelería.
///
/// Fachada que compone las operaciones por responsabilidad:
/// - `hostel_cuentas_queries.dart`: lecturas y altas simples de asientos.
/// - `hostel_cuentas_pagos.dart`: pagos multi-línea y saldo a favor.
/// - `hostel_cuentas_pago_grupo.dart`: cobro grupal de un grupo de habitaciones.
/// - `hostel_cuentas_checkin.dart`: cargo de habitación al hacer check-in.
/// - `hostel_tasa_cambio.dart`: tasa USD→Bs y métodos de pago.
///
/// Cada movimiento es un asiento (`deuda` = debe, `favor` = haber) y cada pago
/// es una operación que vincula sus asientos con `pago_id` y `referencia`.
/// El saldo se recalcula siempre como `Σ(debe pendiente) − Σ(haber pendiente)`.
library;

import '../../../core/models/hosteleria_models.dart';
import 'cuenta_models.dart';
import 'hostel_cuentas_checkin.dart';
import 'hostel_cuentas_pago_grupo.dart';
import 'hostel_cuentas_pagos.dart';
import 'hostel_cuentas_queries.dart';
import 'hostel_db_backend.dart';
import 'hostel_tasa_cambio.dart';
import 'metodo_pago_models.dart';

class HostelCuentasRepository {
  HostelCuentasRepository(HostelDbBackend db)
      : _consultas = HostelCuentasQueries(db),
        _pagos = HostelCuentasPagos(db),
        _grupo = HostelCuentasPagoGrupo(db),
        _tasa = HostelTasaCambio(db);

  final HostelCuentasQueries _consultas;
  final HostelCuentasPagos _pagos;
  final HostelCuentasPagoGrupo _grupo;
  final HostelTasaCambio _tasa;
  late final HostelCuentasCheckin _checkin = HostelCuentasCheckin(_pagos);

  // -------------------------------------------------------------------
  // Lecturas y altas simples
  // -------------------------------------------------------------------

  /// Historial de movimientos, opcionalmente filtrado por cliente o texto.
  Future<List<CuentaItem>> listar({
    int? huespedId,
    int? reservaId,
    String? q,
  }) =>
      _consultas.listar(huespedId: huespedId, reservaId: reservaId, q: q);

  /// Resumen por cliente para la vista de cuentas.
  Future<List<CuentaResumen>> resumenes({String? q}) =>
      _consultas.resumenes(q: q);

  Future<CuentaResumen> resumen(int huespedId) =>
      _consultas.resumen(huespedId);

  /// Cuentas generadas dentro de una estancia, para el modal de habitación.
  Future<CuentaResumen> resumenPorReserva(int reservaId, int huespedId) =>
      _consultas.resumenPorReserva(reservaId, huespedId);

  /// Pendientes de estancias anteriores del mismo cliente.
  Future<List<CuentaItem>> pendientesPorHuesped(
    int huespedId, {
    int? excluirReservaId,
  }) =>
      _consultas.pendientesPorHuesped(
        huespedId,
        excluirReservaId: excluirReservaId,
      );

  /// Pagos registrados con sus aplicaciones, para el historial narrado.
  Future<List<PagoItem>> historialPagos(int huespedId) =>
      _consultas.historialPagos(huespedId);

  /// Montos pendientes de deuda por reserva, para pintar la casilla en amarillo.
  Future<Map<int, double>> deudaPendientePorReserva() =>
      _consultas.deudaPendientePorReserva();

  /// Agrega una deuda o un saldo a favor escrito manualmente.
  Future<int> agregar({
    required int huespedId,
    required String tipo,
    required double monto,
    required String descripcion,
    int? reservaId,
  }) =>
      _consultas.agregar(
        huespedId: huespedId,
        tipo: tipo,
        monto: monto,
        descripcion: descripcion,
        reservaId: reservaId,
      );

  Future<void> marcarPagada(int cuentaId) =>
      _consultas.marcarPagada(cuentaId);

  /// Deudas pendientes de todas las habitaciones de un grupo.
  Future<List<CuentaItem>> deudasPendientesGrupo(int grupoId) =>
      _consultas.deudasPendientesGrupo(grupoId);

  // -------------------------------------------------------------------
  // Pagos
  // -------------------------------------------------------------------

  /// Paga una deuda pendiente indicando método y monto recibido.
  Future<void> pagarCuenta({
    required int cuentaId,
    required PagoCheckin pago,
  }) =>
      _pagos.pagarCuenta(cuentaId: cuentaId, pago: pago);

  /// Entrega (devuelve) saldo a favor al cliente en efectivo.
  Future<({double entregado, int pagoId})> entregarSaldoAFavor({
    required int huespedId,
    required double monto,
    int? reservaId,
    List<int>? cuentaIds,
  }) =>
      _pagos.entregarSaldoAFavor(
        huespedId: huespedId,
        monto: monto,
        reservaId: reservaId,
        cuentaIds: cuentaIds,
      );

  /// Registra un pago y lo aplica a las deudas seleccionadas.
  Future<({double aplicado, double exceso, double favorUsado})> registrarPago({
    required PagoCheckin pago,
    List<int>? cuentaIds,
    int? huespedId,
    int? reservaId,
    HostelDbBackend? txExistente,
  }) =>
      _pagos.registrarPago(
        pago: pago,
        cuentaIds: cuentaIds,
        huespedId: huespedId,
        reservaId: reservaId,
        txExistente: txExistente,
      );

  /// Cobra varias habitaciones de un grupo en una sola operación.
  Future<({double aplicado, double exceso, List<int> pagoIds})>
      registrarPagoGrupo({
    required PagoCheckin pago,
    required List<int> cuentaIds,
    int? grupoId,
    String? grupoNombre,
  }) =>
          _grupo.registrarPagoGrupo(
            pago: pago,
            cuentaIds: cuentaIds,
            grupoId: grupoId,
            grupoNombre: grupoNombre,
          );

  // -------------------------------------------------------------------
  // Check-in
  // -------------------------------------------------------------------

  /// Registra el cargo de la habitación y, si hubo cobro, el pago recibido.
  Future<void> registrarCobroCheckIn({
    required HostelDbBackend tx,
    required int reservaId,
    required int huespedId,
    required int habitacionId,
    required ModalidadEstancia modalidad,
    int? bloqueHoras,
    int noches = 1,
    PagoCheckin? pago,
  }) =>
      _checkin.registrarCobroCheckIn(
        tx: tx,
        reservaId: reservaId,
        huespedId: huespedId,
        habitacionId: habitacionId,
        modalidad: modalidad,
        bloqueHoras: bloqueHoras,
        noches: noches,
        pago: pago,
      );

  /// Compatibilidad con llamadas anteriores: cargo sin pago.
  Future<void> cobrarCheckIn({
    required HostelDbBackend tx,
    required int reservaId,
    required int huespedId,
    required int habitacionId,
    required ModalidadEstancia modalidad,
    int? bloqueHoras,
  }) =>
      _checkin.cobrarCheckIn(
        tx: tx,
        reservaId: reservaId,
        huespedId: huespedId,
        habitacionId: habitacionId,
        modalidad: modalidad,
        bloqueHoras: bloqueHoras,
      );

  // -------------------------------------------------------------------
  // Tasa de cambio y métodos de pago
  // -------------------------------------------------------------------

  /// Métodos de pago activos.
  Future<List<MetodoPago>> metodosPago() => _tasa.metodosPago();

  /// Tasa de cambio USD -> Bs (0 si no se configuró).
  Future<double> tasaCambio() => _tasa.tasaCambio();

  Future<String> tasaCambioActualizadaEn() =>
      _tasa.tasaCambioActualizadaEn();

  /// Guarda la tasa que se usará para mostrar/cobrar en bolívares.
  Future<void> guardarTasaCambio(double tasa) =>
      _tasa.guardarTasaCambio(tasa);
}
