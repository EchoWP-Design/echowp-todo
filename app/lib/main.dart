import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_state.dart';
import 'backend.dart';
import 'screens/home_screen.dart';
import 'screens/setup_screen.dart';
import 'services.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  if (!await ensureFirebase()) {
    runApp(const MissingConfigApp());
    return;
  }
  FirebaseMessaging.onBackgroundMessage(firebaseBackgroundHandler);
  final state = AppState(backend: FirebaseBackend(), device: AndroidDeviceServices(), prefs: prefs);
  runApp(EchoTodoApp(state: state));
  await state.start();
}

class EchoTodoApp extends StatelessWidget {
  final AppState state;
  const EchoTodoApp({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: state),
        ChangeNotifierProvider.value(value: state.focus),
      ],
      child: MaterialApp(
        title: 'EchoWP ToDo',
        debugShowCheckedModeBanner: false,
        theme: echoTheme(),
        locale: const Locale('de'),
        supportedLocales: const [Locale('de')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: const Root(),
      ),
    );
  }
}

class Root extends StatelessWidget {
  const Root({super.key});

  @override
  Widget build(BuildContext context) {
    final st = context.watch<AppState>();
    if (st.loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (!st.joined) return const SetupScreen();
    return const HomeScreen();
  }
}

/// Testversion ohne Firebase-Konfiguration (Secret GOOGLE_SERVICES_JSON fehlte beim Bauen).
class MissingConfigApp extends StatelessWidget {
  const MissingConfigApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: echoTheme(),
      home: const Scaffold(
        body: SafeArea(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.cloud_off, size: 64, color: echoYellow),
                SizedBox(height: 16),
                Text(
                  'Firebase ist nicht eingerichtet',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
                ),
                SizedBox(height: 12),
                Text(
                  'Diese Version wurde ohne Firebase-Zugangsdaten gebaut. '
                  'Bitte das GitHub-Secret GOOGLE_SERVICES_JSON hinterlegen und die App neu bauen lassen '
                  '(siehe Anleitung, Schritt 3).',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: echoMuted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
