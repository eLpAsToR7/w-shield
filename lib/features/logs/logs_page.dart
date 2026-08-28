import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/services/settings_service.dart';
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
  String _query = '';
  StreamSubscription<DnsLogEntry>? _sub;
  final _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    final vpn = context.read<VpnController>();
    _entries.addAll(vpn.recentLogs);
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
    _searchCtrl.dispose();
    super.dispose();
  }

  List<DnsLogEntry> get _visible {
    final q = _query.trim().toLowerCase();
    return _entries.where((e) {
      if (_onlyBlocked && !e.blocked) return false;
      if (q.isNotEmpty && !e.domain.toLowerCase().contains(q)) return false;
      return true;
    }).toList();
  }

  String _hms(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:'
      '${t.minute.toString().padLeft(2, '0')}:'
      '${t.second.toString().padLeft(2, '0')}';

  Future<void> _copyVisible() async {
    final txt = _visible
        .map((e) => '${_hms(e.at)}\t${e.blocked ? "BLOCK" : "ok   "}\t${e.domain}')
        .join('\n');
    await Clipboard.setData(ClipboardData(text: txt));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('${_visible.length} lignes copiées')));
    }
  }

  void _actions(DnsLogEntry e) {
    final s = context.read<SettingsService>();
    final allowed = s.userAllowlist.contains(e.domain);
    final blocked = s.userBlocklist.contains(e.domain);
    showModalBottomSheet<void>(
      context: context,
      builder: (_) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            title: Text(e.domain),
            subtitle: Text(e.blocked ? 'Bloqué' : 'Autorisé'),
          ),
          const Divider(height: 1),
          Builder(builder: (sheetCtx) => ListTile(
            leading: Icon(allowed ? Icons.check_circle : Icons.verified_user_outlined),
            title: Text(allowed ? 'Retirer des autorisés' : 'Toujours autoriser'),
            onTap: () async {
              final nav = Navigator.of(sheetCtx);
              final list = s.userAllowlist.toList();
              allowed ? list.remove(e.domain) : list.add(e.domain);
              await s.setUserAllowlist(list);
              nav.pop();
            },
          )),
          Builder(builder: (sheetCtx) => ListTile(
            leading: Icon(blocked ? Icons.block : Icons.block_outlined),
            title: Text(blocked ? 'Retirer des bloqués' : 'Toujours bloquer'),
            onTap: () async {
              final nav = Navigator.of(sheetCtx);
              final list = s.userBlocklist.toList();
              blocked ? list.remove(e.domain) : list.add(e.domain);
              await s.setUserBlocklist(list);
              nav.pop();
            },
          )),
          ListTile(
            leading: const Icon(Icons.copy),
            title: const Text('Copier le domaine'),
            onTap: () {
              Clipboard.setData(ClipboardData(text: e.domain));
              Navigator.pop(context);
            },
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visible;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Journal'),
        actions: [
          IconButton(
            tooltip: 'Copier',
            icon: const Icon(Icons.copy_all),
            onPressed: visible.isEmpty ? null : _copyVisible,
          ),
          const Text('Bloqués'),
          Switch(
            value: _onlyBlocked,
            onChanged: (v) => setState(() => _onlyBlocked = v),
          ),
          const SizedBox(width: 8),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(52),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: TextField(
              controller: _searchCtrl,
              onChanged: (v) => setState(() => _query = v),
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                hintText: 'Filtrer par domaine…',
                prefixIcon: const Icon(Icons.search, size: 18),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.clear, size: 18),
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() => _query = '');
                        },
                      ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(20),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
        ),
      ),
      body: visible.isEmpty
          ? Center(
              child: Text(
                  _query.isNotEmpty
                      ? 'Rien ne correspond à « $_query ».'
                      : 'Aucune requête captée pour l\'instant.\n'
                          'Active la protection et navigue un peu.',
                  textAlign: TextAlign.center))
          : ListView.builder(
              itemCount: visible.length,
              itemBuilder: (_, i) {
                final e = visible[i];
                return ListTile(
                  dense: true,
                  leading: Icon(
                    e.blocked ? Icons.block : Icons.check_circle_outline,
                    color: e.blocked ? scheme.error : scheme.primary,
                  ),
                  title: Text(e.domain),
                  trailing: Text(_hms(e.at),
                      style: Theme.of(context).textTheme.labelSmall),
                  onTap: () => _actions(e),
                );
              },
            ),
    );
  }
}
