import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../theme/app_theme.dart';
import 'prefs.dart';

class SettingsState {
  final ThemeMode themeMode;
  final Locale locale;
  final Color seed;

  /// 0 = off. Otherwise item colours rotate every N seconds.
  final int rotateSeconds;
  final double textScale;

  const SettingsState({
    this.themeMode = ThemeMode.system,
    this.locale = const Locale('ar'),
    this.seed = AppTheme.seed,
    this.rotateSeconds = 0,
    this.textScale = 1.0,
  });

  bool get isArabic => locale.languageCode == 'ar';

  SettingsState copyWith({
    ThemeMode? themeMode,
    Locale? locale,
    Color? seed,
    int? rotateSeconds,
    double? textScale,
  }) => SettingsState(
    themeMode: themeMode ?? this.themeMode,
    locale: locale ?? this.locale,
    seed: seed ?? this.seed,
    rotateSeconds: rotateSeconds ?? this.rotateSeconds,
    textScale: textScale ?? this.textScale,
  );
}

class SettingsCubit extends Cubit<SettingsState> {
  SettingsCubit() : super(const SettingsState());

  Future<void> load() async {
    final mode = await Prefs.themeMode();
    final loc = await Prefs.locale();
    final seed = await Prefs.seed();
    final rot = await Prefs.rotateSeconds();
    final scale = await Prefs.textScale();
    emit(SettingsState(
      themeMode: switch (mode) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      },
      locale: Locale(loc == 'en' ? 'en' : 'ar'),
      seed: seed == null ? AppTheme.seed : Color(seed),
      rotateSeconds: rot ?? 0,
      textScale: (scale ?? 1.0).clamp(0.85, 1.4),
    ));
  }

  void setThemeMode(ThemeMode m) {
    emit(state.copyWith(themeMode: m));
    Prefs.setThemeMode(m.name);
  }

  void setLocale(String code) {
    emit(state.copyWith(locale: Locale(code)));
    Prefs.setLocale(code);
  }

  void setSeed(Color c) {
    emit(state.copyWith(seed: c));
    Prefs.setSeed(c.toARGB32());
  }

  void setRotateSeconds(int s) {
    emit(state.copyWith(rotateSeconds: s));
    Prefs.setRotateSeconds(s);
  }

  void setTextScale(double v) {
    final c = v.clamp(0.85, 1.4);
    emit(state.copyWith(textScale: c));
    Prefs.setTextScale(c);
  }
}
