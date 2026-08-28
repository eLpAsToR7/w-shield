import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'core/vpn_controller.dart';
import 'core/services/filter_list_repository.dart';
import 'core/services/settings_service.dart';
import 'core/services/wireguard_service.dart';
import 'features/browser/browser_store.dart';
import 'features/dashboard/dashboard_page.dart';
import 'features/browser/browser_page.dart';
import 'features/filters/filters_page.dart';
import 'features/logs/logs_page.dart';
import 'features/settings/settings_page.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final settings = await SettingsService.load();
  final browserStore = await BrowserStore.load();
  final wireguard = await WireGuardService.load();

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: settings),
        ChangeNotifierProvider.value(value: browserStore),
        ChangeNotifierProvider.value(value: wireguard),
        ChangeNotifierProvider(create: (_) => VpnController()..init()),
        ChangeNotifierProvider(create: (_) => FilterListRepository()..init()),
      ],
      child: const WShieldApp(),
    ),
  );
}

class WShieldApp extends StatelessWidget {
  const WShieldApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'W-Shield',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.dark),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: ThemeMode.dark,
      home: const _HomeShell(),
    );
  }
}

class _HomeShell extends StatefulWidget {
  const _HomeShell();

  @override
  State<_HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<_HomeShell> {
  int _index = 0;

  @override
  void initState() {
    super.initState();
    // Le MethodChannel natif n'est prêt qu'après le 1er frame : on (re)pousse
    // tous les réglages une fois l'app affichée.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<SettingsService>().syncAllToNative();
    });
  }

  static const _pages = [
    DashboardPage(),
    BrowserPage(),
    FiltersPage(),
    LogsPage(),
    SettingsPage(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: _pages[_index],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.shield_outlined), selectedIcon: Icon(Icons.shield), label: 'Protection'),
          NavigationDestination(icon: Icon(Icons.public_outlined), selectedIcon: Icon(Icons.public), label: 'Navigateur'),
          NavigationDestination(icon: Icon(Icons.filter_alt_outlined), selectedIcon: Icon(Icons.filter_alt), label: 'Filtres'),
          NavigationDestination(icon: Icon(Icons.receipt_long_outlined), selectedIcon: Icon(Icons.receipt_long), label: 'Journal'),
          NavigationDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings), label: 'Réglages'),
        ],
      ),
    );
  }
}
