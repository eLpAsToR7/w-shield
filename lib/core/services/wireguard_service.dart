import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Une configuration WireGuard importée par l'utilisateur (fichier `.conf`).
class WgConfig {
  WgConfig(this.name, this.text);
  final String name;
  final String text;

  Map<String, String> toJson() => {'name': name, 'text': text};
  factory WgConfig.fromJson(Map<String, dynamic> j) =>
      WgConfig(j['name'] as String, j['text'] as String);

  /// Pays / localisation devinés depuis le commentaire `# ...` ou l'endpoint.
  String get label {
    final m = RegExp(r'^#\s*(.+)$', multiLine: true).firstMatch(text);
    if (m != null) return m.group(1)!.trim();
    final ep = RegExp(r'Endpoint\s*=\s*([^\s:]+)').firstMatch(text);
    return ep?.group(1) ?? name;
  }
}

class WgStatus {
  const WgStatus({this.up = false, this.rx = 0, this.tx = 0, this.error});
  final bool up;
  final int rx;
  final int tx;
  final String? error;

  factory WgStatus.fromMap(Map<dynamic, dynamic> m) => WgStatus(
        up: m['up'] == true,
        rx: (m['rx'] as num?)?.toInt() ?? 0,
        tx: (m['tx'] as num?)?.toInt() ?? 0,
        error: m['error'] as String?,
      );
}

/// Mode « VPN pays » : pilote le tunnel WireGuard natif (voir `WgManager.kt`).
class WireGuardService extends ChangeNotifier {
  WireGuardService._(this._prefs);
  final SharedPreferences _prefs;
  static const _channel = MethodChannel('adsblocker/vpn');

  static const _kConfigs = 'wg_configs';
  static const _kActive = 'wg_active';
  static const _kFilterDns = 'wg_filter_dns';

  static Future<WireGuardService> load() async =>
      WireGuardService._(await SharedPreferences.getInstance());

  WgStatus status = const WgStatus();
  Timer? _poll;

  bool get filterDns => _prefs.getBool(_kFilterDns) ?? true;
  set filterDns(bool v) {
    _prefs.setBool(_kFilterDns, v);
    notifyListeners();
  }

  List<WgConfig> get configs {
    final raw = _prefs.getString(_kConfigs);
    if (raw == null) return const [];
    try {
      return (jsonDecode(raw) as List)
          .map((e) => WgConfig.fromJson((e as Map).cast<String, dynamic>()))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  String? get activeName => _prefs.getString(_kActive);

  Future<void> _saveConfigs(List<WgConfig> list) => _prefs.setString(
      _kConfigs, jsonEncode([for (final c in list) c.toJson()]));

  /// Valide puis enregistre une config. @return null si OK, sinon l'erreur.
  Future<String?> addConfig(String name, String text) async {
    final n = name.trim().isEmpty ? 'WireGuard' : name.trim();
    String? err;
    try {
      err = await _channel
          .invokeMethod<String?>('wgValidate', {'text': text});
    } on PlatformException catch (e) {
      err = e.message;
    }
    if (err != null) return err;
    final list = configs.where((c) => c.name != n).toList()
      ..add(WgConfig(n, text));
    await _saveConfigs(list);
    notifyListeners();
    return null;
  }

  Future<void> removeConfig(String name) async {
    if (activeName == name) await disconnect();
    await _saveConfigs(configs.where((c) => c.name != name).toList());
    notifyListeners();
  }

  Future<String?> connect(WgConfig c) async {
    try {
      await _channel.invokeMethod('wgConnect', {
        'text': c.text,
        'filterDns': filterDns,
      });
      await _prefs.setString(_kActive, c.name);
      _startPolling();
      notifyListeners();
      return null;
    } on PlatformException catch (e) {
      return e.message ?? 'Échec de connexion';
    }
  }

  Future<void> disconnect() async {
    try {
      await _channel.invokeMethod('wgDisconnect');
    } on PlatformException catch (_) {}
    await _prefs.remove(_kActive);
    _poll?.cancel();
    status = const WgStatus();
    notifyListeners();
  }

  Future<void> refreshStatus() async {
    try {
      final m = await _channel.invokeMethod<Map<dynamic, dynamic>>('wgStatus');
      if (m != null) {
        status = WgStatus.fromMap(m);
        notifyListeners();
      }
    } on PlatformException catch (_) {}
  }

  void _startPolling() {
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 2), (_) => refreshStatus());
    refreshStatus();
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }
}
