import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'models/block_stats.dart';

enum VpnState { off, connecting, on, error }

/// Pont Dart <-> Android natif (`AdVpnService`).
///
/// - `MethodChannel adsblocker/vpn`     : commandes (start / stop / prepare)
/// - `EventChannel  adsblocker/vpn_events` : flux d'état + statistiques
class VpnController extends ChangeNotifier {
  static const _methods = MethodChannel('adsblocker/vpn');
  static const _events = EventChannel('adsblocker/vpn_events');

  VpnState _state = VpnState.off;
  VpnState get state => _state;

  BlockStats _stats = BlockStats.empty();
  BlockStats get stats => _stats;

  String? lastError;
  StreamSubscription? _sub;

  /// Flux des requêtes DNS observées (pour l'écran Journal).
  final _logs = StreamController<DnsLogEntry>.broadcast();
  Stream<DnsLogEntry> get logStream => _logs.stream;

  /// Tampon des dernières requêtes : l'écran Journal le lit à l'ouverture pour
  /// ne rien perdre pendant qu'on est sur un autre onglet.
  static const _maxBuffer = 500;
  final List<DnsLogEntry> _recentLogs = [];
  List<DnsLogEntry> get recentLogs => List.unmodifiable(_recentLogs.reversed);

  void init() {
    _sub = _events.receiveBroadcastStream().listen(_onEvent, onError: (e) {
      lastError = '$e';
      _state = VpnState.error;
      notifyListeners();
    });
    _refreshState();
  }

  Future<void> _refreshState() async {
    try {
      final running = await _methods.invokeMethod<bool>('isRunning') ?? false;
      _state = running ? VpnState.on : VpnState.off;
      notifyListeners();
    } on PlatformException catch (e) {
      debugPrint('isRunning failed: $e');
    }
  }

  void _onEvent(dynamic event) {
    if (event is! Map) return;
    final map = event.cast<String, dynamic>();
    switch (map['type']) {
      case 'state':
        _state = VpnState.values.firstWhere(
          (s) => s.name == map['value'],
          orElse: () => VpnState.off,
        );
      case 'stats':
        _stats = BlockStats.fromMap(map);
      case 'log':
        final entry = DnsLogEntry(
          (map['domain'] as String?) ?? '?',
          map['blocked'] == true,
          DateTime.now(),
        );
        _recentLogs.add(entry);
        if (_recentLogs.length > _maxBuffer) {
          _recentLogs.removeRange(0, _recentLogs.length - _maxBuffer);
        }
        _logs.add(entry);
        return; // pas de notifyListeners pour chaque requête
      case 'error':
        lastError = map['message'] as String?;
        _state = VpnState.error;
    }
    notifyListeners();
  }

  /// Démarre la protection. Android peut demander le consentement VPN système :
  /// dans ce cas `prepare` renvoie un intent que le natif lance, puis rappelle.
  Future<void> start() async {
    _state = VpnState.connecting;
    notifyListeners();
    try {
      await _methods.invokeMethod('start');
    } on PlatformException catch (e) {
      lastError = e.message;
      _state = VpnState.error;
      notifyListeners();
    }
  }

  Future<void> stop() async {
    try {
      await _methods.invokeMethod('stop');
    } on PlatformException catch (e) {
      lastError = e.message;
      notifyListeners();
    }
  }

  Future<void> toggle() => state == VpnState.on ? stop() : start();

  /// Stats cumulées "à vie" + histogramme des 24 dernières heures (bloqués/heure).
  Future<LifetimeStats> fetchLifetimeStats() async {
    try {
      final m = await _methods.invokeMapMethod<String, dynamic>('getStats');
      if (m == null) return LifetimeStats.empty();
      return LifetimeStats(
        blocked: (m['lifetimeBlocked'] as num?)?.toInt() ?? 0,
        allowed: (m['lifetimeAllowed'] as num?)?.toInt() ?? 0,
        queries: (m['lifetimeQueries'] as num?)?.toInt() ?? 0,
        history: ((m['history24h'] as List?) ?? const [])
            .map((e) => (e as num).toInt())
            .toList(),
      );
    } on PlatformException catch (e) {
      debugPrint('getStats failed: $e');
      return LifetimeStats.empty();
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    _logs.close();
    super.dispose();
  }
}

class DnsLogEntry {
  final String domain;
  final bool blocked;
  final DateTime at;
  DnsLogEntry(this.domain, this.blocked, this.at);
}

class LifetimeStats {
  final int blocked;
  final int allowed;
  final int queries;
  final List<int> history; // 24 valeurs, de la plus ancienne à la plus récente

  const LifetimeStats({
    required this.blocked,
    required this.allowed,
    required this.queries,
    required this.history,
  });

  factory LifetimeStats.empty() =>
      const LifetimeStats(blocked: 0, allowed: 0, queries: 0, history: []);
}
