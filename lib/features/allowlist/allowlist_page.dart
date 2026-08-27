import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/services/settings_service.dart';

class AllowlistPage extends StatelessWidget {
  const AllowlistPage({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Exceptions'),
          bottom: const TabBar(tabs: [
            Tab(text: 'Autorisés'),
            Tab(text: 'Bloqués (perso)'),
          ]),
        ),
        body: const TabBarView(children: [
          _DomainList(allow: true),
          _DomainList(allow: false),
        ]),
      ),
    );
  }
}

class _DomainList extends StatelessWidget {
  const _DomainList({required this.allow});
  final bool allow;

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final domains = allow ? settings.userAllowlist : settings.userBlocklist;

    Future<void> save(List<String> next) => allow
        ? settings.setUserAllowlist(next)
        : settings.setUserBlocklist(next);

    return Scaffold(
      floatingActionButton: FloatingActionButton(
        onPressed: () async {
          final d = await _prompt(context);
          if (d != null && d.isNotEmpty) {
            await save([...domains, d.toLowerCase().trim()]);
          }
        },
        child: const Icon(Icons.add),
      ),
      body: domains.isEmpty
          ? const Center(child: Text('Aucun domaine'))
          : ListView(
              children: [
                for (final d in domains)
                  ListTile(
                    title: Text(d),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () =>
                          save(domains.where((x) => x != d).toList()),
                    ),
                  ),
              ],
            ),
    );
  }

  Future<String?> _prompt(BuildContext context) {
    final ctrl = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(allow ? 'Autoriser un domaine' : 'Bloquer un domaine'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'exemple.com'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
          FilledButton(
              onPressed: () => Navigator.pop(context, ctrl.text),
              child: const Text('Ajouter')),
        ],
      ),
    );
  }
}
