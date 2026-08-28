import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'package:package_info_plus/package_info_plus.dart';

import '../../core/services/backup_service.dart';
import '../../core/services/settings_service.dart';
import '../../core/services/update_service.dart';
import '../../core/services/wireguard_service.dart';
import '../../core/vpn_controller.dart';
import '../allowlist/allowlist_page.dart';
import '../vpn/vpn_country_page.dart';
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
          Builder(builder: (context) {
            final dohName = kDohPresets.entries
                .firstWhere((e) => e.value == s.dohUrl,
                    orElse: () => const MapEntry('Personnalisé', ''))
                .key;
            final on = s.dohUrl.isNotEmpty;
            return ListTile(
              leading: Icon(on ? Icons.lock : Icons.lock_open,
                  color: on ? Theme.of(context).colorScheme.primary : null),
              title: const Text('DNS chiffré (DoH)'),
              subtitle: Text(on
                  ? '$dohName — requêtes DNS chiffrées'
                  : 'Désactivé — DNS en clair vers ${s.upstreamDns}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _pickDoh(context, s),
            );
          }),
          ListTile(
            title: const Text('Serveur DNS en clair (repli)'),
            subtitle: Text(
                s.dohUrl.isEmpty ? '$presetName — ${s.upstreamDns}' : 'Non utilisé (DoH actif)'),
            enabled: s.dohUrl.isEmpty,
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
          SwitchListTile(
            title: const Text('Empêcher le contournement du DNS'),
            subtitle: const Text(
                'Capture ~70 résolveurs publics et coupe leurs canaux chiffrés '
                '(DoH 443, DoT 853, DNS/TCP) par un RST immédiat — Chrome, Firefox '
                'et le « DNS privé » d\'Android retombent sur le filtre. '
                'À désactiver si vous utilisez volontairement un DNS privé.'),
            value: s.blockDnsBypass,
            onChanged: (v) => s.blockDnsBypass = v,
          ),

          const _SectionHeader('VPN'),
          Builder(builder: (context) {
            final wg = context.watch<WireGuardService>();
            return ListTile(
              leading: Icon(wg.status.up ? Icons.vpn_lock : Icons.public,
                  color: wg.status.up
                      ? Theme.of(context).colorScheme.primary
                      : null),
              title: const Text('Changer de pays (WireGuard)'),
              subtitle: Text(wg.status.up
                  ? 'Connecté — ${wg.activeName ?? ""}'
                  : 'Masquer l\'IP, apparaître ailleurs. Config à fournir.'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const VpnCountryPage()),
              ),
            );
          }),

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
          ListTile(
            leading: const Icon(Icons.mobiledata_off),
            title: const Text('Applications sans Internet'),
            subtitle: Text(s.blockedApps.isEmpty
                ? 'Aucune app bloquée'
                : '${s.blockedApps.length} app(s) sans accès réseau'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const BlockedAppsPage()),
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

          const _SectionHeader('Sauvegarde'),
          const _BackupTiles(),

          const _SectionHeader('À propos'),
          const _UpdateTile(),
          const ListTile(
            title: Text('W-Shield'),
            subtitle: Text(
                'Filtrage DNS local, sans root. Aucune donnée envoyée à un tiers.'),
          ),
          const SizedBox(height: 16),
          const _PoweredByWkd(),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Future<void> _pickDoh(BuildContext context, SettingsService s) async {
    final custom = TextEditingController(
      text: s.dohUrl.startsWith('http') ? s.dohUrl : '',
    );
    final choice = await showDialog<String>(
      context: context,
      builder: (_) => SimpleDialog(
        title: const Text('DNS chiffré (DoH)'),
        children: [
          for (final e in kDohPresets.entries)
            ListTile(
              leading: Icon(e.value == s.dohUrl
                  ? Icons.radio_button_checked
                  : Icons.radio_button_unchecked),
              title: Text(e.key),
              subtitle: e.value.isEmpty ? null : Text(e.value),
              onTap: () => Navigator.pop(context, e.value),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: TextField(
              controller: custom,
              decoration: const InputDecoration(
                labelText: 'URL DoH personnalisée',
                hintText: 'https://…/dns-query',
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
    if (choice != null) s.dohUrl = choice;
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

class _UpdateTile extends StatefulWidget {
  const _UpdateTile();
  @override
  State<_UpdateTile> createState() => _UpdateTileState();
}

class _UpdateTileState extends State<_UpdateTile> {
  final _svc = UpdateService();
  String _version = '…';
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    PackageInfo.fromPlatform().then((i) {
      if (mounted) setState(() => _version = 'v${i.version} (${i.buildNumber})');
    });
  }

  Future<void> _check() async {
    setState(() => _checking = true);
    final rel = await _svc.check();
    if (!mounted) return;
    setState(() => _checking = false);
    if (rel == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('W-Shield est à jour.')),
      );
      return;
    }
    _showRelease(rel);
  }

  void _showRelease(AppRelease r) {
    showDialog<void>(
      context: context,
      builder: (dctx) => AlertDialog(
        title: Text('Version ${r.version} disponible'),
        content: SingleChildScrollView(
          child: Text(r.notes.isEmpty ? 'Nouvelle version.' : r.notes),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dctx),
            child: const Text('Plus tard'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(dctx);
              _download(r);
            },
            child: Text('Installer${r.sizeLabel.isEmpty ? '' : ' (${r.sizeLabel})'}'),
          ),
        ],
      ),
    );
  }

  Future<void> _download(AppRelease r) async {
    final progress = ValueNotifier<double>(0);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        title: const Text('Téléchargement…'),
        content: ValueListenableBuilder<double>(
          valueListenable: progress,
          builder: (_, v, __) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              LinearProgressIndicator(value: v == 0 ? null : v),
              const SizedBox(height: 8),
              Text('${(v * 100).round()} %'),
            ],
          ),
        ),
      ),
    );
    try {
      await _svc.downloadAndInstall(r, onProgress: (v) => progress.value = v);
      if (mounted) Navigator.of(context).pop(); // ferme le dialog
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Échec : $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: _checking
          ? const SizedBox(
              width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
          : const Icon(Icons.system_update),
      title: const Text('Vérifier les mises à jour'),
      subtitle: Text('Version installée : $_version'),
      onTap: _checking ? null : _check,
    );
  }
}

class _BackupTiles extends StatelessWidget {
  const _BackupTiles();

  Future<void> _export(BuildContext context) async {
    try {
      final path = await BackupService().exportToFile();
      final json = await BackupService().exportJson();
      await Clipboard.setData(ClipboardData(text: json));
      if (!context.mounted) return;
      showDialog<void>(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('Sauvegarde créée'),
          content: Text(
              'Copiée dans le presse-papier et enregistrée :\n\n$path\n\n'
              '(les configs WireGuard ne sont pas incluses)'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('OK')),
          ],
        ),
      );
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Échec : $e')));
      }
    }
  }

  Future<void> _import(BuildContext context) async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Restaurer des réglages'),
        content: TextField(
          controller: ctrl,
          minLines: 5,
          maxLines: 12,
          decoration: const InputDecoration(
            hintText: 'Colle ici le JSON de sauvegarde',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Annuler')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Restaurer')),
        ],
      ),
    );
    if (ok != true) return;
    final err = await BackupService().importJson(ctrl.text);
    if (!context.mounted) return;
    if (err != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(err)));
      return;
    }
    await context.read<SettingsService>().syncAllToNative();
    if (!context.mounted) return;
    showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Réglages restaurés'),
        content: const Text(
            'Redémarre W-Shield pour que tout soit pris en compte '
            '(listes, exceptions, exclusions).'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context), child: const Text('OK')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      ListTile(
        leading: const Icon(Icons.save_alt),
        title: const Text('Exporter les réglages'),
        subtitle: const Text('Fichier JSON + presse-papier (sans les VPN)'),
        onTap: () => _export(context),
      ),
      ListTile(
        leading: const Icon(Icons.restore),
        title: const Text('Restaurer des réglages'),
        subtitle: const Text('Depuis un JSON collé'),
        onTap: () => _import(context),
      ),
    ]);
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
