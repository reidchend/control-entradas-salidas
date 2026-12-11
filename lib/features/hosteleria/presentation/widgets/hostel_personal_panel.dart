import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/data/postgres_guard.dart';
import '../../../../core/models/usuario.dart';
import '../../../configuracion/presentation/widgets/bd_no_disponible.dart';
import '../../../pos/presentation/widgets/usuario_card.dart';
import '../../data/hostel_session.dart';
import '../../data/hostel_turno_models.dart';
import '../../data/hosteleria_providers.dart';
import '../dialogs/hostel_pin_dialog.dart';

/// Pestaña Personal del login: elegir recepcionista y abrir/unirse al turno.
///
/// Si ya hay un turno abierto, el usuario se une a él; si no hay ninguno, el
/// primero que entra lo abre.
class HostelPersonalPanel extends ConsumerStatefulWidget {
  const HostelPersonalPanel({super.key});

  @override
  ConsumerState<HostelPersonalPanel> createState() =>
      _HostelPersonalPanelState();
}

class _HostelPersonalPanelState extends ConsumerState<HostelPersonalPanel> {
  int? _selectedId;
  bool _entrando = false;

  Future<void> _login(Usuario u) async {
    if (_entrando) return;
    setState(() {
      _selectedId = u.id;
      _entrando = true;
    });
    try {
      // Los usuarios con PIN se validan dentro del diálogo, que también
      // inicia la sesión; al volver con un resultado ya se unió/abrió turno.
      if (u.pinHash != null && u.pinHash!.isNotEmpty) {
        final result = await showHostelPinDialog(context, u);
        if (!mounted) return;
        if (result == null || result == HostelLoginResult.pinIncorrecto) {
          ref.invalidate(hostelUsuariosProvider);
        }
        return;
      }

      final result =
          await ref.read(hostelSessionProvider.notifier).iniciarSesion(u);
      if (!mounted) return;
      if (result == HostelLoginResult.pinIncorrecto) {
        _snack('PIN incorrecto', error: true);
      }
    } catch (e) {
      if (!mounted) return;
      _snack('No se pudo iniciar sesión: $e', error: true);
    } finally {
      if (mounted) setState(() => _entrando = false);
    }
  }

  void _snack(String mensaje, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(mensaje),
        backgroundColor: error ? Theme.of(context).colorScheme.error : null,
        duration: const Duration(seconds: 6),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final usuarios = ref.watch(hostelUsuariosProvider);
    final estadoBd = ref.watch(estadoBdProvider);
    final turno = ref.watch(hostelTurnoAbiertoProvider).valueOrNull;
    final enTurno =
        ref.watch(hostelUsuariosEnTurnoProvider).valueOrNull ?? <int>{};

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1000),
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Image.asset('assets/icono_morado.png', width: 40, height: 40),
                const SizedBox(width: 10),
                Text(
                  'Lycoris Hosteleria',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
              ],
            ),
            const SizedBox(height: 4),
            Center(
              child: Text(
                turno != null
                    ? 'Se unirá al turno abierto por ${turno.aperturistaNombre}'
                    : 'Seleccione el recepcionista que abre el turno',
                textAlign: TextAlign.center,
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
            const SizedBox(height: 16),
            _TurnoBanner(turno: turno),
            const SizedBox(height: 16),
            usuarios.when(
              loading: () => estadoBd == EstadoBd.conectando
                  ? const Center(child: CircularProgressIndicator())
                  : const Center(child: BdNoDisponible()),
              error: (e, _) => const Center(child: BdNoDisponible()),
              data: (lista) => lista.isEmpty
                  ? _sinRecepcionistas(scheme)
                  : Column(
                      children: [
                        LayoutBuilder(
                          builder: (context, constraints) {
                            const spacing = 12.0;
                            final columnas = (constraints.maxWidth / 300)
                                .floor()
                                .clamp(1, 4)
                                .toInt();
                            final ancho = (constraints.maxWidth -
                                    spacing * (columnas - 1)) /
                                columnas;
                            return Wrap(
                              alignment: WrapAlignment.center,
                              spacing: spacing,
                              runSpacing: spacing,
                              children: [
                                for (final u in lista)
                                  SizedBox(
                                    width: ancho,
                                    child: UsuarioCard(
                                      usuario: u,
                                      selected: u.id == _selectedId,
                                      turnoAbierto: enTurno.contains(u.id),
                                      onTap:
                                          _entrando ? null : () => _login(u),
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: 24),
                        Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 560),
                            child: _loginButton(lista),
                          ),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sinRecepcionistas(ColorScheme scheme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            const Icon(Icons.person_off_outlined, size: 48),
            const SizedBox(height: 8),
            const Text('No hay recepcionistas con acceso',
                style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text(
              'Asigne el módulo Hostelería a un usuario desde la '
              'administración de usuarios (Configuración).',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  Widget _loginButton(List<Usuario> lista) {
    final selected = lista.where((u) => u.id == _selectedId).firstOrNull;
    return FilledButton.icon(
      onPressed: selected == null || _entrando
          ? null
          : () => _login(selected),
      icon: _entrando
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                  strokeWidth: 2, color: Colors.white),
            )
          : const Icon(Icons.login),
      label: Text(selected == null
          ? 'Iniciar sesión'
          : 'Iniciar sesión como ${selected.nombre}'),
    );
  }
}

/// Resumen compacto del turno abierto (o aviso si no hay ninguno).
class _TurnoBanner extends StatelessWidget {
  const _TurnoBanner({required this.turno});

  final HostelTurnoAbierto? turno;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final t = turno;
    if (t == null) return const SizedBox.shrink();

    final dentro = t.participantes.where((p) => p.enTurno).length;
    return Card(
      color: scheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Icon(Icons.storefront, color: scheme.onPrimaryContainer),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Turno abierto · abrió ${t.aperturistaNombre}',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$dentro ${dentro == 1 ? 'usuario' : 'usuarios'} dentro · '
                    '${t.cobros} cobros',
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
