import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:gettext_i18n/gettext_i18n.dart';

/// Synchronous gettext localizations for tests. The production
/// localizations delegate resolves its .po assets over the
/// `flutter/assets` platform channel; in `flutter test` that reply only
/// arrives for the first widget tree, so later trees stall forever in
/// [Localizations] and build nothing. The harness preloads `en.po` once
/// in `setUpAll` (outside the fake-async zone) and serves it
/// synchronously on every tree.
class TestLocalizationsDelegate
    extends LocalizationsDelegate<GettextLocalizations> {
  const TestLocalizationsDelegate();

  static const _fallback = 'msgid ""\nmsgstr ""\n"Language: en\\n"\n';
  static final Map<String, String> _po = {_fallbackKey: _fallback};
  static const _fallbackKey = 'en';

  /// Loads the real catalogs the captures exercise; call once from
  /// `setUpAll` in each test file. Locales without a preloaded .po
  /// fall back to English so `context.t` still resolves.
  static Future<void> preload() async {
    for (final code in ['en', 'es']) {
      try {
        _po[code] = await rootBundle.loadString('assets/translations/$code.po');
      } catch (_) {
        // Keep the minimal fallback above — msgids pass through.
      }
    }
  }

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<GettextLocalizations> load(Locale locale) => SynchronousFuture(
    GettextLocalizations.fromPO(_po[locale.languageCode] ?? _po[_fallbackKey]!),
  );

  @override
  bool shouldReload(TestLocalizationsDelegate old) => false;
}

/// MaterialApp with the gettext delegate wired, so widgets using
/// `context.t(...)` can be pumped in tests (English locale by default;
/// pass [locale] for translated-surface captures).
MaterialApp testApp({required Widget home, ThemeData? theme, Locale? locale}) =>
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: theme,
      locale: locale ?? const Locale('en'),
      supportedLocales: const [Locale('en'), Locale('es')],
      localizationsDelegates: const [
        TestLocalizationsDelegate(),
        ...GlobalMaterialLocalizations.delegates,
        GlobalWidgetsLocalizations.delegate,
      ],
      home: home,
    );
