import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/services/settings_service.dart';

/// Sélecteur d'applications réutilisable (exclusion du filtrage / blocage Internet).
class _AppPicker extends StatefulWidget {
  const _AppPicker({
    required this.title,
    required this.hint,
    required this.selected,
    required this.onChanged,
  });

  final String title;
  final String hint;
  final List<String> Function(SettingsService) selected;
  final void Function(SettingsService, List<String>) onChanged;

  @override
  State<_AppPicker> createState() => _AppPickerState();
}

class _AppPickerState extends State<_AppPicker> {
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
    final sel = widget.selected(s).toSet();
    final apps = _apps;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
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
                    child: Text(widget.hint,
                        style: Theme.of(context).textTheme.bodySmall),
                  ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: visible.length,
                      itemBuilder: (_, i) {
                        final a = visible[i];
                        return CheckboxListTile(
                          value: sel.contains(a.package),
                          title: Text(a.label),
                          subtitle: Text(a.package,
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                          secondary: a.system
                              ? const Icon(Icons.android, size: 20)
                              : null,
                          onChanged: (v) {
                            final next = <String>{...sel};
                            v == true ? next.add(a.package) : next.remove(a.package);
                            widget.onChanged(s, next.toList());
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

class ExcludedAppsPage extends StatelessWidget {
  const ExcludedAppsPage({super.key});

  @override
  Widget build(BuildContext context) => _AppPicker(
        title: 'Applications exclues',
        hint: 'Une app cochée n\'est PAS filtrée : son trafic sort sans blocage. '
            'Utile pour les apps cassées par le filtrage (banques, certificate pinning).',
        selected: (s) => s.excludedApps,
        onChanged: (s, v) => s.setExcludedApps(v),
      );
}

class BlockedAppsPage extends StatelessWidget {
  const BlockedAppsPage({super.key});

  @override
  Widget build(BuildContext context) => _AppPicker(
        title: 'Applications sans Internet',
        hint: 'Expérimental. Une app cochée voit toutes ses requêtes DNS mises '
            'en échec → plus d\'accès réseau (nom de domaine). Nécessite la '
            'protection active. Les connexions par IP directe peuvent passer.',
        selected: (s) => s.blockedApps,
        onChanged: (s, v) => s.setBlockedApps(v),
      );
}
