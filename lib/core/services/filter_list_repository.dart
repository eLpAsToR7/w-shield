import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/filter_list.dart';

/// Télécharge, parse et compile les listes de filtres.
///
///  - `compiled_hosts.txt`     : un domaine par ligne -> moteur DNS natif.
///  - `compiled_cosmetic.json` : règles de masquage d'éléments -> navigateur intégré.
///
/// Tout le parsing lourd (des dizaines de milliers de lignes) tourne dans un
/// `Isolate` pour ne jamais bloquer l'interface.
class FilterListRepository extends ChangeNotifier {
  static const _channel = MethodChannel('adsblocker/vpn');

  final List<FilterList> lists = FilterList.defaults();
  bool busy = false;
  String? status;
  DateTime? lastRefresh;
  SharedPreferences? _prefs;

  /// Listes groupées par catégorie, dans l'ordre d'affichage.
  Map<String, List<FilterList>> get byCategory {
    final map = <String, List<FilterList>>{};
    for (final l in lists) {
      (map[l.category] ??= []).add(l);
    }
    return {
      for (final c in FilterList.categoriesOrder)
        if (map[c] != null) c: map[c]!,
    };
  }

  Duration refreshInterval = const Duration(hours: 24);
  Timer? _timer;

  // --- État en mémoire pour le navigateur intégré ---
  Set<String> _blockedDomains = {};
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
    _prefs = await SharedPreferences.getInstance();
    _restoreState();
    final dirPath = (await _dir).path;
    final hostsPath = '$dirPath/compiled_hosts.txt';
    final cosmeticPath = '$dirPath/compiled_cosmetic.json';
    final compiled = File(hostsPath);
    final cosmeticSeed =
        await rootBundle.loadString('assets/filters/cosmetic.txt');

    if (!await compiled.exists()) {
      // Amorce hors-ligne : liste de secours embarquée.
      final seed = await rootBundle.loadString('assets/filters/seed_hosts.txt');
      _blockedDomains = await Isolate.run(() {
        final s = const LineSplitter()
            .convert(seed)
            .map(FilterListRepository.parseHostLine)
            .whereType<String>()
            .toSet();
        File(hostsPath).writeAsStringSync(s.join('\n'));
        return s;
      });
      _genericHiding = _seedCosmetic(cosmeticSeed);
      await _pushHosts(hostsPath);
    } else {
      final hasCosmetic = await File(cosmeticPath).exists();
      final res = await Isolate.run(() => _loadCaches(
            hostsPath,
            hasCosmetic ? cosmeticPath : null,
            cosmeticSeed,
          ));
      _blockedDomains = res.blocked;
      _genericHiding = res.generic;
      _specificHiding = res.specific;
      lastRefresh = await compiled.lastModified();
      await _pushHosts(hostsPath);
    }

    final stale = lastRefresh == null ||
        DateTime.now().difference(lastRefresh!) >= refreshInterval;
    if (stale) {
      await refreshAll();
    } else {
      notifyListeners();
    }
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
    _saveState();
    notifyListeners();
    if (value) {
      await refreshAll(); // télécharge si besoin
    } else {
      await compile();
    }
  }

  // --- Persistance de l'état (activé/désactivé + listes perso) ---

  void _restoreState() {
    final p = _prefs;
    if (p == null) return;
    // listes personnalisées
    final raw = p.getString('custom_lists');
    if (raw != null) {
      try {
        for (final e in (jsonDecode(raw) as List)) {
          lists.add(
              FilterList.fromCustomJson((e as Map).cast<String, dynamic>()));
        }
      } catch (_) {}
    }
    // état activé
    final disabled = p.getStringList('lists_disabled')?.toSet() ?? {};
    final enabled = p.getStringList('lists_enabled')?.toSet() ?? {};
    for (final l in lists) {
      if (disabled.contains(l.id)) l.enabled = false;
      if (enabled.contains(l.id)) l.enabled = true;
    }
  }

  void _saveState() {
    final p = _prefs;
    if (p == null) return;
    p.setStringList(
        'lists_disabled', [for (final l in lists) if (!l.enabled) l.id]);
    p.setStringList(
        'lists_enabled', [for (final l in lists) if (l.enabled) l.id]);
    p.setString(
      'custom_lists',
      jsonEncode([for (final l in lists.where((l) => l.custom)) l.toJson()]),
    );
  }

  /// Ajoute une liste personnalisée (URL) et la compile.
  Future<String?> addCustomList(String name, String url) async {
    final u = url.trim();
    if (!u.startsWith('http')) return 'URL invalide (doit commencer par http)';
    if (lists.any((l) => l.url == u)) return 'Cette liste est déjà présente';
    final list = FilterList(
      id: 'custom_${DateTime.now().millisecondsSinceEpoch}',
      name: name.trim().isEmpty ? Uri.parse(u).host : name.trim(),
      description: 'Liste personnalisée',
      url: u,
      category: 'Personnalisées',
      custom: true,
      enabled: true,
    );
    lists.add(list);
    _saveState();
    notifyListeners();
    await refreshAll();
    return null;
  }

  Future<void> removeCustomList(String id) async {
    lists.removeWhere((l) => l.id == id);
    _saveState();
    final dir = await _dir;
    final f = File('${dir.path}/$id.raw');
    if (await f.exists()) await f.delete();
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

  /// Recompile hosts + cosmétique — le gros du travail est fait dans un isolate.
  Future<void> compile() async {
    final dir = await _dir;
    final cosmeticSeed =
        await rootBundle.loadString('assets/filters/cosmetic.txt');
    final enabled = lists.where((l) => l.enabled).toList();
    final input = _CompileInput(
      dirPath: dir.path,
      ids: [for (final l in enabled) l.id],
      urls: [for (final l in enabled) l.url],
      cosmeticSeed: cosmeticSeed,
    );

    final r = await Isolate.run(() => _compileWorker(input));

    _blockedDomains = r.blocked;
    _genericHiding = r.generic;
    _specificHiding = r.specific;
    for (final l in lists) {
      final c = r.ruleCounts[l.id];
      if (c != null) l.ruleCount = c;
    }
    await _pushHosts('${dir.path}/compiled_hosts.txt');
    notifyListeners();
  }

  static List<String> _seedCosmetic(String seed) => const LineSplitter()
      .convert(seed)
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty && !l.startsWith('#'))
      .toList(growable: false);

  // ---------------------------------------------------------------------------
  //  API pour le navigateur intégré
  // ---------------------------------------------------------------------------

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
  //  Parsing (statique, réutilisé côté isolate)
  // ---------------------------------------------------------------------------

  static String? parseHostLine(String raw) {
    var line = raw.trim();
    if (line.isEmpty || line.startsWith('#') || line.startsWith('!')) return null;
    if (line.contains('##') || line.contains('#@#') || line.contains('#?#')) {
      return null;
    }
    if (line.startsWith('||')) {
      // Options AdBlock ($...) : on ignore les règles qui ne sont PAS un blocage
      // global de domaine (sinon on sur-bloque). Ex. `||ads.tld^$domain=site.com`
      // ne doit pas bloquer ads.tld partout.
      final dollar = line.indexOf(r'$');
      if (dollar != -1) {
        final opts = line.substring(dollar + 1).toLowerCase();
        const scoping = [
          'domain=', 'denyallow=', 'app=', 'to=', 'method=', 'header=',
          'csp', 'redirect', 'redirect-rule', 'removeparam', 'replace',
          'cookie', 'permissions', 'urltransform', '~third-party', '~3p',
        ];
        if (scoping.any(opts.contains)) return null;
      }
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

  static void _parseCosmeticLine(
    String raw,
    Set<String> generic,
    Map<String, Set<String>> specific,
  ) {
    final line = raw.trim();
    final idx = line.indexOf('##');
    if (idx == -1 || line.contains('#@#')) return;
    final domainsPart = line.substring(0, idx);
    final selector = line.substring(idx + 2).trim();
    if (selector.isEmpty) return;
    if (selector.startsWith('+js(') || selector.startsWith('^')) return;
    if (RegExp(r':(-abp-|has-text|matches-|min-text-length|watch-attr|upward|xpath)')
        .hasMatch(selector)) {
      return;
    }
    if (selector.length > 200 || selector.contains('{')) return;
    if (domainsPart.isEmpty) {
      generic.add(selector);
    } else {
      for (final d in domainsPart.split(',')) {
        final dom = d.trim().toLowerCase();
        if (dom.isEmpty || dom.startsWith('~')) continue;
        (specific[dom] ??= <String>{}).add(selector);
      }
    }
  }

  static String? _sanitize(String d) {
    final s = d.toLowerCase().replaceAll(RegExp(r'^\*\.'), '');
    if (s.isEmpty || s == 'localhost') return null;
    if (!RegExp(r'^[a-z0-9.\-_]+\.[a-z]{2,}$').hasMatch(s)) return null;
    return s;
  }
}

// ===========================================================================
//  Code exécuté dans un Isolate (fonctions top-level, arguments sendables)
// ===========================================================================

class _CompileInput {
  final String dirPath;
  final List<String> ids;
  final List<String> urls;
  final String cosmeticSeed;
  const _CompileInput({
    required this.dirPath,
    required this.ids,
    required this.urls,
    required this.cosmeticSeed,
  });
}

class _Compiled {
  final Set<String> blocked;
  final List<String> generic;
  final Map<String, List<String>> specific;
  final Map<String, int> ruleCounts;
  const _Compiled(this.blocked, this.generic, this.specific, this.ruleCounts);
}

_Compiled _compileWorker(_CompileInput inp) {
  final domains = <String>{};
  final generic = <String>{};
  final specific = <String, Set<String>>{};
  final counts = <String, int>{};

  generic.addAll(const LineSplitter()
      .convert(inp.cosmeticSeed)
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty && !l.startsWith('#')));

  for (final id in inp.ids) {
    final f = File('${inp.dirPath}/$id.raw');
    if (!f.existsSync()) continue;
    var count = 0;
    for (final line in const LineSplitter().convert(f.readAsStringSync())) {
      final host = FilterListRepository.parseHostLine(line);
      if (host != null) {
        if (domains.add(host)) count++;
        continue;
      }
      FilterListRepository._parseCosmeticLine(line, generic, specific);
    }
    counts[id] = count;
  }

  File('${inp.dirPath}/compiled_hosts.txt').writeAsStringSync(domains.join('\n'));
  File('${inp.dirPath}/sources.txt').writeAsStringSync(inp.urls.join('\n'));

  final genericList = generic.toList(growable: false);
  final specificMap = {
    for (final e in specific.entries) e.key: e.value.toList(growable: false)
  };
  File('${inp.dirPath}/compiled_cosmetic.json').writeAsStringSync(
      jsonEncode({'generic': genericList, 'specific': specificMap}));

  return _Compiled(domains, genericList, specificMap, counts);
}

_Compiled _loadCaches(String hostsPath, String? cosmeticPath, String seed) {
  final blocked = File(hostsPath)
      .readAsLinesSync()
      .where((l) => l.isNotEmpty)
      .toSet();

  var generic = const LineSplitter()
      .convert(seed)
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty && !l.startsWith('#'))
      .toList();
  var specific = <String, List<String>>{};

  if (cosmeticPath != null) {
    try {
      final m = jsonDecode(File(cosmeticPath).readAsStringSync())
          as Map<String, dynamic>;
      generic = (m['generic'] as List).cast<String>();
      specific = (m['specific'] as Map).map(
        (k, v) => MapEntry(k as String, (v as List).cast<String>()),
      );
    } catch (_) {}
  }
  return _Compiled(blocked, generic, specific, const {});
}
