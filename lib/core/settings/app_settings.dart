import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Per-device preferences, persisted in SharedPreferences.
class AppSettings {
  final ThemeMode themeMode;
  final bool hideAmounts;
  final bool appLock;

  /// 'host' reads SMS, 'parent' is a viewer, null before onboarding.
  final String? deviceRole;

  /// On a viewer device, whose data to mirror (null = your own account).
  final String? householdOwnerUid;
  final bool inboxImported;

  const AppSettings({
    this.themeMode = ThemeMode.dark,
    this.hideAmounts = false,
    this.appLock = false,
    this.deviceRole,
    this.householdOwnerUid,
    this.inboxImported = false,
  });

  bool get isHost => deviceRole == 'host';
  bool get isViewer => deviceRole == 'parent';

  AppSettings copyWith({
    ThemeMode? themeMode,
    bool? hideAmounts,
    bool? appLock,
    String? deviceRole,
    String? householdOwnerUid,
    bool clearHouseholdOwner = false,
    bool? inboxImported,
  }) =>
      AppSettings(
        themeMode: themeMode ?? this.themeMode,
        hideAmounts: hideAmounts ?? this.hideAmounts,
        appLock: appLock ?? this.appLock,
        deviceRole: deviceRole ?? this.deviceRole,
        householdOwnerUid: clearHouseholdOwner ? null : (householdOwnerUid ?? this.householdOwnerUid),
        inboxImported: inboxImported ?? this.inboxImported,
      );
}

class AppSettingsNotifier extends StateNotifier<AppSettings> {
  AppSettingsNotifier(this._prefs) : super(_read(_prefs));

  final SharedPreferences _prefs;

  static const _kTheme = 'theme_mode';
  static const _kHide = 'hide_amounts';
  static const _kLock = 'app_lock';
  static const kDeviceRole = 'device_role';
  static const _kOwner = 'household_owner_uid';
  static const _kImported = 'inbox_imported';

  static AppSettings _read(SharedPreferences p) => AppSettings(
        themeMode: ThemeMode.values.firstWhere((m) => m.name == p.getString(_kTheme), orElse: () => ThemeMode.dark),
        hideAmounts: p.getBool(_kHide) ?? false,
        appLock: p.getBool(_kLock) ?? false,
        deviceRole: p.getString(kDeviceRole),
        householdOwnerUid: p.getString(_kOwner),
        inboxImported: p.getBool(_kImported) ?? false,
      );

  void setThemeMode(ThemeMode m) {
    _prefs.setString(_kTheme, m.name);
    state = state.copyWith(themeMode: m);
  }

  void toggleHideAmounts() {
    _prefs.setBool(_kHide, !state.hideAmounts);
    state = state.copyWith(hideAmounts: !state.hideAmounts);
  }

  void setAppLock(bool v) {
    _prefs.setBool(_kLock, v);
    state = state.copyWith(appLock: v);
  }

  Future<void> setDeviceRole(String role) async {
    await _prefs.setString(kDeviceRole, role);
    state = state.copyWith(deviceRole: role);
  }

  Future<void> setHouseholdOwner(String? uid) async {
    if (uid == null) {
      await _prefs.remove(_kOwner);
      state = state.copyWith(clearHouseholdOwner: true);
    } else {
      await _prefs.setString(_kOwner, uid);
      state = state.copyWith(householdOwnerUid: uid);
    }
  }

  void markInboxImported() {
    _prefs.setBool(_kImported, true);
    state = state.copyWith(inboxImported: true);
  }
}

/// Overridden in main() with the loaded instance.
final sharedPreferencesProvider = Provider<SharedPreferences>((ref) => throw UnimplementedError());

final settingsProvider = StateNotifierProvider<AppSettingsNotifier, AppSettings>(
  (ref) => AppSettingsNotifier(ref.watch(sharedPreferencesProvider)),
);

final hideAmountsProvider = Provider<bool>((ref) => ref.watch(settingsProvider.select((s) => s.hideAmounts)));
