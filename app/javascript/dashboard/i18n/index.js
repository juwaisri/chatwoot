import en from './locale/en';

const localeLoaders = {
  ar: () => import('./locale/ar'),
  bg: () => import('./locale/bg'),
  ca: () => import('./locale/ca'),
  cs: () => import('./locale/cs'),
  da: () => import('./locale/da'),
  de: () => import('./locale/de'),
  el: () => import('./locale/el'),
  en: () => import('./locale/en'),
  es: () => import('./locale/es'),
  et: () => import('./locale/et'),
  fa: () => import('./locale/fa'),
  fi: () => import('./locale/fi'),
  fr: () => import('./locale/fr'),
  he: () => import('./locale/he'),
  hi: () => import('./locale/hi'),
  hu: () => import('./locale/hu'),
  id: () => import('./locale/id'),
  is: () => import('./locale/is'),
  it: () => import('./locale/it'),
  ja: () => import('./locale/ja'),
  ko: () => import('./locale/ko'),
  lt: () => import('./locale/lt'),
  lv: () => import('./locale/lv'),
  ml: () => import('./locale/ml'),
  nl: () => import('./locale/nl'),
  no: () => import('./locale/no'),
  pl: () => import('./locale/pl'),
  pt: () => import('./locale/pt'),
  pt_BR: () => import('./locale/pt_BR'),
  ro: () => import('./locale/ro'),
  ru: () => import('./locale/ru'),
  sk: () => import('./locale/sk'),
  sl: () => import('./locale/sl'),
  sr: () => import('./locale/sr'),
  sv: () => import('./locale/sv'),
  ta: () => import('./locale/ta'),
  th: () => import('./locale/th'),
  tr: () => import('./locale/tr'),
  uk: () => import('./locale/uk'),
  uz: () => import('./locale/uz'),
  vi: () => import('./locale/vi'),
  zh_CN: () => import('./locale/zh_CN'),
  zh_TW: () => import('./locale/zh_TW'),
};
const supportedLocales = new Set(Object.keys(localeLoaders));

const normalizeLocale = requestedLocale => {
  const normalized = String(requestedLocale || 'en').replace('-', '_');
  if (supportedLocales.has(normalized)) return normalized;

  const language = normalized.split('_')[0];
  return supportedLocales.has(language) ? language : 'en';
};

const updateComposerLocale = (composer, locale) => {
  if (typeof composer.locale === 'object' && 'value' in composer.locale) {
    composer.locale.value = locale;
    return;
  }

  composer.locale = locale;
};

export const setDashboardLocale = async (composer, requestedLocale) => {
  const locale = normalizeLocale(requestedLocale);
  if (!composer.availableLocales.includes(locale)) {
    const localeModule = await localeLoaders[locale]();
    composer.setLocaleMessage(locale, localeModule.default);
  }

  updateComposerLocale(composer, locale);
  return locale;
};

// English remains the fallback and is the only locale required synchronously.
// The selected dashboard locale is loaded before mount by each entrypoint.
export default { en };
