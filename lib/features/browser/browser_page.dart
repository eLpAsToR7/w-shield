import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/services/filter_list_repository.dart';

/// Navigateur intégré : blocage réseau (domaines des listes), masquage
/// cosmétique et suppression automatique des bannières cookies.
class BrowserPage extends StatefulWidget {
  const BrowserPage({super.key});

  @override
  State<BrowserPage> createState() => _BrowserPageState();
}

class _BrowserPageState extends State<BrowserPage> {
  static const _homeUrl = 'https://duckduckgo.com/';

  late final WebViewController _c;
  final _urlCtrl = TextEditingController();
  String _cookieZapperJs = '';
  int _pageBlocked = 0;
  bool _loading = false;
  bool _cosmeticEnabled = true;
  double _progress = 0;

  FilterListRepository get _filters =>
      context.read<FilterListRepository>();

  @override
  void initState() {
    super.initState();
    rootBundle
        .loadString('assets/browser/cookie_zapper.js')
        .then((v) => _cookieZapperJs = v);

    _c = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.white)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (p) => setState(() => _progress = p / 100),
          onPageStarted: (url) {
            setState(() {
              _loading = true;
              _pageBlocked = 0;
              _urlCtrl.text = url;
            });
            _injectFilters(url);
          },
          onPageFinished: (url) {
            setState(() => _loading = false);
            _injectFilters(url);
          },
          onNavigationRequest: (req) {
            final host = Uri.tryParse(req.url)?.host ?? '';
            if (host.isNotEmpty && _filters.isHostBlocked(host)) {
              setState(() => _pageBlocked++);
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
        ),
      )
      ..loadRequest(Uri.parse(_homeUrl));
  }

  Future<void> _injectFilters(String url) async {
    final host = Uri.tryParse(url)?.host ?? '';
    if (host.isEmpty) return;

    if (_cosmeticEnabled) {
      final css = _filters.hidingCssFor(host).replaceAll('`', r'\`');
      if (css.isNotEmpty) {
        await _c.runJavaScript('''
          (function(){
            var id="__adsblocker_cosmetic";
            if(document.getElementById(id)) return;
            var s=document.createElement("style");
            s.id=id; s.textContent=`$css`;
            (document.head||document.documentElement).appendChild(s);
          })();
        ''');
      }
    }
    if (_cookieZapperJs.isNotEmpty) {
      await _c.runJavaScript(_cookieZapperJs);
    }
  }

  void _go([String? raw]) {
    var input = (raw ?? _urlCtrl.text).trim();
    if (input.isEmpty) return;
    final looksLikeUrl =
        input.contains('.') && !input.contains(' ') || input.startsWith('http');
    final uri = looksLikeUrl
        ? Uri.parse(input.startsWith('http') ? input : 'https://$input')
        : Uri.parse('https://duckduckgo.com/?q=${Uri.encodeComponent(input)}');
    _c.loadRequest(uri);
    FocusScope.of(context).unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: TextField(
          controller: _urlCtrl,
          keyboardType: TextInputType.url,
          textInputAction: TextInputAction.go,
          onSubmitted: _go,
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: scheme.surfaceContainerHighest,
            hintText: 'Rechercher ou saisir une adresse',
            prefixIcon: const Icon(Icons.search, size: 20),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(24),
              borderSide: BorderSide.none,
            ),
            contentPadding: EdgeInsets.zero,
          ),
        ),
        actions: [
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'cosmetic') {
                setState(() => _cosmeticEnabled = !_cosmeticEnabled);
                _c.reload();
              } else if (v == 'home') {
                _c.loadRequest(Uri.parse(_homeUrl));
              } else if (v == 'reload') {
                _c.reload();
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'cosmetic',
                child: Row(children: [
                  Icon(_cosmeticEnabled
                      ? Icons.check_box
                      : Icons.check_box_outline_blank),
                  const SizedBox(width: 8),
                  const Text('Masquage cosmétique'),
                ]),
              ),
              const PopupMenuItem(value: 'home', child: Text('Page d\'accueil')),
              const PopupMenuItem(value: 'reload', child: Text('Recharger')),
            ],
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(3),
          child: _loading
              ? LinearProgressIndicator(value: _progress, minHeight: 3)
              : const SizedBox(height: 3),
        ),
      ),
      body: WebViewWidget(controller: _c),
      bottomNavigationBar: BottomAppBar(
        height: 52,
        padding: EdgeInsets.zero,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            IconButton(
              icon: const Icon(Icons.arrow_back),
              onPressed: () async {
                if (await _c.canGoBack()) _c.goBack();
              },
            ),
            IconButton(
              icon: const Icon(Icons.arrow_forward),
              onPressed: () async {
                if (await _c.canGoForward()) _c.goForward();
              },
            ),
            Chip(
              avatar: Icon(Icons.block, size: 16, color: scheme.error),
              label: Text('$_pageBlocked'),
              visualDensity: VisualDensity.compact,
            ),
            IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: () => _c.reload(),
            ),
          ],
        ),
      ),
    );
  }
}
