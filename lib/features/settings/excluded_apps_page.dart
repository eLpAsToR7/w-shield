import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/services/settings_service.dart';

class ExcludedAppsPage extends StatefulWidget {
  const ExcludedAppsPage({super.key});

  @override
  State<ExcludedAppsPage> createState() => _ExcludedAppsPageState();
}

class _ExcludedAppsPageState extends State<ExcludedAppsPage> {
  List<InstalledApp>? _apps;
  bool _showSystem = false;
  String _query = '';

  @override
  void initState() {
    super.initState();
    context.read<SettingsService>().installedApps().then((v) {
      if (mounted) setState(() => _apps = v);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsService>();
    final excluded = s.excludedApps.toSet();
    final apps = _apps;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Applications exclues'),
        actions: [
          IconButton(
            tooltip: 'Afficher les apps système',
            icon: Icon(_showSystem ? Icons.visibility : Icons.visibility_off),
            onPressed: () => setState(() => _showSystem = !_showSystem),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(56),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: TextField(
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Rechercher une app',
                isDense: true,
                border: OutlineInputBorder(),
              ),
              onChanged: (v) => setState(() => _query = v.toLowerCase()),
            ),
          ),
        ),
      ),
      body: apps == null
          ? const Center(child: CircularProgressIndicator())
          : Builder(builder: (context) {
              final visible = apps
                  .where((a) => _showSystem || !a.system)
                  .where((a) =>
                      _query.isEmpty ||
                      a.label.toLowerCase().contains(_query) ||
                      a.package.toLowerCase().contains(_query))
                  .toList();
              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      'Une app cochée n\'est PAS filtrée : son trafic sort '
                      'sans blocage. Utile pour les apps cassées par le filtrage '
                      '(banques, apps avec certificate pinning).',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: visible.length,
                      itemBuilder: (_, i) {
                        final a = visible[i];
                        return CheckboxListTile(
                          value: excluded.contains(a.package),
                          title: Text(a.label),
                          subtitle: Text(a.package,
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                          secondary: a.system
                              ? const Icon(Icons.android, size: 20)
                              : null,
                          onChanged: (v) {
                            final next = <String>{...excluded};
                            if (v == true) {
                              next.add(a.package);
                            } else {
                              next.remove(a.package);
                            }
                            s.setExcludedApps(next.toList());
                          },
                        );
                      },
                    ),
                  ),
                ],
              );
            }),
    );
  }
}
