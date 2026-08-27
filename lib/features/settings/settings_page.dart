import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/services/settings_service.dart';
import '../../core/vpn_controller.dart';
import '../allowlist/allowlist_page.dart';
import 'excluded_apps_page.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsService>();
    final presetName = kDnsPresets.entries
        .firstWhere((e) => e.value == s.upstreamDns,
            orElse: () => const MapEntry('Personnalisé', ''))
        .key;

    return Scaffold(
      appBar: AppBar(title: const Text('Réglages')),
      body: ListView(
        children: [
          if (context.watch<VpnController>().state == VpnState.on)
            Container(
              width: double.infinity,
              color: Theme.of(context).colorScheme.secondaryContainer,
              padding: const EdgeInsets.all(12),
              child: Text(
                'Le blocage IPv6 et l\'exclusion d\'apps ne prennent effet '
                'qu\'après avoir désactivé puis réactivé la protection.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          const _SectionHeader('Résolveur DNS'),
          ListTile(
            title: const Text('Serveur DNS pour les domaines autorisés'),
            subtitle: Text('$presetName — ${s.upstreamDns}'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _pickDns(context, s),
          ),

          const _SectionHeader('Réseau'),
          SwitchListTile(
            title: const Text('Bloquer tout le trafic IPv6'),
            subtitle: const Text(
                'Recommandé : empêche les fuites de requêtes DNS via IPv6. '
                'Le trafic IPv4 n\'est pas affecté.'),
            value: s.blockIpv6,
            onChanged: (v) => s.blockIpv6 = v,
          ),

          const _SectionHeader('Exceptions'),
          ListTile(
            leading: const Icon(Icons.verified_user_outlined),
            title: const Text('Domaines autorisés / bloqués'),
            subtitle: Text(
                '${s.userAllowlist.length} autorisé(s), ${s.userBlocklist.length} bloqué(s)'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const AllowlistPage()),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.apps),
            title: const Text('Applications exclues'),
            subtitle: Text(s.excludedApps.isEmpty
                ? 'Toutes les apps sont filtrées'
                : '${s.excludedApps.length} app(s) hors filtrage'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const ExcludedAppsPage()),
            ),
          ),

          const _SectionHeader('Général'),
          SwitchListTile(
            title: const Text('Démarrer la protection au démarrage du téléphone'),
            subtitle: const Text(
                'Nécessite d\'avoir déjà accordé le consentement VPN une fois.'),
            value: s.autoStartOnBoot,
            onChanged: (v) => s.autoStartOnBoot = v,
          ),
          ListTile(
            title: const Text('Fréquence de mise à jour des listes'),
            subtitle: Text('Toutes les ${s.updateIntervalHours} h'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _pickInterval(context, s),
          ),

          const _SectionHeader('À propos'),
          const ListTile(
            title: Text('W-Shield'),
            subtitle: Text(
                'Filtrage DNS local, sans root. Aucune donnée envoyée à un tiers.\n'
                'Version 0.3 (dev)'),
          ),
          const SizedBox(height: 16),
          const _PoweredByWkd(),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Future<void> _pickDns(BuildContext context, SettingsService s) async {
    final custom = TextEditingController(text: s.upstreamDns);
    final choice = await showDialog<String>(
      context: context,
      builder: (_) => SimpleDialog(
        title: const Text('Résolveur DNS'),
        children: [
          for (final e in kDnsPresets.entries)
            ListTile(
              leading: Icon(e.value == s.upstreamDns
                  ? Icons.radio_button_checked
                  : Icons.radio_button_unchecked),
              title: Text(e.key),
              subtitle: Text(e.value),
              onTap: () => Navigator.pop(context, e.value),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: TextField(
              controller: custom,
              decoration: const InputDecoration(
                labelText: 'IP personnalisée',
                hintText: '192.168.1.1',
              ),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () => Navigator.pop(context, custom.text.trim()),
              child: const Text('Utiliser'),
            ),
          ),
        ],
      ),
    );
    if (choice != null && choice.isNotEmpty) s.upstreamDns = choice;
  }

  Future<void> _pickInterval(BuildContext context, SettingsService s) async {
    final v = await showDialog<int>(
      context: context,
      builder: (_) => SimpleDialog(
        title: const Text('Fréquence de mise à jour'),
        children: [
          for (final h in [6, 12, 24, 48, 168])
            ListTile(
              leading: Icon(h == s.updateIntervalHours
                  ? Icons.radio_button_checked
                  : Icons.radio_button_unchecked),
              title: Text(h == 168 ? 'Chaque semaine' : 'Toutes les $h h'),
              onTap: () => Navigator.pop(context, h),
            ),
        ],
      ),
    );
    if (v != null) s.updateIntervalHours = v;
  }
}

class _PoweredByWkd extends StatelessWidget {
  const _PoweredByWkd();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        children: [
          Text(
            'PROPULSÉ PAR',
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  letterSpacing: 2,
                ),
          ),
          const SizedBox(height: 8),
          Image.asset(
            'assets/brand/wkd_logo.png',
            height: 96,
            filterQuality: FilterQuality.high,
          ),
          const SizedBox(height: 4),
          Text(
            'Connecter • Innover • Transformer',
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 6),
        child: Text(
          text.toUpperCase(),
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: Theme.of(context).colorScheme.primary,
                letterSpacing: 1,
              ),
        ),
      );
}
