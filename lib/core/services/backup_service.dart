import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Sauvegarde / restauration des réglages sous forme d'un fichier JSON.
///
/// Les configs WireGuard (clés privées) sont **exclues** volontairement.
class BackupService {
  static const _version = 1;

  /// Clés SharedPreferences incluses dans la sauvegarde.
  static const _keys = <String>[
    'upstreamDns',
    'dohUrl',
    'autoStartOnBoot',
    'blockIpv6',
    'blockDnsBypass',
    'updateIntervalHours',
    'userBlocklist',
    'userAllowlist',
    'excludedApps',
    'custom_lists',
    'lists_disabled',
    'lists_enabled',
    'browser_favorites',
    'wg_filter_dns',
  ];

  Future<String> exportJson() async {
    final p = await SharedPreferences.getInstance();
    final data = <String, dynamic>{};
    for (final k in _keys) {
      final v = p.get(k);
      if (v != null) data[k] = v;
    }
    return const JsonEncoder.withIndent('  ').convert({
      'app': 'W-Shield',
      'version': _version,
      'exportedAt': DateTime.now().toIso8601String(),
      'prefs': data,
    });
  }

  /// Écrit la sauvegarde dans un fichier et renvoie son chemin.
  Future<String> exportToFile() async {
    final dir = await getExternalStorageDirectory() ??
        await getApplicationDocumentsDirectory();
    final stamp = DateTime.now()
        .toIso8601String()
        .replaceAll(RegExp(r'[:.]'), '-')
        .substring(0, 19);
    final f = File('${dir.path}/wshield-backup-$stamp.json');
    await f.writeAsString(await exportJson());
    return f.path;
  }

  /// Restaure depuis un JSON. @return null si OK, sinon le message d'erreur.
  Future<String?> importJson(String json) async {
    Map<String, dynamic> root;
    try {
      root = jsonDecode(json) as Map<String, dynamic>;
    } catch (_) {
      return 'JSON illisible';
    }
    if (root['app'] != 'W-Shield') return 'Ce fichier n\'est pas une sauvegarde W-Shield';
    final prefs = root['prefs'];
    if (prefs is! Map) return 'Sauvegarde incomplète';

    final p = await SharedPreferences.getInstance();
    var n = 0;
    for (final entry in prefs.entries) {
      final k = entry.key as String;
      if (!_keys.contains(k)) continue;
      final v = entry.value;
      if (v is bool) {
        await p.setBool(k, v);
      } else if (v is int) {
        await p.setInt(k, v);
      } else if (v is String) {
        await p.setString(k, v);
      } else if (v is List) {
        await p.setStringList(k, v.map((e) => e.toString()).toList());
      } else {
        continue;
      }
      n++;
    }
    return n == 0 ? 'Aucun réglage reconnu dans la sauvegarde' : null;
  }
}
