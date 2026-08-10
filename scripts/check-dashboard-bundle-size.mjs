import fs from 'node:fs';
import path from 'node:path';
import zlib from 'node:zlib';

const OUTPUT_ROOT = path.resolve('public/vite');
const MANIFEST_PATH = path.join(OUTPUT_ROOT, '.vite/manifest.json');
const LOGIN_BUDGET = 1_000_000;
const DASHBOARD_BUDGET = 2_500_000;
const SINGLE_CHUNK_BUDGET = 1_000_000;

if (!fs.existsSync(MANIFEST_PATH)) {
  throw new Error('Vite manifest is missing. Build production assets first.');
}

const manifest = JSON.parse(fs.readFileSync(MANIFEST_PATH, 'utf8'));
const gzipSize = file =>
  zlib.gzipSync(fs.readFileSync(path.join(OUTPUT_ROOT, file))).length;

const entryClosure = entryKey => {
  const seenEntries = new Set();
  const seenFiles = new Set();

  const addFile = file => {
    if (file) seenFiles.add(file);
  };
  const visit = key => {
    if (seenEntries.has(key)) return;
    seenEntries.add(key);
    const entry = manifest[key];
    if (!entry) return;

    addFile(entry.file);
    (entry.css || []).forEach(addFile);
    (entry.imports || []).forEach(visit);
  };

  visit(entryKey);
  return {
    files: seenFiles,
    gzip: [...seenFiles].reduce((total, file) => total + gzipSize(file), 0),
  };
};

const login = entryClosure('entrypoints/v3app.js');
const dashboard = entryClosure('entrypoints/dashboard.js');
const loginVoiceFiles = [...login.files].filter(file =>
  /twilio|voice/i.test(file)
);
const localeChunks = Object.entries(manifest)
  .filter(
    ([key, value]) =>
      key.includes('dashboard/i18n/locale/') && value.file?.endsWith('.js')
  )
  .map(([, value]) => value.file)
  .filter(file => !login.files.has(file));
const largestAdditionalLocale = Math.max(0, ...localeChunks.map(gzipSize));
const loginWorstLocale = login.gzip + largestAdditionalLocale;

const jsChunks = [
  ...new Set(
    Object.values(manifest)
      .map(value => value.file)
      .filter(file => file?.endsWith('.js'))
  ),
];
const largestChunk = jsChunks
  .map(file => ({ file, gzip: gzipSize(file) }))
  .sort((a, b) => b.gzip - a.gzip)[0];

const results = {
  login: login.gzip,
  loginWorstLocale,
  largestAdditionalLocale,
  dashboard: dashboard.gzip,
  largestChunk,
  loginVoiceFiles,
};
console.log(JSON.stringify(results, null, 2));

const failures = [];
if (loginWorstLocale > LOGIN_BUDGET) {
  failures.push(
    `login with the largest locale is ${loginWorstLocale} bytes gzip (budget ${LOGIN_BUDGET})`
  );
}
if (dashboard.gzip > DASHBOARD_BUDGET) {
  failures.push(
    `dashboard entry is ${dashboard.gzip} bytes gzip (budget ${DASHBOARD_BUDGET})`
  );
}
if (largestChunk.gzip > SINGLE_CHUNK_BUDGET) {
  failures.push(
    `${largestChunk.file} is ${largestChunk.gzip} bytes gzip (single-chunk budget ${SINGLE_CHUNK_BUDGET})`
  );
}
if (loginVoiceFiles.length) {
  failures.push(
    `login entry unexpectedly includes voice runtime chunks: ${loginVoiceFiles.join(', ')}`
  );
}

if (failures.length) {
  failures.forEach(failure =>
    console.error(`Bundle budget failed: ${failure}`)
  );
  process.exitCode = 1;
}
