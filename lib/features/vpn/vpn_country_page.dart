import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

import '../../core/services/wireguard_service.dart';

class VpnCountryPage extends StatefulWidget {
  const VpnCountryPage({super.key});

  @override
  State<VpnCountryPage> createState() => _VpnCountryPageState();
}

class _VpnCountryPageState extends State<VpnCountryPage> {
  String? _ipLine;
  bool _checkingIp = false;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    final wg = context.read<WireGuardService>();
    wg.refreshStatus();
    _poll = Timer.periodic(const Duration(seconds: 2), (_) => wg.refreshStatus());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  String _fmt(int bytes) {
    if (bytes < 1024) return '$bytes o';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} Ko';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / 1024 / 1024).toStringAsFixed(1)} Mo';
    }
    return '${(bytes / 1024 / 1024 / 1024).toStringAsFixed(2)} Go';
  }

  Future<void> _checkIp() async {
    setState(() {
      _checkingIp = true;
      _ipLine = null;
    });
    try {
      final r = await http
          .get(Uri.parse('http://ip-api.com/json/?fields=query,country,city,isp'))
          .timeout(const Duration(seconds: 8));
      final j = jsonDecode(r.body) as Map<String, dynamic>;
      setState(() => _ipLine =
          '${j['query']} — ${j['city'] ?? ''} ${j['country'] ?? ''} (${j['isp'] ?? ''})');
    } catch (e) {
      setState(() => _ipLine = 'Échec : $e');
    } finally {
      if (mounted) setState(() => _checkingIp = false);
    }
  }

  Future<void> _importFile(WireGuardService wg) async {
    final res = await FilePicker.platform.pickFiles(
      type: FileType.any,
      withData: true,
    );
    if (res == null || res.files.isEmpty) return;
    final f = res.files.first;
    final bytes = f.bytes;
    if (bytes == null) return;
    final text = utf8.decode(bytes, allowMalformed: true);
    final name = f.name
        .replaceAll(RegExp(r'\.(conf|txt|dat)$', caseSensitive: false), '')
        .replaceAll(RegExp(r'\.conf$', caseSensitive: false), '');
    await _finishImport(wg, name, text);
  }

  Future<void> _pasteText(WireGuardService wg) async {
    final nameCtrl = TextEditingController();
    final textCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Coller une config WireGuard'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: 'Nom (ex. Proton US)'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: textCtrl,
              minLines: 6,
              maxLines: 12,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              decoration: const InputDecoration(
                labelText: '[Interface] …',
                alignLabelWithHint: true,
                border: OutlineInputBorder(),
              ),
            ),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Annuler')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Ajouter')),
        ],
      ),
    );
    if (ok == true) {
      await _finishImport(wg, nameCtrl.text, textCtrl.text);
    }
  }

  Future<void> _finishImport(
      WireGuardService wg, String name, String text) async {
    final err = await wg.addConfig(name, text);
    if (!mounted) return;
    if (err != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Config invalide : $err')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final wg = context.watch<WireGuardService>();
    final st = wg.status;

    return Scaffold(
      appBar: AppBar(title: const Text('VPN — Changer de pays')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 96),
        children: [
          Container(
            color: Theme.of(context).colorScheme.surfaceContainerHigh,
            padding: const EdgeInsets.all(16),
            child: Text(
              'Tunnel WireGuard vers TON serveur (Proton VPN gratuit, Mullvad, VPS…). '
              'Masque ton IP et te place dans le pays du serveur.\n\n'
              'Ce mode remplace le Bouclier : les deux ne tournent pas ensemble. '
              'Le blocage des pubs se fait alors via le DNS du tunnel.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),

          if (!st.up && st.error != null && st.error!.isNotEmpty)
            Card(
              margin: const EdgeInsets.all(12),
              color: Theme.of(context).colorScheme.errorContainer,
              child: ListTile(
                leading: const Icon(Icons.error_outline),
                title: const Text('Dernière tentative échouée'),
                subtitle: Text(st.error!),
              ),
            ),

          if (st.up)
            Card(
              margin: const EdgeInsets.all(12),
              color: Theme.of(context).colorScheme.secondaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      const Icon(Icons.lock, size: 18),
                      const SizedBox(width: 8),
                      Text('Connecté — ${wg.activeName ?? ""}',
                          style: Theme.of(context).textTheme.titleMedium),
                    ]),
                    const SizedBox(height: 8),
                    Text('Reçu ${_fmt(st.rx)}  ·  Envoyé ${_fmt(st.tx)}'),
                    const SizedBox(height: 8),
                    if (_ipLine != null) Text(_ipLine!),
                    Row(children: [
                      TextButton.icon(
                        onPressed: _checkingIp ? null : _checkIp,
                        icon: _checkingIp
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.travel_explore),
                        label: const Text('Vérifier mon IP'),
                      ),
                      const Spacer(),
                      FilledButton.tonal(
                        onPressed: wg.disconnect,
                        child: const Text('Déconnecter'),
                      ),
                    ]),
                  ],
                ),
              ),
            ),

          SwitchListTile(
            title: const Text('Bloquer les pubs via le DNS du tunnel'),
            subtitle: const Text(
                'Force AdGuard DNS dans la config. Décoche si ton fournisseur '
                'a déjà un DNS filtrant ou si tu veux garder son DNS.'),
            value: wg.filterDns,
            onChanged: (v) => wg.filterDns = v,
          ),

          const Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text('MES CONFIGURATIONS',
                style: TextStyle(fontSize: 11, letterSpacing: 1)),
          ),
          if (wg.configs.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Aucune. Importe un fichier .conf ci-dessous.'),
            ),
          for (final c in wg.configs)
            Dismissible(
              key: ValueKey(c.name),
              direction: DismissDirection.endToStart,
              background: Container(
                color: Theme.of(context).colorScheme.error,
                alignment: Alignment.centerRight,
                padding: const EdgeInsets.only(right: 20),
                child: const Icon(Icons.delete, color: Colors.white),
              ),
              onDismissed: (_) => wg.removeConfig(c.name),
              child: ListTile(
                leading: Icon(
                  st.up && wg.activeName == c.name
                      ? Icons.check_circle
                      : Icons.vpn_key_outlined,
                  color: st.up && wg.activeName == c.name
                      ? Theme.of(context).colorScheme.primary
                      : null,
                ),
                title: Text(c.name),
                subtitle: Text(c.label, maxLines: 1, overflow: TextOverflow.ellipsis),
                trailing: st.up && wg.activeName == c.name
                    ? TextButton(
                        onPressed: wg.disconnect, child: const Text('Couper'))
                    : FilledButton(
                        onPressed: () async {
                          final err = await wg.connect(c);
                          if (err != null && context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('Échec : $err')));
                          }
                        },
                        child: const Text('Connecter'),
                      ),
              ),
            ),

          const SizedBox(height: 12),
          OverflowBar(
            alignment: MainAxisAlignment.center,
            children: [
              OutlinedButton.icon(
                onPressed: () => _importFile(wg),
                icon: const Icon(Icons.upload_file),
                label: const Text('Importer .conf'),
              ),
              OutlinedButton.icon(
                onPressed: () => _pasteText(wg),
                icon: const Icon(Icons.content_paste),
                label: const Text('Coller le texte'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
