import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'src/auth/auth_screens.dart';
import 'src/core/brand.dart';
import 'src/core/config.dart';
import 'src/core/fcm.dart';
import 'src/core/reminders.dart';
import 'src/core/session.dart';
import 'src/core/widgets.dart';
import 'src/customer/customer_shell.dart';
import 'src/management/management_shell.dart';
import 'src/public/public_shell.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
    if (kReleaseMode) debugPrint('LJMR error: ${details.exceptionAsString()}');
  };
  AppSession.instance.restore();
  BrandStore.instance.refresh();
  // Initializes Firebase Cloud Messaging for instant mobile push notifications.
  PushNotifications.instance.init();
  // Keeps expiry reminders up to date in the background (Android and iOS).
  initBackgroundReminders();
  runApp(const LjmrApp());
}

class LjmrApp extends StatelessWidget {
  const LjmrApp({super.key});

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = ColorScheme.fromSeed(seedColor: kBrand, primary: kBrand, surface: Colors.white);
    return MaterialApp(
      title: 'JMR Transport Services',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        scaffoldBackgroundColor: const Color(0xFFF6F7FB),
        appBarTheme: const AppBarTheme(backgroundColor: Colors.white, surfaceTintColor: Colors.white, elevation: 0, scrolledUnderElevation: 1),
        cardTheme: const CardThemeData(color: Colors.white, surfaceTintColor: Colors.white),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: Color(0xFFD0D5DD)),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: Colors.white,
          indicatorColor: kBrand.withValues(alpha: 0.12),
          labelTextStyle: WidgetStateProperty.resolveWith(
            (Set<WidgetState> s) => TextStyle(
              fontSize: 12,
              fontWeight: s.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
              color: s.contains(WidgetState.selected) ? kBrand : kMuted,
            ),
          ),
          iconTheme: WidgetStateProperty.resolveWith((Set<WidgetState> s) => IconThemeData(color: s.contains(WidgetState.selected) ? kBrand : kMuted)),
        ),
      ),
      home: const RootGate(),
    );
  }
}

/// Chooses what to show from the session and the platform.
/// Web: public site, customer portal, or the admin/staff portal.
/// Android/iOS: public pages and the customer portal only.
class RootGate extends StatelessWidget {
  const RootGate({super.key});

  @override
  Widget build(BuildContext context) {
    final AppSession session = AppSession.instance;
    return ListenableBuilder(
      listenable: session,
      builder: (BuildContext context, Widget? child) {
        if (!session.ready) {
          return Scaffold(
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[const BrandLogo(height: 56), const SizedBox(height: 24), const CircularProgressIndicator()],
              ),
            ),
          );
        }
        final Account? account = session.account;
        if (account == null) {
          // The Android and iOS apps are for customers only: signed out, they open on sign-in / create account.
          // The public pages (home, services, vehicle status, contact) are on the website only.
          return AppConfig.isMobileApp ? const AuthScreen(key: ValueKey<String>('auth')) : const PublicShell(key: ValueKey<String>('public'));
        }
        if (account.isCustomer) return CustomerShell(key: ValueKey<String>('customer-${account.id}'), account: account);
        if (AppConfig.isMobileApp) return const _UseWebPortal();
        return ManagementShell(key: ValueKey<String>('manage-${account.id}'), account: account);
      },
    );
  }
}

/// Safety net: the server already refuses admin/staff sign-in from the mobile apps.
class _UseWebPortal extends StatelessWidget {
  const _UseWebPortal();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Text('Admin and staff use the JMR web portal.', textAlign: TextAlign.center, style: TextStyle(fontSize: 18)),
              const SizedBox(height: 16),
              FilledButton(onPressed: () => AppSession.instance.logout(), child: const Text('Sign out')),
            ],
          ),
        ),
      ),
    );
  }
}
