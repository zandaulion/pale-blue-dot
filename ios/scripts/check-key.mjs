#!/usr/bin/env node
// Checks the App Store Connect key, the app record and the Team ID before any Mac time is
// spent. It only reads from Apple, and prints pass or fail, never a value.
// Needs: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY (the .p8 file's contents), TEAM_ID.
import { createPrivateKey, sign } from 'node:crypto';

const BUNDLE = 'com.zandaulion.palebluedot';
const { ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY, TEAM_ID } = process.env;

function fail(what) {
  console.error(`FAIL  ${what}`);
  process.exit(1);
}
const pass = (what) => console.log(`ok    ${what}`);

for (const [name, value] of Object.entries({ ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY, TEAM_ID })) {
  if (!value) fail(`${name} is empty`);
  if (value !== value.trim() && name !== 'ASC_KEY') fail(`${name} has a space or a line break around it`);
}
if (!/^[A-Z0-9]{10}$/.test(ASC_KEY_ID)) fail('ASC_KEY_ID is not 10 capital letters and digits');
if (!/^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(ASC_ISSUER_ID)) fail('ASC_ISSUER_ID does not look like an Issuer ID');
if (!/^[A-Z0-9]{10}$/.test(TEAM_ID)) fail('APPLE_TEAM_ID is not 10 capital letters and digits');

let key;
try {
  key = createPrivateKey(ASC_KEY);
} catch {
  fail('ASC_KEY is not a whole .p8 file (it includes the BEGIN and END lines)');
}
if (key.asymmetricKeyDetails?.namedCurve !== 'prime256v1') fail('ASC_KEY is not an App Store Connect key');
pass('all four values have the right shape');

const b64 = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
const now = Math.floor(Date.now() / 1000);
const body = `${b64({ alg: 'ES256', kid: ASC_KEY_ID, typ: 'JWT' })}.${b64({
  iss: ASC_ISSUER_ID, iat: now - 30, exp: now + 600, aud: 'appstoreconnect-v1',
})}`;
const token = `${body}.${sign('sha256', Buffer.from(body), { key, dsaEncoding: 'ieee-p1363' }).toString('base64url')}`;

async function get(path) {
  const res = await fetch(`https://api.appstoreconnect.apple.com/v1/${path}`, {
    headers: { Authorization: `Bearer ${token}` },
    signal: AbortSignal.timeout(30000),
  });
  if (res.status === 401) fail('Apple refused the key: ASC_KEY, ASC_KEY_ID and ASC_ISSUER_ID do not belong together, or the key was revoked');
  if (res.status === 403) fail('Apple accepted the key but it may not read this: check its role, and any agreement waiting in App Store Connect');
  if (!res.ok) fail(`Apple answered ${res.status}`);
  return (await res.json()).data;
}

const app = (await get(`apps?filter[bundleId]=${BUNDLE}`)).find((a) => a.attributes.bundleId === BUNDLE);
pass('Apple accepts the key');
if (!app) fail(`no app with the bundle ID ${BUNDLE} in App Store Connect`);
pass('the app record exists');

const id = (await get(`bundleIds?filter[identifier]=${BUNDLE}&limit=200`)).find((b) => b.attributes.identifier === BUNDLE);
if (!id) fail(`the bundle ID ${BUNDLE} is not registered`);
if (id.attributes.seedId !== TEAM_ID) fail('APPLE_TEAM_ID is not the team that owns the bundle ID');
pass('the Team ID owns the bundle ID');
