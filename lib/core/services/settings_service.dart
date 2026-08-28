import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Résolveurs DNS en clair (UDP) proposés dans les réglages.
const kDnsPresets = <String, String>{
  'Cloudflare': '1.1.1.1',
  'Quad9 (anti-malware)': '9.9.9.9',
  'AdGuard DNS (filtré)': '94.140.14.14',
  'Google': '8.8.8.8',
  'FDN (France, no-log)': '80.67.169.12',
};

/// Résolveurs DNS-over-HTTPS (chiffrés). Clé vide = désactivé.
const kDohPresets = <String, String>{
  'Désactivé (DNS en clair)': '',
  'Cloudflare': 'https://cloudflare-dns.com/dns-query',
  'Quad9': 'https://dns.quad9.net/dns-query',
  'AdGuard DNS': 'https://dns.adguard-dns.com/dns-query',
  'Google': 'https://dns.google/dns-query',
  'Mullvad': 'https://doh.mullvad.net/dns-query',
};

class SettingsService extends ChangeNotifier {
  SettingsService._(this._prefs) {
    syncAllToNative();
  }

  final SharedPreferences _prefs;
  static const _channel = MethodChannel('adsblocker/vpn');

  static Future<SettingsService> load() async {
    final prefs = await SharedPreferences.getInstance();
    return SettingsService._(prefs);
  }

  /// Pousse tous les réglages vers le service natif (au démarrage + après un changement).
  Future<void> syncAllToNative() async {
    try {
      await _channel.invokeMethod('setUserRules', {
        'allow': userAllowlist,
        'block': userBlocklist,
      });
      await _channel.invokeMethod('setUpstreamDns', {'dns': upstreamDns});
      await _channel.invokeMethod('setDohUrl', {'url': dohUrl});
      await _channel.invokeMethod('setBlockIpv6', {'value': blockIpv6});
      await _channel.invokeMethod('setBlockDnsBypass', {'value': blockDnsBypass});
      await _channel.invokeMethod('setExcludedApps', {'packages': excludedApps});
      await _channel.invokeMethod('setBlockedApps', {'packages': blockedApps});
    } on PlatformException catch (e) {
      debugPrint('sync réglages -> natif échoué: $e');
    }
  }

  // --- DNS upstream ---
  String get upstreamDns => _prefs.getString('upstreamDns') ?? '1.1.1.1';
  set upstreamDns(String v) {
    _prefs.setString('upstreamDns', v);
    _channel.invokeMethod('setUpstreamDns', {'dns': v}).catchError((_) {});
    notifyListeners();
  }

  // --- DNS chiffré (DoH) ---  '' = désactivé
  String get dohUrl => _prefs.getString('dohUrl') ?? '';
  set dohUrl(String v) {
    _prefs.setString('dohUrl', v);
    _channel.invokeMethod('setDohUrl', {'url': v}).catchError((_) {});
    notifyListeners();
  }

  // --- Démarrage auto au boot ---
  bool get autoStartOnBoot => _prefs.getBool('autoStartOnBoot') ?? false;
  set autoStartOnBoot(bool v) {
    _prefs.setBool('autoStartOnBoot', v);
    notifyListeners();
  }

  // --- Blocage IPv6 ---
  bool get blockIpv6 => _prefs.getBool('blockIpv6') ?? true;
  set blockIpv6(bool v) {
    _prefs.setBool('blockIpv6', v);
    _channel.invokeMethod('setBlockIpv6', {'value': v}).catchError((_) {});
    notifyListeners();
  }

  // --- Anti-contournement DNS (route aussi les endpoints DoH/DoT tiers) ---
  bool get blockDnsBypass => _prefs.getBool('blockDnsBypass') ?? true;
  set blockDnsBypass(bool v) {
    _prefs.setBool('blockDnsBypass', v);
    _channel.invokeMethod('setBlockDnsBypass', {'value': v}).catchError((_) {});
    notifyListeners();
  }

  // --- Fréquence de mise à jour des listes (heures) ---
  int get updateIntervalHours => _prefs.getInt('updateIntervalHours') ?? 24;
  set updateIntervalHours(int v) {
    _prefs.setInt('updateIntervalHours', v);
    notifyListeners();
  }

  // --- Règles domaines ---
  List<String> get userBlocklist => _prefs.getStringList('userBlocklist') ?? [];
  List<String> get userAllowlist => _prefs.getStringList('userAllowlist') ?? [];

  Future<void> setUserBlocklist(List<String> v) async {
    await _prefs.setStringList('userBlocklist', v);
    await syncAllToNative();
    notifyListeners();
  }

  Future<void> setUserAllowlist(List<String> v) async {
    await _prefs.setStringList('userAllowlist', v);
    await syncAllToNative();
    notifyListeners();
  }

  // --- Exclusion par application ---
  List<String> get excludedApps => _prefs.getStringList('excludedApps') ?? [];
  Future<void> setExcludedApps(List<String> v) async {
    await _prefs.setStringList('excludedApps', v);
    await _channel
        .invokeMethod('setExcludedApps', {'packages': v}).catchError((_) {});
    notifyListeners();
  }

  // --- Blocage Internet par application (via sinkhole DNS, expérimental) ---
  List<String> get blockedApps => _prefs.getStringList('blockedApps') ?? [];
  Future<void> setBlockedApps(List<String> v) async {
    await _prefs.setStringList('blockedApps', v);
    await _channel
        .invokeMethod('setBlockedApps', {'packages': v}).catchError((_) {});
    notifyListeners();
  }

  Future<List<InstalledApp>> installedApps() async {
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>('getInstalledApps');
      return (raw ?? [])
          .map((e) => InstalledApp.fromMap((e as Map).cast<String, dynamic>()))
          .toList();
    } on PlatformException catch (e) {
      debugPrint('getInstalledApps échoué: $e');
      return [];
    }
  }
}

class InstalledApp {
  final String package;
  final String label;
  final bool system;

  InstalledApp({required this.package, required this.label, required this.system});

  factory InstalledApp.fromMap(Map<String, dynamic> m) => InstalledApp(
        package: m['package'] as String? ?? '',
        label: m['label'] as String? ?? m['package'] as String? ?? '?',
        system: (m['system'] as String?) == 'true',
      );
}
