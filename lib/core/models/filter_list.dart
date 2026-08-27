class FilterList {
  final String id;
  final String name;
  final String description;
  final String url;
  final bool enabledByDefault;

  bool enabled;
  int ruleCount;
  DateTime? lastUpdated;

  FilterList({
    required this.id,
    required this.name,
    required this.description,
    required this.url,
    this.enabledByDefault = false,
    this.enabled = false,
    this.ruleCount = 0,
    this.lastUpdated,
  });

  /// Listes gratuites livrées par défaut.
  static List<FilterList> defaults() => [
        FilterList(
          id: 'stevenblack',
          name: 'StevenBlack — Ads & Malware',
          description: 'Liste hosts de référence : pubs, traqueurs, malware.',
          url:
              'https://raw.githubusercontent.com/StevenBlack/hosts/master/hosts',
          enabledByDefault: true,
          enabled: true,
        ),
        FilterList(
          id: 'oisd_small',
          name: 'OISD Small',
          description: 'Blocage équilibré, très peu de casse de sites.',
          url: 'https://small.oisd.nl',
          enabledByDefault: true,
          enabled: true,
        ),
        FilterList(
          id: 'adguard_dns',
          name: 'AdGuard DNS filter',
          description: 'Pubs et traqueurs spécifiques mobile.',
          url: 'https://filters.adtidy.org/extension/chromium/filters/15.txt',
        ),
        FilterList(
          id: 'easyprivacy',
          name: 'EasyPrivacy',
          description: 'Traqueurs et télémétrie (domaines extraits).',
          url: 'https://easylist.to/easylist/easyprivacy.txt',
        ),
      ];

  Map<String, dynamic> toJson() => {
        'id': id,
        'enabled': enabled,
        'ruleCount': ruleCount,
        'lastUpdated': lastUpdated?.millisecondsSinceEpoch,
      };
}
