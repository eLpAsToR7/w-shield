import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:provider/provider.dart';

import '../../core/services/filter_list_repository.dart';
import '../../core/url_cleaner.dart';
import 'browser_store.dart';

const _kHome = 'https://duckduckgo.com/';

/// Navigateur intégré multi-onglets. Blocage à trois niveaux :
///  - navigation principale bloquée si le domaine est sur liste (`shouldOverrideUrlLoading`) ;
///  - **sous-ressources** (scripts, images, XHR, pixels…) bloquées via
///    `shouldInterceptRequest` — c'est le vrai apport par rapport au filtrage DNS ;
///  - masquage cosmétique (CSS) + anti-bannières cookies injectés dans la page.
class BrowserPage extends StatefulWidget {
  const BrowserPage({super.key});

  @override
  State<BrowserPage> createState() => _BrowserPageState();
}

class _Tab {
  _Tab(this.id);
  final int id;
  final GlobalKey webViewKey = GlobalKey();
  final InAppWebViewKeepAlive keepAlive = InAppWebViewKeepAlive();
  InAppWebViewController? controller;
  String url = _kHome;
  String title = 'Nouvel onglet';
  bool loading = false;
  double progress = 0;
  int blocked = 0;
  int seen = 0; // sous-ressources vues par l'intercepteur (diagnostic)
  String host = '';
  String _cosmeticFor = '';
}

class _BrowserPageState extends State<BrowserPage> {
  final List<_Tab> _tabs = [];
  int _active = 0;
  int _nextId = 0;
  bool _cosmetic = true;
  bool _stripParams = true;
  String _zapper = '';
  UrlCleaner? _cleaner;

  final _urlCtrl = TextEditingController();
  final _urlFocus = FocusNode();

  static final _blockedResponse = WebResourceResponse(
    contentType: 'text/plain',
    contentEncoding: 'utf-8',
    data: Uint8List(0),
    statusCode: 204,
    reasonPhrase: 'Blocked by W-Shield',
    headers: const {},
  );

  /// Scripts pub/analytics souvent appelés par la page après chargement.
  /// On renvoie un stub inoffensif au lieu d'une réponse vide → pas d'erreur
  /// « gtag is not a function » qui casserait le site.
  static const _stubJs =
      'window.dataLayer=window.dataLayer||[];'
      'function gtag(){dataLayer.push(arguments)}'
      'window.ga=window.ga||function(){(ga.q=ga.q||[]).push(arguments)};ga.l=+new Date;'
      'window.adsbygoogle=window.adsbygoogle||{loaded:true,push:function(){}};'
      'window.fbq=window.fbq||function(){(fbq.queue=fbq.queue||[]).push(arguments)};'
      'fbq.push=fbq;fbq.loaded=true;fbq.version="2.0";fbq.queue=[];window._fbq=window.fbq;';

  static final _stubResponse = WebResourceResponse(
    contentType: 'application/javascript',
    contentEncoding: 'utf-8',
    data: Uint8List.fromList(_stubJs.codeUnits),
    statusCode: 200,
    reasonPhrase: 'Stubbed by W-Shield',
    headers: const {},
  );

  static const _stubPatterns = [
    'google-analytics.com/analytics.js',
    'google-analytics.com/ga.js',
    'googletagmanager.com/gtm.js',
    'googletagmanager.com/gtag/js',
    'googlesyndication.com/pagead/js/adsbygoogle.js',
    'connect.facebook.net/en_us/fbevents.js',
    'connect.facebook.net/signals/config',
  ];

  static bool _needsStub(WebUri url) {
    final s = '${url.host}${url.path}'.toLowerCase();
    return _stubPatterns.any(s.contains);
  }

  FilterListRepository get _filters => context.read<FilterListRepository>();
  BrowserStore get _store => context.read<BrowserStore>();
  _Tab get _cur => _tabs[_active];

  @override
  void initState() {
    super.initState();
    rootBundle
        .loadString('assets/browser/cookie_zapper.js')
        .then((v) => _zapper = v);
    rootBundle.loadString('assets/browser/tracking_params.txt').then(
        (v) => _cleaner = UrlCleaner(const LineSplitter().convert(v)));
    _installServiceWorkerFilter();
    _addTab();
  }

  /// Beaucoup de sites modernes émettent leurs requêtes depuis un Service Worker,
  /// qui court-circuite `shouldInterceptRequest` du WebView. On filtre donc aussi
  /// au niveau du Service Worker (Android).
  Future<void> _installServiceWorkerFilter() async {
    try {
      if (!await WebViewFeature.isFeatureSupported(
          WebViewFeature.SERVICE_WORKER_BASIC_USAGE)) {
        return;
      }
      final sw = ServiceWorkerController.instance();
      await sw.setServiceWorkerClient(ServiceWorkerClient(
        shouldInterceptRequest: (request) async {
          final host = request.url.host;
          if (host.isNotEmpty && _filters.isHostBlocked(host)) {
            if (_tabs.isNotEmpty) {
              _mutate(_cur.id, (t) {
                t.seen++;
                t.blocked++;
              });
            }
            return _needsStub(request.url) ? _stubResponse : _blockedResponse;
          }
          return null;
        },
      ));
    } catch (_) {/* pas de service worker sur cette WebView */}
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    _urlFocus.dispose();
    super.dispose();
  }

  void _addTab({String? url}) {
    final id = _nextId++;
    var target = url ?? _kHome;
    if (_stripParams && url != null) {
      final u = Uri.tryParse(url);
      if (u != null) target = (_cleaner?.clean(u) ?? u).toString();
    }
    setState(() {
      _tabs.add(_Tab(id)..url = target);
      _active = _tabs.length - 1;
    });
    _syncUrlBar(target);
  }

  void _closeTab(int index) {
    if (_tabs.length == 1) {
      _tabs[0].controller?.loadUrl(
            urlRequest: URLRequest(url: WebUri(_kHome)),
          );
      return;
    }
    setState(() {
      _tabs.removeAt(index);
      if (_active >= _tabs.length) _active = _tabs.length - 1;
    });
    _syncUrlBar(_cur.url);
  }

  void _mutate(int id, void Function(_Tab) f) {
    final i = _tabs.indexWhere((t) => t.id == id);
    if (i == -1 || !mounted) return;
    setState(() => f(_tabs[i]));
  }

  void _syncUrlBar(String u) {
    _urlCtrl.text = u;
    _urlCtrl.selection = TextSelection.collapsed(offset: u.length);
  }

  // --- Blocage ------------------------------------------------------------

  /// Sous-ressources : appelée pour CHAQUE requête de la page.
  Future<WebResourceResponse?> _intercept(
    int id,
    WebResourceRequest request,
  ) async {
    if (request.isForMainFrame ?? false) return null; // géré par la navigation
    final host = request.url.host;
    final blocked = host.isNotEmpty && _filters.isHostBlocked(host);
    _mutate(id, (t) {
      t.seen++;
      if (blocked) t.blocked++;
    });
    if (!blocked) return null;
    return _needsStub(request.url) ? _stubResponse : _blockedResponse;
  }

  Future<NavigationActionPolicy> _overrideNav(
    int id,
    NavigationAction action,
  ) async {
    final uri = action.request.url;
    final host = uri?.host ?? '';
    if (host.isNotEmpty && _filters.isHostBlocked(host)) {
      _mutate(id, (t) => t.blocked++);
      return NavigationActionPolicy.CANCEL;
    }
    // Nettoyage des paramètres de pistage sur la navigation principale.
    if (_stripParams &&
        action.isForMainFrame &&
        uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https')) {
      final cleaned = _cleaner?.clean(uri);
      if (cleaned != null) {
        _tabs
            .firstWhere((t) => t.id == id, orElse: () => _cur)
            .controller
            ?.loadUrl(urlRequest: URLRequest(url: WebUri.uri(cleaned)));
        return NavigationActionPolicy.CANCEL;
      }
    }
    return NavigationActionPolicy.ALLOW;
  }

  Future<void> _inject(_Tab tab) async {
    final c = tab.controller;
    if (c == null) return;
    final host = Uri.tryParse(tab.url)?.host ?? '';
    if (host.isEmpty) return;
    if (_cosmetic && tab._cosmeticFor != host) {
      final css = _filters.hidingCssFor(host);
      if (css.isNotEmpty) {
        await c.injectCSSCode(source: css);
        tab._cosmeticFor = host;
      }
    }
    if (_zapper.isNotEmpty) {
      await c.evaluateJavascript(source: _zapper).catchError((_) => null);
    }
  }

  // --- Barre d'adresse --------------------------------------------------

  void _go([String? raw]) {
    final input = (raw ?? _urlCtrl.text).trim();
    if (input.isEmpty) return;
    final looksUrl = input.startsWith('http') ||
        (input.contains('.') && !input.contains(' '));
    var uri = looksUrl
        ? Uri.parse(input.startsWith('http') ? input : 'https://$input')
        : Uri.parse('https://duckduckgo.com/?q=${Uri.encodeComponent(input)}');
    if (_stripParams) uri = _cleaner?.clean(uri) ?? uri;
    _cur.controller?.loadUrl(urlRequest: URLRequest(url: WebUri.uri(uri)));
    _urlFocus.unfocus();
  }

  // --------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    context.watch<BrowserStore>();
    final fav = _tabs.isNotEmpty && _store.isFavorite(_cur.url);

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 8,
        title: TextField(
          controller: _urlCtrl,
          focusNode: _urlFocus,
          keyboardType: TextInputType.url,
          textInputAction: TextInputAction.go,
          onSubmitted: _go,
          onTap: () => _urlCtrl.selection =
              TextSelection(baseOffset: 0, extentOffset: _urlCtrl.text.length),
          style: const TextStyle(fontSize: 14),
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: scheme.surfaceContainerHighest,
            hintText: 'Rechercher ou saisir une adresse',
            prefixIcon: const Icon(Icons.search, size: 18),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(22),
              borderSide: BorderSide.none,
            ),
            contentPadding: const EdgeInsets.symmetric(vertical: 6),
          ),
        ),
        actions: [
          IconButton(
            icon: Icon(fav ? Icons.star : Icons.star_border,
                color: fav ? scheme.primary : null),
            tooltip: 'Favori',
            onPressed: _tabs.isEmpty
                ? null
                : () => _store.toggleFavorite(_cur.url, _cur.title),
          ),
          _menu(),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(3),
          child: (_tabs.isNotEmpty && _cur.loading)
              ? LinearProgressIndicator(value: _cur.progress, minHeight: 3)
              : const SizedBox(height: 3),
        ),
      ),
      body: _tabs.isEmpty
          ? const SizedBox()
          : IndexedStack(
              index: _active,
              children: [for (final t in _tabs) _buildWebView(t)],
            ),
      bottomNavigationBar: BottomAppBar(
        height: 54,
        padding: EdgeInsets.zero,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            IconButton(
              icon: const Icon(Icons.arrow_back),
              onPressed: () async {
                final c = _cur.controller;
                if (c != null && await c.canGoBack()) c.goBack();
              },
            ),
            IconButton(
              icon: const Icon(Icons.arrow_forward),
              onPressed: () async {
                final c = _cur.controller;
                if (c != null && await c.canGoForward()) c.goForward();
              },
            ),
            _TabsButton(count: _tabs.length, onTap: _openTabsSheet),
            if (_tabs.isNotEmpty && _cur.blocked > 0)
              Chip(
                avatar: Icon(Icons.block, size: 15, color: scheme.error),
                label: Text('${_cur.blocked}'),
                visualDensity: VisualDensity.compact,
              )
            else
              IconButton(
                  icon: const Icon(Icons.refresh),
                  onPressed: () => _cur.controller?.reload()),
            IconButton(icon: const Icon(Icons.add), onPressed: () => _addTab()),
          ],
        ),
      ),
    );
  }

  Widget _buildWebView(_Tab t) {
    return InAppWebView(
      key: t.webViewKey,
      keepAlive: t.keepAlive,
      initialUrlRequest: URLRequest(url: WebUri(t.url)),
      initialSettings: InAppWebViewSettings(
        useShouldOverrideUrlLoading: true,
        useShouldInterceptRequest: true,
        javaScriptEnabled: true,
        transparentBackground: true,
        incognito: false,
        thirdPartyCookiesEnabled: false,
        safeBrowsingEnabled: true,
        supportZoom: true,
        mediaPlaybackRequiresUserGesture: true,
      ),
      onWebViewCreated: (c) => t.controller = c,
      shouldOverrideUrlLoading: (c, action) => _overrideNav(t.id, action),
      shouldInterceptRequest: (c, request) => _intercept(t.id, request),
      onProgressChanged: (c, p) => _mutate(t.id, (x) => x.progress = p / 100),
      onLoadStart: (c, uri) {
        final newHost = uri?.host ?? '';
        _mutate(t.id, (x) {
          x.loading = true;
          if (newHost.isNotEmpty && newHost != x.host) {
            // vraie nouvelle page -> on remet les compteurs à zéro
            x.host = newHost;
            x.blocked = 0;
            x.seen = 0;
            x._cosmeticFor = '';
          }
          if (uri != null) x.url = uri.toString();
        });
        if (t.id == _cur.id && uri != null) _syncUrlBar(uri.toString());
      },
      onLoadStop: (c, uri) async {
        final title =
            (await c.getTitle()) ?? uri?.host ?? uri?.toString() ?? '';
        _mutate(t.id, (x) {
          x.loading = false;
          x.title = title.isEmpty ? x.title : title;
          if (uri != null) x.url = uri.toString();
        });
        if (mounted && uri != null) _store.addVisit(uri.toString(), title);
        await _inject(t);
      },
      onTitleChanged: (c, title) =>
          _mutate(t.id, (x) => x.title = title ?? x.title),
      onReceivedError: (c, request, error) {
        if (request.isForMainFrame ?? false) {
          _mutate(t.id, (x) => x.loading = false);
        }
      },
    );
  }

  Widget _menu() => PopupMenuButton<String>(
        onSelected: (v) {
          switch (v) {
            case 'cosmetic':
              setState(() => _cosmetic = !_cosmetic);
              _cur.controller?.reload();
            case 'stripParams':
              setState(() => _stripParams = !_stripParams);
            case 'home':
              _cur.controller
                  ?.loadUrl(urlRequest: URLRequest(url: WebUri(_kHome)));
            case 'reload':
              _cur.controller?.reload();
            case 'history':
              _openLibrary(0);
            case 'favorites':
              _openLibrary(1);
            case 'close':
              _closeTab(_active);
          }
        },
        itemBuilder: (_) => [
          CheckedPopupMenuItem(
            value: 'cosmetic',
            checked: _cosmetic,
            child: const Text('Masquage cosmétique'),
          ),
          CheckedPopupMenuItem(
            value: 'stripParams',
            checked: _stripParams,
            child: const Text('Nettoyer les liens (utm, fbclid…)'),
          ),
          const PopupMenuItem(value: 'history', child: Text('Historique')),
          const PopupMenuItem(value: 'favorites', child: Text('Favoris')),
          const PopupMenuDivider(),
          const PopupMenuItem(value: 'home', child: Text('Page d\'accueil')),
          const PopupMenuItem(value: 'reload', child: Text('Recharger')),
          const PopupMenuItem(value: 'close', child: Text('Fermer l\'onglet')),
        ],
      );

  void _openTabsSheet() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => StatefulBuilder(
        builder: (context, setSheet) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text('Onglets (${_tabs.length})'),
                trailing: TextButton.icon(
                  icon: const Icon(Icons.add),
                  label: const Text('Nouvel onglet'),
                  onPressed: () {
                    Navigator.pop(context);
                    _addTab();
                  },
                ),
              ),
              const Divider(height: 1),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: _tabs.length,
                  itemBuilder: (_, i) {
                    final t = _tabs[i];
                    return ListTile(
                      leading: Icon(i == _active
                          ? Icons.check_circle
                          : Icons.circle_outlined),
                      title: Text(t.title,
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(t.url,
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                      trailing: IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () {
                          _closeTab(i);
                          setSheet(() {});
                          if (_tabs.length <= 1) Navigator.pop(context);
                        },
                      ),
                      onTap: () {
                        setState(() => _active = i);
                        _syncUrlBar(_cur.url);
                        Navigator.pop(context);
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openLibrary(int tab) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => _LibraryPage(
        initialTab: tab,
        onOpen: (url) {
          Navigator.pop(context);
          _addTab(url: url);
        },
      ),
    ));
  }
}

class _TabsButton extends StatelessWidget {
  const _TabsButton({required this.count, required this.onTap});
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkResponse(
      onTap: onTap,
      child: Container(
        width: 28,
        height: 28,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          border: Border.all(color: scheme.onSurfaceVariant, width: 2),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text('$count',
            style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: scheme.onSurfaceVariant)),
      ),
    );
  }
}

class _LibraryPage extends StatelessWidget {
  const _LibraryPage({required this.initialTab, required this.onOpen});
  final int initialTab;
  final void Function(String url) onOpen;

  @override
  Widget build(BuildContext context) {
    final store = context.watch<BrowserStore>();
    return DefaultTabController(
      length: 2,
      initialIndex: initialTab,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Bibliothèque'),
          bottom: const TabBar(tabs: [
            Tab(text: 'Historique'),
            Tab(text: 'Favoris'),
          ]),
        ),
        body: TabBarView(children: [
          _placeList(
            context,
            store.history,
            onOpen,
            trailing: store.history.isEmpty
                ? null
                : TextButton(
                    onPressed: store.clearHistory,
                    child: const Text('Tout effacer')),
            onRemove: null,
          ),
          _placeList(
            context,
            store.favorites,
            onOpen,
            onRemove: store.removeFavorite,
          ),
        ]),
      ),
    );
  }

  Widget _placeList(
    BuildContext context,
    List<BrowsePlace> items,
    void Function(String) onOpen, {
    Widget? trailing,
    void Function(String url)? onRemove,
  }) {
    if (items.isEmpty) {
      return const Center(child: Text('Vide'));
    }
    return Column(
      children: [
        if (trailing != null)
          Align(alignment: Alignment.centerRight, child: trailing),
        Expanded(
          child: ListView.builder(
            itemCount: items.length,
            itemBuilder: (_, i) {
              final p = items[i];
              return ListTile(
                dense: true,
                leading: const Icon(Icons.public, size: 18),
                title:
                    Text(p.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle:
                    Text(p.url, maxLines: 1, overflow: TextOverflow.ellipsis),
                trailing: onRemove == null
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.delete_outline, size: 20),
                        onPressed: () => onRemove(p.url),
                      ),
                onTap: () => onOpen(p.url),
              );
            },
          ),
        ),
      ],
    );
  }
}
