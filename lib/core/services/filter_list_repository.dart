import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../models/filter_list.dart';

/// Télécharge, parse et compile les listes de filtres.
///
///  - `compiled_hosts.txt`     : un domaine par ligne -> moteur DNS natif.
///  - `compiled_cosmetic.json` : règles de masquage d'éléments -> navigateur intégré.
///
/// Garde aussi une copie en mémoire (`_blockedDomains`) pour que le navigateur
/// intégré puisse bloquer des requêtes même VPN éteint.
class FilterListRepository extends ChangeNotifier {
  static const _channel = MethodChannel('adsblocker/vpn');

  final List<FilterList> lists = FilterList.defaults();
  bool busy = false;
  String? status;
  DateTime? lastRefresh;

  Duration refreshInterval = const Duration(hours: 24);
  Timer? _timer;

  // --- État en mémoire pour le navigateur intégré ---
  final Set<String> _blockedDomains = {};
  List<String> _genericHiding = const [];
  Map<String, List<String>> _specificHiding = const {};

  int get blockedDomainCount => _blockedDomains.length;
  int get cosmeticRuleCount =>
      _genericHiding.length +
      _specificHiding.values.fold(0, (a, b) => a + b.length);

  Future<Directory> get _dir async {
    final base = await getApplicationSupportDirectory();
    final d = Directory('${base.path}/filters');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  void init() {
    unawaited(_bootstrap());
    _timer = Timer.periodic(const Duration(hours: 1), (_) {
      final due = lastRefresh == null ||
          DateTime.now().difference(lastRefresh!) >= refreshInterval;
      if (due && !busy) unawaited(refreshAll());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    final dir = await _dir;
    final compiled = File('${dir.path}/compiled_hosts.txt');

    if (!await compiled.exists()) {
      final seed = await rootBundle.loadString('assets/filters/seed_hosts.txt');
      final domains = const LineSplitter()
          .convert(seed)
          .map(parseHostLine)
          .whereType<String>()
          .toSet();
      await compiled.writeAsString(domains.join('\n'));
      _blockedDomains
        ..clear()
        ..addAll(domains);
      await _pushHosts(compiled.path);
    } else {
      _blockedDomains
        ..clear()
        ..addAll(const LineSplitter()
            .convert(await compiled.readAsString())
            .where((l) => l.isNotEmpty));
      await _pushHosts(compiled.path);
      lastRefresh = await compiled.lastModified();
    }

    await _loadCosmeticCache();

    final stale = lastRefresh == null ||
        DateTime.now().difference(lastRefresh!) >= refreshInterval;
    if (stale) await refreshAll();
    notifyListeners();
  }

  Future<void> _pushHosts(String path) async {
    try {
      await _channel.invokeMethod('reloadBlocklist', {'path': path});
    } on PlatformException catch (e) {
      debugPrint('reloadBlocklist ignoré (VPN off ?) : $e');
    }
  }

  Future<void> toggle(FilterList list, bool value) async {
    list.enabled = value;
    notifyListeners();
    await compile();
  }

  Future<void> refreshAll() async {
    if (busy) return;
    busy = true;
    notifyListeners();
    try {
      for (final list in lists.where((l) => l.enabled)) {
        status = 'Téléchargement : ${list.name}';
        notifyListeners();
        await _download(list);
      }
      await compile();
      lastRefresh = DateTime.now();
      status = 'À jour';
    } catch (e) {
      status = 'Erreur : $e';
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> _download(FilterList list) async {
    final res =
        await http.get(Uri.parse(list.url)).timeout(const Duration(seconds: 30));
    if (res.statusCode != 200) {
      throw HttpException('${res.statusCode} sur ${list.url}');
    }
    final dir = await _dir;
    await File('${dir.path}/${list.id}.raw').writeAsString(res.body);
    list.lastUpdated = DateTime.now();
  }

  /// Recompile hosts + cosmétique à partir de toutes les listes activées.
  Future<void> compile() async {
    final dir = await _dir;
    final domains = <String>{};
    final generic = <String>{};
    final specific = <String, Set<String>>{};

    // Règles cosmétiques génériques livrées avec l'app.
    generic.addAll(const LineSplitter()
        .convert(await rootBundle.loadString('assets/filters/cosmetic.txt'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty && !l.startsWith('#')));

    for (final list in lists.where((l) => l.enabled)) {
      final file = File('${dir.path}/${list.id}.raw');
      if (!await file.exists()) continue;
      int count = 0;
      await for (final line in file
          .openRead()
          .transform(const SystemEncoding().decoder)
          .transform(const LineSplitter())) {
        final host = parseHostLine(line);
        if (host != null) {
          if (domains.add(host)) count++;
          continue;
        }
        _parseCosmeticLine(line, generic, specific);
      }
      list.ruleCount = count;
    }

    // hosts
    final out = File('${dir.path}/compiled_hosts.txt');
    await out.writeAsString(domains.join('\n'));
    _blockedDomains
      ..clear()
      ..addAll(domains);
    await _pushHosts(out.path);

    // URLs pour le worker de mise à jour en arrière-plan (natif).
    await File('${dir.path}/sources.txt').writeAsString(
      lists.where((l) => l.enabled).map((l) => l.url).join('\n'),
    );

    // cosmétique
    _genericHiding = generic.toList(growable: false);
    _specificHiding = {
      for (final e in specific.entries) e.key: e.value.toList(growable: false)
    };
    await File('${dir.path}/compiled_cosmetic.json').writeAsString(jsonEncode({
      'generic': _genericHiding,
      'specific': _specificHiding,
    }));

    notifyListeners();
  }

  Future<void> _loadCosmeticCache() async {
    final dir = await _dir;
    final f = File('${dir.path}/compiled_cosmetic.json');
    try {
      if (await f.exists()) {
        final m = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        _genericHiding = (m['generic'] as List).cast<String>();
        _specificHiding = (m['specific'] as Map).map(
          (k, v) => MapEntry(k as String, (v as List).cast<String>()),
        );
        return;
      }
    } catch (e) {
      debugPrint('cache cosmétique illisible: $e');
    }
    // fallback : au moins les génériques embarquées
    _genericHiding = const LineSplitter()
        .convert(await rootBundle.loadString('assets/filters/cosmetic.txt'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty && !l.startsWith('#'))
        .toList();
  }

  // ---------------------------------------------------------------------------
  //  API pour le navigateur intégré
  // ---------------------------------------------------------------------------

  /// Vrai si `host` (ou un parent) est dans les listes.
  bool isHostBlocked(String host) {
    var h = host.toLowerCase();
    if (_blockedDomains.contains(h)) return true;
    var i = h.indexOf('.');
    while (i != -1) {
      if (_blockedDomains.contains(h.substring(i + 1))) return true;
      i = h.indexOf('.', i + 1);
    }
    return false;
  }

  /// Feuille de style de masquage à injecter pour `host`.
  String hidingCssFor(String host) {
    final selectors = <String>{..._genericHiding};
    var h = host.toLowerCase();
    _specificHiding[h]?.forEach(selectors.add);
    var i = h.indexOf('.');
    while (i != -1) {
      _specificHiding[h.substring(i + 1)]?.forEach(selectors.add);
      i = h.indexOf('.', i + 1);
    }
    if (selectors.isEmpty) return '';
    return '${selectors.join(',')}{display:none!important}';
  }

  // ---------------------------------------------------------------------------
  //  Parsing
  // ---------------------------------------------------------------------------

  /// Formats hosts (`0.0.0.0 domain`), Adblock réseau (`||domain^`), domaine brut.
  static String? parseHostLine(String raw) {
    var line = raw.trim();
    if (line.isEmpty || line.startsWith('#') || line.startsWith('!')) return null;
    if (line.contains('##') || line.contains('#@#') || line.contains('#?#')) {
      return null; // règle cosmétique, pas réseau
    }

    if (line.startsWith('||')) {
      // On ne garde que les règles "domaine pur" : ||dom^ éventuellement avec options.
      final caret = line.indexOf(RegExp(r'[\^\/\$\*]'));
      final body = line.substring(2, caret == -1 ? line.length : caret);
      return _sanitize(body);
    }

    final parts = line.split(RegExp(r'\s+'));
    if (parts.length >= 2 &&
        (parts[0] == '0.0.0.0' || parts[0] == '127.0.0.1' || parts[0] == '::')) {
      return _sanitize(parts[1]);
    }

    if (!line.contains(' ') && line.contains('.') && !line.contains('/')) {
      return _sanitize(line);
    }
    return null;
  }

  /// Ligne EasyList cosmétique : `##sel` (générique) ou `dom1,dom2##sel`.
  /// On ignore les exceptions (`#@#`), les scriptlets (`##+js(`) et le
  /// procédural (`:has-text`, `:-abp-`, `:matches-`, …).
  static void _parseCosmeticLine(
    String raw,
    Set<String> generic,
    Map<String, Set<String>> specific,
  ) {
    final line = raw.trim();
    final idx = line.indexOf('##');
    if (idx == -1) return;
    if (line.contains('#@#')) return;

    final domainsPart = line.substring(0, idx);
    var selector = line.substring(idx + 2).trim();
    if (selector.isEmpty) return;
    if (selector.startsWith('+js(') || selector.startsWith('^')) return;
    if (RegExp(r':(-abp-|has-text|matches-|min-text-length|watch-attr|upward|xpath)')
        .hasMatch(selector)) {
      return;
    }
    // sélecteur CSS raisonnable seulement
    if (selector.length > 200 || selector.contains('{')) return;

    if (domainsPart.isEmpty) {
      generic.add(selector);
    } else {
      for (final d in domainsPart.split(',')) {
        final dom = d.trim().toLowerCase();
        if (dom.isEmpty || dom.startsWith('~')) continue; // pas les exclusions
        (specific[dom] ??= <String>{}).add(selector);
      }
    }
  }

  static String? _sanitize(String d) {
    d = d.toLowerCase().replaceAll(RegExp(r'^\*\.'), '');
    if (d.isEmpty || d == 'localhost') return null;
    if (!RegExp(r'^[a-z0-9.\-_]+\.[a-z]{2,}$').hasMatch(d)) return null;
    return d;
  }
}
