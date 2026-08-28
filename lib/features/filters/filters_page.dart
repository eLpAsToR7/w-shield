import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/services/filter_list_repository.dart';

class FiltersPage extends StatelessWidget {
  const FiltersPage({super.key});

  @override
  Widget build(BuildContext context) {
    final repo = context.watch<FilterListRepository>();
    final df = DateFormat('dd/MM HH:mm');
    final nf = NumberFormat.decimalPattern();
    final cats = repo.byCategory;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Listes de filtres'),
        actions: [
          IconButton(
            tooltip: 'Tout mettre à jour',
            onPressed: repo.busy ? null : repo.refreshAll,
            icon: repo.busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: repo.busy ? null : () => _addDialog(context, repo),
        icon: const Icon(Icons.add),
        label: const Text('Ajouter une liste'),
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            color: Theme.of(context).colorScheme.surfaceContainerHigh,
            child: Text(
              '${nf.format(repo.blockedDomainCount)} domaines bloqués · '
              '${nf.format(repo.cosmeticRuleCount)} règles cosmétiques'
              '${repo.status != null ? "\n${repo.status}" : ""}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 88),
              children: [
                for (final entry in cats.entries) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 18, 16, 4),
                    child: Text(
                      entry.key.toUpperCase(),
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: Theme.of(context).colorScheme.primary,
                            letterSpacing: 1,
                          ),
                    ),
                  ),
                  for (final list in entry.value)
                    _ListRow(list: list, repo: repo, df: df, nf: nf),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _addDialog(BuildContext context, FilterListRepository repo) async {
    final name = TextEditingController();
    final url = TextEditingController();
    final res = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Nouvelle liste'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: name,
              decoration: const InputDecoration(labelText: 'Nom (optionnel)'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: url,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: 'URL de la liste',
                hintText: 'https://…/hosts.txt',
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Formats acceptés : hosts (0.0.0.0 domaine), AdBlock (||domaine^), '
              'un domaine par ligne.',
              style: Theme.of(context).textTheme.labelSmall,
            ),
          ],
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
    if (res != true) return;
    final err = await repo.addCustomList(name.text, url.text);
    if (err != null && context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(err)));
    }
  }
}

class _ListRow extends StatelessWidget {
  const _ListRow({
    required this.list,
    required this.repo,
    required this.df,
    required this.nf,
  });

  final dynamic list; // FilterList
  final FilterListRepository repo;
  final DateFormat df;
  final NumberFormat nf;

  @override
  Widget build(BuildContext context) {
    final tile = SwitchListTile(
      value: list.enabled,
      onChanged: repo.busy ? null : (v) => repo.toggle(list, v),
      title: Text(list.name),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(list.description),
          if (list.ruleCount > 0)
            Text(
              '${nf.format(list.ruleCount)} règles'
              '${list.lastUpdated != null ? " · maj ${df.format(list.lastUpdated!)}" : ""}',
              style: Theme.of(context).textTheme.labelSmall,
            ),
        ],
      ),
      isThreeLine: list.ruleCount > 0,
    );

    if (!list.custom) return tile;

    return Dismissible(
      key: ValueKey(list.id),
      direction: DismissDirection.endToStart,
      background: Container(
        color: Theme.of(context).colorScheme.error,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        child: const Icon(Icons.delete, color: Colors.white),
      ),
      onDismissed: (_) => repo.removeCustomList(list.id),
      child: tile,
    );
  }
}
