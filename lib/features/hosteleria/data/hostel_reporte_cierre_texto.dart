import '../../../core/models/pos_cierre_models.dart';
import '../../pos/data/reporte_cierre_texto.dart';

/// Texto del reporte de cierre de turno de **Hostelería**.
///
/// Igual que el del POS, **no incluye montos ni el símbolo $**: solo
/// participantes, tiempos y cantidad de cobros por método. Se genera al
/// cerrar, pero el envío por WhatsApp queda desactivado por ahora (el cierre
/// de hostelería no pertenece al grupo de reportes del POS).
String hostelReporteCierreTexto(CierreCaja c) {
  final sb = StringBuffer();
  sb.writeln('🏨 *CIERRE DE TURNO · HOSTELERÍA*');
  sb.writeln('Apertura: ${fmtFechaCierre(c.abiertaEn)}');
  sb.writeln('Cierre: ${fmtFechaCierre(c.cerradaEn)}');
  sb.writeln('Duración: ${duracionCierreTexto(c)}');
  sb.writeln('');

  final usuarios = c.reporteSimple.porUsuario;
  if (usuarios.isNotEmpty) {
    sb.writeln('👥 *PARTICIPANTES*');
    for (final u in usuarios) {
      sb.writeln(
        '  ${u.nombre}${u.esAperturista ? ' (aperturó)' : ''}'
        '${u.esCerrador ? ' (cerró)' : ''}',
      );
    }
    sb.writeln('');
  }

  sb.writeln('💳 *COBROS POR MÉTODO*');
  sb.writeln('━━━━━━━━━━━━━━━━━━');
  if (c.reporteSimple.lineas.isEmpty) {
    sb.writeln('  Sin cobros registrados');
  } else {
    for (final l in c.reporteSimple.lineas) {
      sb.writeln('  • *${l.nombre}*: ${fmtNumCierre(l.cantidad)}');
    }
  }
  sb.writeln('');

  sb.writeln('_Lycoris Hostelería_');
  return sb.toString();
}
