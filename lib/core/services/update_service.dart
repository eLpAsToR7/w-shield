import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

/// Vérifie les nouvelles versions via les GitHub Releases et télécharge l'APK.
class UpdateService {
  UpdateService({
    this.owner = 'eLpAsToR7',
    this.repo = 'w-shield',
  });

  final String owner;
  final String repo;

  Uri get _latestApi =>
      Uri.parse('https://api.github.com/repos/$owner/$repo/releases/latest');
  Uri get releasesPage =>
      Uri.parse('https://github.com/$owner/$repo/releases');

  /// null si à jour ou erreur ; sinon les infos de la release plus récente.
  Future<AppRelease?> check() async {
    try {
      final info = await PackageInfo.fromPlatform();
      final current = _parseVersion(info.version);

      final res = await http
          .get(_latestApi, headers: {'Accept': 'application/vnd.github+json'})
          .timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) return null;

      final j = jsonDecode(res.body) as Map<String, dynamic>;
      final tag = (j['tag_name'] as String? ?? '').replaceFirst('v', '');
      final latest = _parseVersion(tag);
      if (!_isNewer(latest, current)) return null;

      final assets = (j['assets'] as List? ?? []).cast<Map<String, dynamic>>();
      final apk = assets.firstWhere(
        (a) => (a['name'] as String).contains('arm64') &&
            (a['name'] as String).endsWith('.apk'),
        orElse: () => assets.firstWhere(
          (a) => (a['name'] as String).endsWith('.apk'),
          orElse: () => <String, dynamic>{},
        ),
      );
      if (apk.isEmpty) return null;

      return AppRelease(
        version: tag,
        notes: (j['body'] as String? ?? '').trim(),
        apkUrl: apk['browser_download_url'] as String,
        apkName: apk['name'] as String,
        apkSize: (apk['size'] as num?)?.toInt() ?? 0,
      );
    } catch (e) {
      debugPrint('check update failed: $e');
      return null;
    }
  }

  /// Télécharge l'APK puis ouvre l'installateur système.
  /// [onProgress] : 0..1
  Future<void> downloadAndInstall(
    AppRelease r, {
    void Function(double)? onProgress,
  }) async {
    final dir = await getExternalStorageDirectory() ??
        await getApplicationSupportDirectory();
    final file = File('${dir.path}/${r.apkName}');

    final req = http.Request('GET', Uri.parse(r.apkUrl));
    final resp = await req.send();
    if (resp.statusCode != 200) {
      throw HttpException('${resp.statusCode} sur ${r.apkUrl}');
    }
    final total = resp.contentLength ?? r.apkSize;
    var received = 0;
    final sink = file.openWrite();
    await for (final chunk in resp.stream) {
      sink.add(chunk);
      received += chunk.length;
      if (total > 0) onProgress?.call(received / total);
    }
    await sink.close();

    final result = await OpenFilex.open(file.path,
        type: 'application/vnd.android.package-archive');
    if (result.type != ResultType.done) {
      throw Exception('Ouverture de l\'installateur : ${result.message}');
    }
  }

  static List<int> _parseVersion(String v) {
    final parts = v.split(RegExp(r'[.\-+]'));
    return [
      for (var i = 0; i < 3; i++)
        (i < parts.length ? int.tryParse(parts[i]) : 0) ?? 0
    ];
  }

  static bool _isNewer(List<int> a, List<int> b) {
    for (var i = 0; i < 3; i++) {
      if (a[i] != b[i]) return a[i] > b[i];
    }
    return false;
  }
}

class AppRelease {
  final String version;
  final String notes;
  final String apkUrl;
  final String apkName;
  final int apkSize;
  const AppRelease({
    required this.version,
    required this.notes,
    required this.apkUrl,
    required this.apkName,
    required this.apkSize,
  });

  String get sizeLabel =>
      apkSize > 0 ? '${(apkSize / 1024 / 1024).toStringAsFixed(1)} Mo' : '';
}
