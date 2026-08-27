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

    return Scaffold(
      appBar: AppBar(
        title: const Text('Listes de filtres'),
        actions: [
          IconButton(
            onPressed: repo.busy ? null : repo.refreshAll,
            icon: repo.busy
                ? const SizedBox(
                    width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Column(
        children: [
          if (repo.status != null)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(repo.status!, style: Theme.of(context).textTheme.bodySmall),
            ),
          Expanded(
            child: ListView(
              children: [
                for (final list in repo.lists)
                  SwitchListTile(
                    value: list.enabled,
                    onChanged: repo.busy ? null : (v) => repo.toggle(list, v),
                    title: Text(list.name),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(list.description),
                        if (list.ruleCount > 0)
                          Text(
                            '${NumberFormat.decimalPattern().format(list.ruleCount)} règles'
                            '${list.lastUpdated != null ? " · maj ${df.format(list.lastUpdated!)}" : ""}',
                            style: Theme.of(context).textTheme.labelSmall,
                          ),
                      ],
                    ),
                    isThreeLine: list.ruleCount > 0,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
