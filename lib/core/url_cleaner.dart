/// Retire les paramètres de requête servant uniquement au pistage
/// (utm_*, fbclid, gclid…). Chargé depuis `assets/browser/tracking_params.txt`.
class UrlCleaner {
  UrlCleaner(Iterable<String> params)
      : _exact = params
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty && !e.startsWith('#'))
            .map((e) => e.toLowerCase())
            .toSet();

  final Set<String> _exact;

  /// Familles de préfixes toujours retirées, quel que soit le suffixe.
  static const _prefixes = ['utm_', 'pk_', 'piwik_', 'matomo_', 'hsa_', 'ml_'];

  bool _isTracking(String key) {
    final k = key.toLowerCase();
    if (_exact.contains(k)) return true;
    for (final p in _prefixes) {
      if (k.startsWith(p)) return true;
    }
    return false;
  }

  /// @return l'URI nettoyée si au moins un paramètre a été retiré, sinon null.
  Uri? clean(Uri uri) {
    if (uri.queryParametersAll.isEmpty) return null;
    final kept = <String, List<String>>{};
    var removed = 0;
    uri.queryParametersAll.forEach((key, values) {
      if (_isTracking(key)) {
        removed += 1;
      } else {
        kept[key] = values;
      }
    });
    if (removed == 0) return null;
    return Uri(
      scheme: uri.scheme,
      userInfo: uri.userInfo.isEmpty ? null : uri.userInfo,
      host: uri.host,
      port: uri.hasPort ? uri.port : null,
      path: uri.path,
      queryParameters: kept.isEmpty ? null : kept,
      fragment: uri.hasFragment ? uri.fragment : null,
    );
  }
}
