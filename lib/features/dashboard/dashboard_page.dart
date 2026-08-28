import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/services/wireguard_service.dart';
import '../../core/vpn_controller.dart';
import '../vpn/vpn_country_page.dart';

class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context) {
    final vpn = context.watch<VpnController>();
    final scheme = Theme.of(context).colorScheme;
    final on = vpn.state == VpnState.on;
    final connecting = vpn.state == VpnState.connecting;

    return Scaffold(
      appBar: AppBar(title: const Text('W-Shield')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const SizedBox(height: 8),
            Center(
              child: GestureDetector(
                onTap: connecting ? null : vpn.toggle,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  width: 180,
                  height: 180,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: on
                        ? scheme.primaryContainer
                        : scheme.surfaceContainerHighest,
                    boxShadow: on
                        ? [
                            BoxShadow(
                              color: scheme.primary.withValues(alpha: 0.4),
                              blurRadius: 40,
                              spreadRadius: 4,
                            )
                          ]
                        : null,
                  ),
                  child: Center(
                    child: connecting
                        ? const CircularProgressIndicator()
                        : Icon(
                            on ? Icons.shield : Icons.shield_outlined,
                            size: 84,
                            color: on ? scheme.primary : scheme.outline,
                          ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 20),
            Text(
              switch (vpn.state) {
                VpnState.on => 'Protection active',
                VpnState.connecting => 'Connexion…',
                VpnState.error => 'Erreur : ${vpn.lastError ?? "inconnue"}',
                VpnState.off => 'Protection désactivée',
              },
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 28),
            Row(
              children: [
                _StatCard(label: 'Bloqués', value: vpn.stats.blocked, color: scheme.error),
                const SizedBox(width: 12),
                _StatCard(label: 'Autorisés', value: vpn.stats.allowed, color: scheme.primary),
                const SizedBox(width: 12),
                _StatCard(label: 'Requêtes', value: vpn.stats.queries, color: scheme.outline),
              ],
            ),
            const SizedBox(height: 12),
            if (vpn.stats.queries > 0)
              LinearProgressIndicator(
                value: vpn.stats.blockRate,
                minHeight: 8,
                borderRadius: BorderRadius.circular(4),
              ),
            const SizedBox(height: 20),
            const _VpnModeCard(),
            const SizedBox(height: 8),
            const _History24h(),
            const SizedBox(height: 24),
            Text(
              'Le VPN local ne transmet aucune donnée à un serveur externe.\n'
              'Il filtre les requêtes DNS directement sur l\'appareil.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({required this.label, required this.value, required this.color});

  final String label;
  final int value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Card(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
          child: Column(
            children: [
              Text(
                '$value',
                style: Theme.of(context)
                    .textTheme
                    .headlineSmall
                    ?.copyWith(color: color, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              Text(label, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      ),
    );
  }
}

/// Carte affichée quand le mode « VPN pays » (WireGuard) est actif.
class _VpnModeCard extends StatefulWidget {
  const _VpnModeCard();
  @override
  State<_VpnModeCard> createState() => _VpnModeCardState();
}

class _VpnModeCardState extends State<_VpnModeCard> {
  Timer? _t;

  @override
  void initState() {
    super.initState();
    final wg = context.read<WireGuardService>();
    wg.refreshStatus();
    _t = Timer.periodic(const Duration(seconds: 3), (_) => wg.refreshStatus());
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  String _fmt(int b) => b < 1024 * 1024
      ? '${(b / 1024).toStringAsFixed(0)} Ko'
      : '${(b / 1024 / 1024).toStringAsFixed(1)} Mo';

  @override
  Widget build(BuildContext context) {
    final wg = context.watch<WireGuardService>();
    if (!wg.status.up) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: scheme.tertiaryContainer,
      child: ListTile(
        leading: Icon(Icons.vpn_lock, color: scheme.onTertiaryContainer),
        title: Text('VPN pays — ${wg.activeName ?? ""}'),
        subtitle: Text(
            'Bouclier en pause · ↓ ${_fmt(wg.status.rx)}  ↑ ${_fmt(wg.status.tx)}'),
        trailing: TextButton(
          onPressed: wg.disconnect,
          child: const Text('Couper'),
        ),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const VpnCountryPage()),
        ),
      ),
    );
  }
}

/// Histogramme des blocages sur 24 h, rafraîchi toutes les 15 s.
class _History24h extends StatefulWidget {
  const _History24h();

  @override
  State<_History24h> createState() => _History24hState();
}

class _History24hState extends State<_History24h> {
  LifetimeStats _s = LifetimeStats.empty();
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _load();
    _t = Timer.periodic(const Duration(seconds: 15), (_) => _load());
  }

  Future<void> _load() async {
    final s = await context.read<VpnController>().fetchLifetimeStats();
    if (mounted) setState(() => _s = s);
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final data = _s.history;
    final maxV = data.isEmpty ? 0 : data.reduce((a, b) => a > b ? a : b);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Bloqués sur 24 h', style: Theme.of(context).textTheme.titleSmall),
            Text('total : ${_s.blocked}',
                style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 64,
          child: (maxV == 0)
              ? Center(
                  child: Text('Pas encore de données',
                      style: Theme.of(context).textTheme.bodySmall))
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (var i = 0; i < data.length; i++)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 1),
                          child: Container(
                            height: (data[i] / maxV * 60).clamp(2, 60).toDouble(),
                            decoration: BoxDecoration(
                              color: i == data.length - 1
                                  ? scheme.primary
                                  : scheme.primary.withValues(alpha: 0.45),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('-24 h', style: Theme.of(context).textTheme.labelSmall),
            Text('maintenant', style: Theme.of(context).textTheme.labelSmall),
          ],
        ),
      ],
    );
  }
}
