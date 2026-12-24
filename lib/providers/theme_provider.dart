import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/services/storage_service.dart';

/// What the user picked in Settings → Look (D-09). Default: follow the phone.
enum ThemeChoice { system, light, dark }

class ThemeSettings {
  const ThemeSettings({this.choice = ThemeChoice.system, this.pureBlack = false});

  final ThemeChoice choice;

  /// Use the pure black look whenever the app is dark.
  final bool pureBlack;

  ThemeMode get mode => switch (choice) {
    ThemeChoice.system => ThemeMode.system,
    ThemeChoice.light => ThemeMode.light,
    ThemeChoice.dark => ThemeMode.dark,
  };

  ThemeSettings copyWith({ThemeChoice? choice, bool? pureBlack}) =>
      ThemeSettings(choice: choice ?? this.choice, pureBlack: pureBlack ?? this.pureBlack);
}

class ThemeSettingsNotifier extends Notifier<ThemeSettings> {
  @override
  ThemeSettings build() {
    final storage = ref.watch(storageServiceProvider);
    return ThemeSettings(
      choice: ThemeChoice.values.asNameMap()[storage.getString(StorageKey.themeChoice)] ?? ThemeChoice.system,
      pureBlack: storage.getBool(StorageKey.pureBlack) ?? false,
    );
  }

  Future<void> setChoice(ThemeChoice choice) async {
    state = state.copyWith(choice: choice);
    await ref.read(storageServiceProvider).setString(StorageKey.themeChoice, choice.name);
  }

  Future<void> setPureBlack(bool value) async {
    state = state.copyWith(pureBlack: value);
    await ref.read(storageServiceProvider).setBool(StorageKey.pureBlack, value);
  }
}

final themeSettingsProvider = NotifierProvider<ThemeSettingsNotifier, ThemeSettings>(ThemeSettingsNotifier.new);
