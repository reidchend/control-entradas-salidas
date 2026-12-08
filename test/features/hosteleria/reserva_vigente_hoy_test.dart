import 'package:flutter_test/flutter_test.dart';

import 'package:control_entradas_salidas/core/models/hosteleria_models.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hosteleria_providers.dart';

void main() {
  final hoy = DateTime.now();
  DateTime dia(int offset) =>
      DateTime(hoy.year, hoy.month, hoy.day).add(Duration(days: offset));

  HostelReserva reserva({
    required int id,
    required int habitacionId,
    required HostelReservaEstado estado,
    required DateTime inicio,
    required DateTime fin,
  }) {
    return HostelReserva(
      id: id,
      habitacionId: habitacionId,
      huespedId: 1,
      fechaIngreso: inicio,
      fechaSalida: fin,
      estado: estado,
    );
  }

  HostelEstado estado(List<HostelReserva> reservas) =>
      HostelEstado(habitaciones: const [], reservasActivas: reservas);

  test('una reserva con entrada mañana no se pinta hoy', () {
    final mapa = estado([
      reserva(
        id: 1,
        habitacionId: 10,
        estado: HostelReservaEstado.reservada,
        inicio: dia(1),
        fin: dia(2),
      ),
    ]).reservasPorHabitacion;

    expect(mapa, isEmpty);
  });

  test('una reserva de hoy sí se pinta', () {
    final mapa = estado([
      reserva(
        id: 1,
        habitacionId: 10,
        estado: HostelReservaEstado.reservada,
        inicio: dia(0),
        fin: dia(1),
      ),
    ]).reservasPorHabitacion;

    expect(mapa[10]?.id, 1);
  });

  test('una reserva que empezó ayer y sale hoy se pinta', () {
    final mapa = estado([
      reserva(
        id: 1,
        habitacionId: 10,
        estado: HostelReservaEstado.reservada,
        inicio: dia(-1),
        fin: dia(0),
      ),
    ]).reservasPorHabitacion;

    expect(mapa[10]?.id, 1);
  });

  test('una reserva vencida ya no se pinta', () {
    final mapa = estado([
      reserva(
        id: 1,
        habitacionId: 10,
        estado: HostelReservaEstado.reservada,
        inicio: dia(-2),
        fin: dia(-1),
      ),
    ]).reservasPorHabitacion;

    expect(mapa, isEmpty);
  });

  test('una estancia ocupada se pinta aunque sus fechas no incluyan hoy', () {
    final mapa = estado([
      reserva(
        id: 1,
        habitacionId: 10,
        estado: HostelReservaEstado.ocupada,
        inicio: dia(1),
        fin: dia(2),
      ),
    ]).reservasPorHabitacion;

    expect(mapa[10]?.id, 1);
  });
}
