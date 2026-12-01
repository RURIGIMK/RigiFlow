import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';

import '../../core/design/design.dart';
import '../../core/settings/app_settings.dart';

/// Biometric / device-credential check, isolated for testability.
class AppLockService {
  final LocalAuthentication _auth = LocalAuthentication();

  Future<bool> isAvailable() async {
    try {
      return await _auth.isDeviceSupported();
    } on PlatformException {
      return false;
    }
  }

  Future<bool> authenticate() async {
    try {
      return await _auth.authenticate(
        localizedReason: 'Unlock RigiFlow',
        options: const AuthenticationOptions(stickyAuth: true, biometricOnly: false),
      );
    } on PlatformException {
      return false;
    }
  }
}

/// Covers the app with a lock screen when "App lock" is on: at launch and
/// whenever the app returns after more than 30 seconds in the background.
/// The app's content is also hidden from the recent-apps preview.
class AppLockGate extends ConsumerStatefulWidget {
  final Widget child;
  const AppLockGate({super.key, required this.child});

  @override
  ConsumerState<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends ConsumerState<AppLockGate> with WidgetsBindingObserver {
  static const _grace = Duration(seconds: 30);
  final _service = AppLockService();
  late bool _locked = ref.read(settingsProvider).appLock;
  bool _obscured = false;
  DateTime? _backgroundedAt;
  bool _authenticating = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_locked) WidgetsBinding.instance.addPostFrameCallback((_) => _unlock());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final enabled = ref.read(settingsProvider).appLock;
    if (!enabled) return;
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.hidden) {
      setState(() => _obscured = true);
    }
    if (state == AppLifecycleState.paused) {
      _backgroundedAt ??= DateTime.now();
    }
    if (state == AppLifecycleState.resumed) {
      final away = _backgroundedAt == null ? Duration.zero : DateTime.now().difference(_backgroundedAt!);
      _backgroundedAt = null;
      setState(() {
        _obscured = false;
        if (away > _grace) _locked = true;
      });
      if (_locked) _unlock();
    }
  }

  Future<void> _unlock() async {
    if (_authenticating) return;
    _authenticating = true;
    final ok = await _service.authenticate();
    _authenticating = false;
    if (ok && mounted) setState(() => _locked = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.rf;
    return Stack(
      children: [
        widget.child,
        if (_locked || _obscured)
          Positioned.fill(
            child: Material(
              color: c.background,
              child: SafeArea(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconBadge(Icons.lock_rounded, color: c.brand, size: 72),
                    const Gap(Space.xl),
                    Text('RigiFlow is locked', style: context.text.headlineSmall),
                    const Gap(Space.sm),
                    Text('Use your fingerprint, face or PIN to continue.', style: context.text.bodyMedium),
                    const Gap(Space.xxl),
                    if (_locked)
                      FilledButton.icon(
                        onPressed: _unlock,
                        icon: const Icon(Icons.fingerprint_rounded),
                        label: const Text('Unlock'),
                      ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
