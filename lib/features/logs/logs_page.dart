import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/vpn_controller.dart';

/// Journal temps réel des requêtes DNS vues par le VPN.
class LogsPage extends StatefulWidget {
  const LogsPage({super.key});

  @override
  State<LogsPage> createState() => _LogsPageState();
}

class _LogsPageState extends State<LogsPage> {
  final List<DnsLogEntry> _entries = [];
  bool _onlyBlocked = false;
  StreamSubscription<DnsLogEntry>? _sub;

  @override
  void initState() {
    super.initState();
    final vpn = context.read<VpnController>();
    _entries.addAll(vpn.recentLogs); // historique déjà capté sur les autres onglets
    _sub = vpn.logStream.listen((e) {
      if (!mounted) return;
      setState(() {
        _entries.insert(0, e);
        if (_entries.length > 500) _entries.removeLast();
      });
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final visible =
        _onlyBlocked ? _entries.where((e) => e.blocked).toList() : _entries;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Journal'),
        actions: [
          const Text('Bloqués'),
          Switch(
            value: _onlyBlocked,
            onChanged: (v) => setState(() => _onlyBlocked = v),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: visible.isEmpty
          ? const Center(
              child: Text(
                  'Aucune requête captée pour l\'instant.\n'
                  'Active la protection et navigue un peu.',
                  textAlign: TextAlign.center))
          : ListView.builder(
              itemCount: visible.length,
              itemBuilder: (_, i) {
                final e = visible[i];
                final t = e.at;
                return ListTile(
                  dense: true,
                  leading: Icon(
                    e.blocked ? Icons.block : Icons.check_circle_outline,
                    color: e.blocked ? scheme.error : scheme.primary,
                  ),
                  title: Text(e.domain),
                  trailing: Text(
                    '${t.hour.toString().padLeft(2, '0')}:'
                    '${t.minute.toString().padLeft(2, '0')}:'
                    '${t.second.toString().padLeft(2, '0')}',
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                );
              },
            ),
    );
  }
}
