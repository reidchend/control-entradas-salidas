import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/formato_moneda.dart';
import '../../data/cuenta_models.dart';
import '../../data/hosteleria_providers.dart';
import '../../data/metodo_pago_models.dart';
import '../dialogs/cuenta_nueva_dialog.dart';
import '../dialogs/cuentas_cliente_dialog.dart';
import '../dialogs/pagar_cuenta_dialog.dart';
import 'cuenta_resumen_card.dart';

/// Segunda vista de Hostelería: cuentas de clientes y su historial.
class CuentasPanel extends ConsumerStatefulWidget {
  const CuentasPanel({super.key});

  @override
  ConsumerState<CuentasPanel> createState() => _CuentasPanelState();
}

class _CuentasPanelState extends ConsumerState<CuentasPanel> {
  final _buscarCtrl = TextEditingController();
  String _q = '';

  @override
  void dispose() {
    _buscarCtrl.dispose();
    super.dispose();
  }

  Future<void> _abrir(CuentaResumen resumen) async {
    final repo = ref.read(hosteleriaRepoProvider);
    if (repo == null) return;
    await showCuentasClienteDialog(
      context,
      repo: repo,
      huespedId: resumen.huespedId,
    );
    ref.invalidate(hostelEstadoProvider);
  }

  Future<void> _nueva() async {
    final repo = ref.read(hosteleriaRepoProvider);
    if (repo == null) return;
    final resultado = await showCuentaNuevaDialog(context, repo: repo);
    if (resultado == null || !mounted) return;

    if (resultado.accion == AccionCargo.usarFavor) {
      try {
        final res = await repo.cuentas.registrarPago(
          pago: PagoCheckin(
            metodo: MetodoPago.efectivo,
            montoRecibido: 0,
            usarSaldoFavor: true,
            cuentaIds: [resultado.cuentaId],
          ),
          huespedId: resultado.huespedId,
        );
        if (mounted) {
          final msg = res.aplicado > 0.005
              ? 'Se aplicó ${formatoMoneda(res.aplicado)} del saldo a favor.'
              : 'No se pudo aplicar saldo a favor.';
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(msg)));
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Error al aplicar saldo a favor: $e')),
          );
        }
      }
    }

    ref.invalidate(hostelResumenesCuentasProvider);
    ref.invalidate(hostelEstadoProvider);

    if (resultado.accion == AccionCargo.pagarAhora && mounted) {
      final resumen = await repo.cuentas.resumen(resultado.huespedId);
      final cuenta = resumen.cuentas
          .where((c) => c.id == resultado.cuentaId && c.saldoPendiente > 0.005)
          .firstOrNull;
      if (cuenta != null && mounted) {
        final ok = await showPagarCuentasDialog(
          context,
          repo: repo,
          cuentas: [cuenta],
          resumen: resumen,
        );
        if (ok && mounted) {
          ref.invalidate(hostelResumenesCuentasProvider);
          ref.invalidate(hostelEstadoProvider);
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final resumenes = ref.watch(hostelResumenesCuentasProvider(_q));

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _buscarCtrl,
                  onChanged: (v) => setState(() => _q = v.trim()),
                  decoration: InputDecoration(
                    labelText: 'Buscar cliente por nombre o documento',
                    prefixIcon: const Icon(Icons.search),
                    border: const OutlineInputBorder(),
                    contentPadding: const EdgeInsets.symmetric(vertical: 8),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              FilledButton.icon(
                onPressed: _nueva,
                icon: const Icon(Icons.add),
                label: const Text('Nueva cuenta'),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Deudas pendientes y saldos a favor · clic en un cliente para ver su historial',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          ),
        ),
        Expanded(
          child: resumenes.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.error_outline, size: 48, color: scheme.error),
                  const SizedBox(height: 8),
                  Text('Error al cargar cuentas: $e'),
                ],
              ),
            ),
            data: (lista) => lista.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.receipt_long_outlined,
                            size: 56, color: scheme.onSurfaceVariant),
                        const SizedBox(height: 12),
                        const Text('No hay cuentas registradas'),
                        const SizedBox(height: 6),
                        Text(
                          'El costo de la habitación se agregará aquí al hacer check-in.',
                          style: TextStyle(
                              fontSize: 12, color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: lista.length,
                    itemBuilder: (context, i) => CuentaResumenCard(
                      resumen: lista[i],
                      onTap: () => _abrir(lista[i]),
                    ),
                  ),
          ),
        ),
      ],
    );
  }
}
