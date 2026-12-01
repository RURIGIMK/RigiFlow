import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/design/design.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme.dart';
import '../onboarding/device_role_screen.dart';
import '../onboarding/permission_onboarding_screen.dart';
import '../shell/app_shell.dart';
import '../shell/app_lock.dart';
import 'auth_service.dart';
import 'login_screen.dart';

const _onboardingCompleteKey = 'onboarding_complete';

final authStateProvider = StreamProvider<User?>((ref) => AuthService().authStateChanges);

/// Signed out → login. Signed in → device role → (host) SMS onboarding →
/// the app, behind the optional app lock. Pre-app screens always use the
/// dark brand theme.
class AuthGate extends ConsumerWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authStateProvider);
    final Widget child = auth.when(
      loading: () => const _Splash(key: ValueKey('loading')),
      error: (e, _) => _BrandTheme(
        key: const ValueKey('error'),
        child: Scaffold(body: Center(child: ErrorState(message: '$e'))),
      ),
      data: (user) => user == null
          ? const _BrandTheme(key: ValueKey('login'), child: LoginScreen())
          : const _PostSignInGate(key: ValueKey('post-sign-in')),
    );
    return AnimatedSwitcher(duration: Motion.slow, child: child);
  }
}

class _BrandTheme extends StatelessWidget {
  final Widget child;
  const _BrandTheme({super.key, required this.child});
  @override
  Widget build(BuildContext context) => Theme(data: AppTheme.dark, child: child);
}

class _Splash extends StatelessWidget {
  const _Splash({super.key});
  @override
  Widget build(BuildContext context) => const _BrandTheme(
        child: Scaffold(body: Center(child: CircularProgressIndicator())),
      );
}

class _PostSignInGate extends ConsumerStatefulWidget {
  const _PostSignInGate({super.key});
  @override
  ConsumerState<_PostSignInGate> createState() => _PostSignInGateState();
}

class _PostSignInGateState extends ConsumerState<_PostSignInGate> {
  late bool _onboardingComplete =
      ref.read(sharedPreferencesProvider).getBool(_onboardingCompleteKey) ?? false;

  Future<void> _roleSelected(DeviceRole role) async {
    final prefs = ref.read(sharedPreferencesProvider);
    await ref.read(settingsProvider.notifier).setDeviceRole(role.name);
    // A viewer never touches SMS, so it has nothing further to onboard.
    if (role == DeviceRole.parent) {
      await prefs.setBool(_onboardingCompleteKey, true);
      setState(() => _onboardingComplete = true);
    }
  }

  Future<void> _complete() async {
    await ref.read(sharedPreferencesProvider).setBool(_onboardingCompleteKey, true);
    ref.read(settingsProvider.notifier).markInboxImported();
    if (mounted) setState(() => _onboardingComplete = true);
  }

  @override
  Widget build(BuildContext context) {
    final role = ref.watch(settingsProvider.select((s) => s.deviceRole));
    if (role == null) {
      return _BrandTheme(child: DeviceRoleScreen(onSelected: _roleSelected));
    }
    if (role == DeviceRole.host.name && !_onboardingComplete) {
      return _BrandTheme(child: PermissionOnboardingScreen(onComplete: _complete));
    }
    return const AppLockGate(child: AppShell());
  }
}

/// Clears per-device onboarding so the next sign-in starts fresh.
Future<void> resetOnboarding(SharedPreferences prefs) async {
  await prefs.remove(_onboardingCompleteKey);
  await prefs.remove(AppSettingsNotifier.kDeviceRole);
}
