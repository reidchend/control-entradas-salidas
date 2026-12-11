import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/updater/auto_update_checker.dart';
import '../../../configuracion/presentation/dialogs/db_config_dialog.dart';
import '../../data/hostel_session.dart';
import '../../data/hosteleria_providers.dart';
import 'hostel_personal_panel.dart';
import 'hostel_turnos_panel.dart';

/// Login de Hostelería: pestañas **Personal** (elegir recepcionista y
/// abrir/unirse al turno) y **Turnos** (turno abierto e historial), igual que
/// el POS.
class HostelLoginView extends ConsumerStatefulWidget {
  const HostelLoginView({super.key});

  @override
  ConsumerState<HostelLoginView> createState() => _HostelLoginViewState();
}

class _HostelLoginViewState extends ConsumerState<HostelLoginView>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  Timer? _refresh;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 2, vsync: this);
    // Mantiene fresco el turno abierto mientras se está en el login: si otra
    // terminal lo abre o lo cierra, las tarjetas se actualizan sin refrescar
    // a mano.
    _refresh = Timer.periodic(const Duration(seconds: 10), (_) {
      if (!mounted) return;
      ref.invalidate(hostelTurnoAbiertoProvider);
      ref.invalidate(hostelUsuariosEnTurnoProvider);
    });
    // Aviso dejado por la revalidación (p. ej. el turno se cerró en otra
    // terminal). Se muestra una sola vez al llegar al login.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final aviso = ref.read(avisoHostelSesionProvider);
      if (aviso == null) return;
      ref.read(avisoHostelSesionProvider.notifier).state = null;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(aviso)),
      );
    });
  }

  @override
  void dispose() {
    _refresh?.cancel();
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Lycoris Hosteleria'),
        leading: Image.asset(
          'assets/icono_morado.png',
          width: 30,
          height: 30,
          fit: BoxFit.cover,
        ),
        actions: [
          // Siempre disponible: con la base caída o sin configurar es la
          // única forma de llegar al panel de conexión sin pasar por el login.
          IconButton(
            tooltip: 'Configurar conexión',
            onPressed: () => showDbConfigDialog(context),
            icon: const Icon(Icons.settings_ethernet),
          ),
        ],
        bottom: TabBar(
          controller: _tabs,
          tabs: const [
            Tab(icon: Icon(Icons.people_outline), text: 'Personal'),
            Tab(icon: Icon(Icons.storefront_outlined), text: 'Turnos'),
          ],
        ),
      ),
      body: Stack(
        children: [
          TabBarView(
            controller: _tabs,
            children: [
              const HostelPersonalPanel(),
              HostelTurnosPanel(onIrAPersonal: () => _tabs.animateTo(0)),
            ],
          ),
          const Align(
            alignment: Alignment.topRight,
            child: AutoUpdateChecker(),
          ),
        ],
      ),
    );
  }
}
