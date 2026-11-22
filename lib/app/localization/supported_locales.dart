/*
 * List of locales (language + country) we have translations for.
 *
 * If there is a file for the tuple (langue, country) in assets/lib/i18n, then this
 * will be used for translation.
 *
 * If there is not, then we'll look for a file for the language only.
 *
 * If there is no file for the language code, we'll fallback to the english file.
 *
 * Example : let's say the locale is fr_CH. We will look for "assets/lib/i18n/fr_CH.po",
 * "assets/lib/i18n/fr.po", and "assets/lib/i18n/en.po", stopping at the first file we
 * find.
 *
 * Translation files are not merged, meaning if some translations are missing in fr_CH.po
 * but are present in fr.po, the missing translations will not be picked up from fr.po,
 * and thus will show up in english.
 */
// Community catalogs below ~4% coverage (cy/gd/oc/tr ship ~60
// msgstrs of ~1600) stay disabled: gettext files are not merged,
// so a sparse .po would render 96% English anyway — worse than a
// consistently English UI. Policy: a locale joins the list when
// its catalog passes the same completeness bar the i18n test
// enforces for maintained locales.
final supportedLocales = [
  'cs_CZ',
  //'cy',
  'de',
  'en',
  'es',
  'fr',
  //'gd',
  'hu',
  'id',
  'it',
  'ka',
  'nl',
  'no',
  //'oc',
  'pt_PT',
  'ru',
  'ja',
  'sv',
  'pt_BR',
];

/// I18N-001: honest support tiers. Measured against quickgui.pot
/// (2026-11): en tracks 100%, es ~99%; every community catalog only
/// carries the legacy base-UI subset (~530 msgids of ~2400) and only
/// ~11–16% of those have a real msgstr — effective coverage ≈3% of
/// the UI, the rest falls back to English. Those locales stay
/// selectable (partial translation beats none) but the picker must
/// not present them as fully supported.
enum LocaleTier { stable, experimental }

/// Locales whose catalogs cover the whole .pot. Everything else in
/// [supportedLocales] is [LocaleTier.experimental].
const stableLocales = {'en', 'es'};

LocaleTier localeTier(String locale) => stableLocales.contains(locale)
    ? LocaleTier.stable
    : LocaleTier.experimental;

/// Language names shown in the settings picker, keyed by
/// [supportedLocales] entry. Each name is the endonym — the language's
/// own name for itself — so users recognise their language regardless
/// of the current UI locale.
const localeNames = <String, String>{
  'cs_CZ': 'Čeština',
  'de': 'Deutsch',
  'en': 'English',
  'es': 'Español',
  'fr': 'Français',
  'hu': 'Magyar',
  'id': 'Bahasa Indonesia',
  'it': 'Italiano',
  'ka': 'ქართული',
  'nl': 'Nederlands',
  'no': 'Norsk',
  'pt_PT': 'Português (Portugal)',
  'pt_BR': 'Português (Brasil)',
  'ru': 'Русский',
  'ja': '日本語',
  'sv': 'Svenska',
};
