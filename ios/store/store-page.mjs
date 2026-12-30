#!/usr/bin/env node
// Fills in the App Store page's draft: texts from listing.json, links, and the English
// screenshots (other languages show those). Only a version that has not been submitted, and it
// submits nothing. When screenshots/ changes, it replaces the ones it uploaded before, which it
// knows by their file names. Safe to run again.
// Needs ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY (the .p8 file's contents).
import { readFileSync, readdirSync } from 'node:fs';
import { createHash, createPrivateKey, sign } from 'node:crypto';

const BUNDLE = 'com.zandaulion.palebluedot';
const STORE = new URL('./', import.meta.url);
const VERSION = readFileSync(new URL('../project.yml', import.meta.url), 'utf8')
  .match(/MARKETING_VERSION: "([\d.]+)"/)[1];
// Our file name prefixes, and Apple's names for the 6.9 inch iPhone and the 13 inch iPad.
const SHOTS = { 'iphone69-': 'APP_IPHONE_67', 'ipad13-': 'APP_IPAD_PRO_3GEN_129' };
const SITE = 'https://zandaulion.com/palebluedot';
const listing = JSON.parse(readFileSync(new URL('listing.json', STORE)));
const key = createPrivateKey(process.env.ASC_KEY);

const b64 = (value) => Buffer.from(JSON.stringify(value)).toString('base64url');
function token() {
  const now = Math.floor(Date.now() / 1000);
  const body = `${b64({ alg: 'ES256', kid: process.env.ASC_KEY_ID, typ: 'JWT' })}.${b64({
    iss: process.env.ASC_ISSUER_ID, iat: now, exp: now + 600, aud: 'appstoreconnect-v1',
  })}`;
  return `${body}.${sign('sha256', Buffer.from(body), { key, dsaEncoding: 'ieee-p1363' }).toString('base64url')}`;
}

async function api(method, path, data) {
  const res = await fetch(`https://api.appstoreconnect.apple.com/v1/${path}`, {
    method,
    headers: { Authorization: `Bearer ${token()}`, 'Content-Type': 'application/json' },
    body: data ? JSON.stringify({ data }) : undefined,
    signal: AbortSignal.timeout(60000),
  });
  const answer = res.status === 204 ? {} : await res.json();
  if (!res.ok) {
    throw new Error((answer.errors || []).map((e) => `${e.status} ${e.code}: ${e.detail}`).join('; ') || `HTTP ${res.status}`);
  }
  return answer.data;
}

const problems = [];
const editable = (e) => (e.attributes.appVersionState || e.attributes.state || e.attributes.appStoreState) === 'PREPARE_FOR_SUBMISSION';

const app = (await api('GET', `apps?filter[bundleId]=${BUNDLE}`)).find((a) => a.attributes.bundleId === BUNDLE);
if (!app) throw new Error('no app record');
const version = (await api('GET', `apps/${app.id}/appStoreVersions?filter[platform]=IOS`)).find(editable);
if (!version) throw new Error('no iOS version is being prepared');
const info = (await api('GET', `apps/${app.id}/appInfos`)).find(editable);
if (!info) throw new Error('no editable app information');
if (version.attributes.versionString !== VERSION) {
  console.log(`version ${version.attributes.versionString} becomes ${VERSION}`);
  await api('PATCH', `appStoreVersions/${version.id}`, { type: 'appStoreVersions', id: version.id, attributes: { versionString: VERSION } });
}

/** Creates or updates each language of one kind, then reads all of it back. */
async function fill(type, listPath, parent, attributesOf) {
  const list = async () => new Map((await api('GET', `${listPath}?limit=200`)).map((e) => [e.attributes.locale, e]));
  for (const [locale, text] of Object.entries(listing)) {
    const attributes = attributesOf(text);
    const entry = (await list()).get(locale); // read each time: adding a language to one kind can add it to the other
    try {
      if (entry) await api('PATCH', `${type}/${entry.id}`, { type, id: entry.id, attributes });
      else await api('POST', type, { type, attributes: { locale, ...attributes }, relationships: parent });
    } catch (error) {
      problems.push(`${type} ${locale}: ${error.message}`);
    }
  }
  const saved = await list();
  for (const [locale, text] of Object.entries(listing)) {
    const has = saved.get(locale)?.attributes || {};
    const wrong = Object.entries(attributesOf(text)).filter(([k, v]) => (has[k] || '').trim() !== v.trim()).map(([k]) => k);
    console.log(`${type} ${locale}: ${wrong.length ? `NOT SAVED (${wrong.join(', ')})` : 'ok'}`);
    if (wrong.length) problems.push(`${type} ${locale}: ${wrong.join(', ')} not saved`);
  }
  const others = [...saved.keys()].filter((l) => !listing[l]);
  if (others.length) console.log(`${type}: languages of yours left alone: ${others.join(', ')}`);
  return saved;
}

await fill('appInfoLocalizations', `appInfos/${info.id}/appInfoLocalizations`,
  { appInfo: { data: { type: 'appInfos', id: info.id } } },
  ({ name, subtitle }) => ({ name, subtitle, privacyPolicyUrl: `${SITE}-privacy.html` }));
const pages = await fill('appStoreVersionLocalizations', `appStoreVersions/${version.id}/appStoreVersionLocalizations`,
  { appStoreVersion: { data: { type: 'appStoreVersions', id: version.id } } },
  ({ description, keywords, promotionalText }) => ({
    description, keywords, promotionalText, supportUrl: `${SITE}.html`, marketingUrl: `${SITE}.html`,
  }));

/** Uploads one picture: reserve it, send its bytes, then confirm with its checksum. */
async function upload(set, name) {
  const bytes = readFileSync(new URL(`screenshots/${name}`, STORE));
  const shot = await api('POST', 'appScreenshots', {
    type: 'appScreenshots',
    attributes: { fileName: name, fileSize: bytes.length },
    relationships: { appScreenshotSet: { data: { type: 'appScreenshotSets', id: set.id } } },
  });
  for (const op of shot.attributes.uploadOperations) {
    const res = await fetch(op.url, {
      method: op.method,
      headers: Object.fromEntries(op.requestHeaders.map((h) => [h.name, h.value])),
      body: bytes.subarray(op.offset, op.offset + op.length),
    });
    if (!res.ok) throw new Error(`sending ${name}: HTTP ${res.status}`);
  }
  await api('PATCH', `appScreenshots/${shot.id}`, {
    type: 'appScreenshots', id: shot.id,
    attributes: { uploaded: true, sourceFileChecksum: createHash('md5').update(bytes).digest('hex') },
  });
}

const md5 = (name) => createHash('md5').update(readFileSync(new URL(`screenshots/${name}`, STORE))).digest('hex');
const english = pages.get('en-US');
for (const [prefix, type] of Object.entries(SHOTS)) {
  try {
    const setsPath = `appStoreVersionLocalizations/${english.id}/appScreenshotSets`;
    let set = (await api('GET', setsPath)).find((s) => s.attributes.screenshotDisplayType === type);
    if (!set) {
      set = await api('POST', 'appScreenshotSets', {
        type: 'appScreenshotSets', attributes: { screenshotDisplayType: type },
        relationships: { appStoreVersionLocalization: { data: { type: 'appStoreVersionLocalizations', id: english.id } } },
      });
    }
    const shots = async () => (await api('GET', `appScreenshotSets/${set.id}/appScreenshots?limit=20`))
      .filter((s) => s.attributes.fileName.startsWith(prefix));
    const names = readdirSync(new URL('screenshots/', STORE)).filter((n) => n.startsWith(prefix) && n.endsWith('.png')).sort();
    const before = await shots();
    const same = before.length === names.length && names.every((n, i) =>
      before[i].attributes.fileName === n && before[i].attributes.sourceFileChecksum === md5(n));
    if (!same) {
      for (const s of before) await api('DELETE', `appScreenshots/${s.id}`);
      for (const name of names) await upload(set, name); // one by one: their order is the page's
    }
    let now = [];
    for (let i = 0; i < 30; i++) {
      now = await shots();
      if (now.every((s) => ['COMPLETE', 'FAILED'].includes(s.attributes.assetDeliveryState?.state))) break;
      await new Promise((r) => setTimeout(r, 10000));
    }
    for (const name of names) {
      const state = now.find((s) => s.attributes.fileName === name)?.attributes.assetDeliveryState;
      console.log(`screenshot ${name}: ${state?.state}`);
      if (state?.state !== 'COMPLETE') problems.push(`screenshot ${name}: ${JSON.stringify(state?.errors || state)}`);
    }
  } catch (error) {
    problems.push(`${type}: ${error.message}`);
  }
}

if (problems.length) {
  console.error(`\nPROBLEMS\n${problems.join('\n')}`);
  process.exit(1);
}
console.log(`The draft of ${VERSION} is filled in. Nothing was submitted.`);
