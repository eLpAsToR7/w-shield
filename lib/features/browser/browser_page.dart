import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/services/filter_list_repository.dart';
import 'browser_store.dart';

const _kHome = 'https://duckduckgo.com/';

/// Navigateur intégré multi-onglets : blocage réseau (listes DNS), masquage
/// cosmétique, anti-bannières cookies, historique et favoris.
class BrowserPage extends StatefulWidget {
  const BrowserPage({super.key});

  @override
  State<BrowserPage> createState() => _BrowserPageState();
}

class _Tab {
  _Tab(this.id, this.controller);
  final int id;
  final WebViewController controller;
  String url = _kHome;
  String title = 'Nouvel onglet';
  bool loading = false;
  double progress = 0;
  int blocked = 0;
}

class _BrowserPageState extends State<BrowserPage> {
  final List<_Tab> _tabs = [];
  int _active = 0;
  int _nextId = 0;
  bool _cosmetic = true;
  String _zapper = '';

  final _urlCtrl = TextEditingController();
  final _urlFocus = FocusNode();

  FilterListRepository get _filters => context.read<FilterListRepository>();
  BrowserStore get _store => context.read<BrowserStore>();
  _Tab get _cur => _tabs[_active];

  @override
  void initState() {
    super.initState();
    rootBundle
        .loadString('assets/browser/cookie_zapper.js')
        .then((v) => _zapper = v);
    _addTab();
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    _urlFocus.dispose();
    super.dispose();
  }

  void _addTab({String? url}) {
    final id = _nextId++;
    final c = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF0A0E1A));
    final tab = _Tab(id, c);
    c.setNavigationDelegate(NavigationDelegate(
      onProgress: (p) => _mutate(id, (t) => t.progress = p / 100),
      onPageStarted: (u) {
        _mutate(id, (t) {
          t.loading = true;
          t.blocked = 0;
          t.url = u;
        });
        if (id == _cur.id) _syncUrlBar(u);
        _inject(c, u);
      },
      onPageFinished: (u) async {
        final title = (await c.getTitle()) ?? Uri.tryParse(u)?.host ?? u;
        _mutate(id, (t) {
          t.loading = false;
          t.title = title;
          t.url = u;
        });
        if (mounted) _store.addVisit(u, title);
        _inject(c, u);
      },
      onNavigationRequest: (req) {
        final host = Uri.tryParse(req.url)?.host ?? '';
        if (host.isNotEmpty && _filters.isHostBlocked(host)) {
          _mutate(id, (t) => t.blocked++);
          return NavigationDecision.prevent;
        }
        return NavigationDecision.navigate;
      },
    ));
    c.loadRequest(Uri.parse(url ?? _kHome));
    setState(() {
      _tabs.add(tab);
      _active = _tabs.length - 1;
    });
    _syncUrlBar(url ?? _kHome);
  }

  void _closeTab(int index) {
    if (_tabs.length == 1) {
      // dernier onglet -> on le recycle sur la page d'accueil
      _tabs[0].controller.loadRequest(Uri.parse(_kHome));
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
    if (i == -1) return;
    setState(() => f(_tabs[i]));
  }

  void _syncUrlBar(String u) {
    _urlCtrl.text = u;
    _urlCtrl.selection = TextSelection.collapsed(offset: u.length);
  }

  Future<void> _inject(WebViewController c, String url) async {
    final host = Uri.tryParse(url)?.host ?? '';
    if (host.isEmpty) return;
    if (_cosmetic) {
      final css = _filters.hidingCssFor(host).replaceAll('`', r'\`');
      if (css.isNotEmpty) {
        await c.runJavaScript('''
          (function(){var id="__wsh_cosmetic";if(document.getElementById(id))return;
          var s=document.createElement("style");s.id=id;s.textContent=`$css`;
          (document.head||document.documentElement).appendChild(s);})();''');
      }
    }
    if (_zapper.isNotEmpty) {
      await c.runJavaScript(_zapper).catchError((_) {});
    }
  }

  void _go([String? raw]) {
    final input = (raw ?? _urlCtrl.text).trim();
    if (input.isEmpty) return;
    final looksUrl = input.startsWith('http') ||
        (input.contains('.') && !input.contains(' '));
    final uri = looksUrl
        ? Uri.parse(input.startsWith('http') ? input : 'https://$input')
        : Uri.parse('https://duckduckgo.com/?q=${Uri.encodeComponent(input)}');
    _cur.controller.loadRequest(uri);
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
              children: [
                for (final t in _tabs) WebViewWidget(controller: t.controller),
              ],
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
                if (await _cur.controller.canGoBack()) _cur.controller.goBack();
              },
            ),
            IconButton(
              icon: const Icon(Icons.arrow_forward),
              onPressed: () async {
                if (await _cur.controller.canGoForward()) {
                  _cur.controller.goForward();
                }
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
                  onPressed: () => _cur.controller.reload()),
            IconButton(icon: const Icon(Icons.add), onPressed: () => _addTab()),
          ],
        ),
      ),
    );
  }

  Widget _menu() => PopupMenuButton<String>(
        onSelected: (v) {
          switch (v) {
            case 'cosmetic':
              setState(() => _cosmetic = !_cosmetic);
              _cur.controller.reload();
            case 'home':
              _cur.controller.loadRequest(Uri.parse(_kHome));
            case 'reload':
              _cur.controller.reload();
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
                      title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(t.url, maxLines: 1, overflow: TextOverflow.ellipsis),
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
