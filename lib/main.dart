import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'core/api_client.dart';
import 'core/auth_state.dart';
import 'core/nav.dart';
import 'core/store.dart';
import 'core/theme.dart';
import 'screens/login_screen.dart';
import 'screens/shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = await AppDb.open();
  final api = ApiClient(store);
  final auth = AuthState(api)..restore();
  runApp(MultiProvider(
    providers: [
      Provider<ApiClient>.value(value: api),
      ChangeNotifierProvider<AuthState>.value(value: auth),
    ],
    child: const HospitalApp(),
  ));
}

class HospitalApp extends StatelessWidget {
  const HospitalApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        navigatorKey: navKey,
        title: 'Hospital Manager',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        home: Consumer<AuthState>(builder: (context, auth, _) {
          if (!auth.ready) {
            return const Scaffold(body: Center(child: CircularProgressIndicator()));
          }
          return auth.loggedIn ? const Shell() : const LoginScreen();
        }),
      );
}
