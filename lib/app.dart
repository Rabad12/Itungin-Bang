import 'package:material_ui/material_ui.dart';

import 'logic/db.dart';
import 'logic/gemini.dart';
import 'logic/queue.dart';
import 'screens/home_screen.dart';

/// Yang dipakai bersama semua layar. Memberi tahu pendengarnya saat data berubah.
class Services extends ChangeNotifier {
  Services({required this.store, required this.loadKey, required this.saveKey, required this.read}) {
    queue = EntryQueue(
      store: store,
      getKey: loadKey,
      read: read,
      readPhoto: (_) => throw UnimplementedError(),
      onResult: (id, outcome) {
        changed();
        onResult?.call(id, outcome);
      },
    );
  }

  final Store store;
  final Future<String?> Function() loadKey;
  final Future<void> Function(String? key) saveKey;
  final Reader read;
  late final EntryQueue queue;

  void Function(int entryId, EntryStatus outcome)? onResult;

  void changed() => notifyListeners();

  Future<void> process() async {
    try {
      await queue.process();
    } finally {
      changed();
    }
  }
}

class App extends StatefulWidget {
  const App({super.key, required this.services});

  final Services services;

  @override
  State<App> createState() => _AppState();
}

class _AppState extends State<App> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    widget.services.process();
    _lifecycle = AppLifecycleListener(onResume: widget.services.process);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Itungin Bang',
    debugShowCheckedModeBanner: false,
    locale: const Locale('id'),
    supportedLocales: const [Locale('id')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: _theme(Brightness.light),
    darkTheme: _theme(Brightness.dark),
    home: HomeScreen(services: widget.services),
  );
}

ThemeData _theme(Brightness brightness) => ThemeData(
  colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0B6E4F), brightness: brightness),
  inputDecorationTheme: const InputDecorationThemeData(border: OutlineInputBorder()),
);
