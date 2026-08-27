class FilterList {
  final String id;
  final String name;
  final String description;
  final String url;
  final String category;
  final bool enabledByDefault;
  final bool custom;

  bool enabled;
  int ruleCount;
  DateTime? lastUpdated;

  FilterList({
    required this.id,
    required this.name,
    required this.description,
    required this.url,
    this.category = 'Pubs & traqueurs',
    this.enabledByDefault = false,
    this.custom = false,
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
          category: 'Pubs & traqueurs',
          enabledByDefault: true,
          enabled: true,
        ),
        FilterList(
          id: 'oisd_small',
          name: 'OISD Small',
          description: 'Blocage équilibré, très peu de casse de sites.',
          url: 'https://small.oisd.nl',
          category: 'Pubs & traqueurs',
          enabledByDefault: true,
          enabled: true,
        ),
        FilterList(
          id: 'adguard_dns',
          name: 'AdGuard DNS filter',
          description: 'Pubs et traqueurs spécifiques mobile.',
          url: 'https://filters.adtidy.org/extension/chromium/filters/15.txt',
          category: 'Pubs & traqueurs',
        ),
        FilterList(
          id: 'easyprivacy',
          name: 'EasyPrivacy',
          description: 'Traqueurs et télémétrie (domaines extraits).',
          url: 'https://easylist.to/easylist/easyprivacy.txt',
          category: 'Vie privée',
        ),
        FilterList(
          id: 'urlhaus',
          name: 'URLhaus — Malware',
          description: 'Domaines distribuant des malwares (abuse.ch).',
          url: 'https://urlhaus.abuse.ch/downloads/hostfile/',
          category: 'Sécurité',
        ),
        FilterList(
          id: 'phishing_army',
          name: 'Phishing Army',
          description: 'Domaines d\'hameçonnage / arnaque.',
          url:
              'https://phishing.army/download/phishing_army_blocklist_extended.txt',
          category: 'Sécurité',
        ),
        FilterList(
          id: 'idcac',
          name: 'I Don\'t Care About Cookies',
          description: 'Règles cosmétiques pour bannières / murs à cookies.',
          url: 'https://www.i-dont-care-about-cookies.eu/abp/',
          category: 'Nuisances',
        ),
        FilterList(
          id: 'easylist_fr',
          name: 'EasyList France',
          description: 'Filtres pubs spécifiques aux sites francophones.',
          url: 'https://easylist-downloads.adblockplus.org/liste_fr.txt',
          category: 'Régional',
        ),
      ];

  static const categoriesOrder = [
    'Pubs & traqueurs',
    'Vie privée',
    'Sécurité',
    'Nuisances',
    'Régional',
    'Personnalisées',
  ];

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'url': url,
        'custom': custom,
        'enabled': enabled,
      };

  factory FilterList.fromCustomJson(Map<String, dynamic> j) => FilterList(
        id: j['id'] as String,
        name: j['name'] as String? ?? j['url'] as String,
        description: 'Liste personnalisée',
        url: j['url'] as String,
        category: 'Personnalisées',
        custom: true,
        enabled: j['enabled'] as bool? ?? true,
      );
}
