import { X509Certificate } from 'node:crypto'
import { rootCertificates } from 'node:tls'
import test from 'node:test'
import assert from 'node:assert/strict'
import { exportPKCS8, generateKeyPair } from 'jose'
import { appleExpiry, playExpiry } from './subscriptions.mjs'
import { handle } from './index.mjs'

const product = 'frigo_pro_monthly'
const now = Date.parse('2026-02-01T00:00:00Z')
const later = now + 60000
const lineItems = [{ productId: product, expiryTime: new Date(later).toISOString() }]

test('Play retains access during grace and until the end of a cancelled period', () => {
  for (const state of ['ACTIVE', 'CANCELED', 'IN_GRACE_PERIOD']) {
    const data = { lineItems, subscriptionState: 'SUBSCRIPTION_STATE_' + state }
    assert.equal(playExpiry(data, product, now, false), later)
    assert.equal(playExpiry(data, product, later, false), null)
    assert.equal(playExpiry(data, 'frigo_pro_yearly', now, false), null)
    assert.equal(playExpiry({ ...data, testPurchase: {} }, product, now, false), null)
    assert.equal(playExpiry({ ...data, testPurchase: {} }, product, now, true), later)
  }
  for (const state of ['ON_HOLD', 'PAUSED', 'PENDING', 'EXPIRED', 'UNKNOWN']) {
    const data = { lineItems, subscriptionState: 'SUBSCRIPTION_STATE_' + state }
    assert.equal(playExpiry(data, product, now, true), null)
  }
})

const identity = { environment: 'Production', bundleId: 'com.frigo.app' }
const transaction = {
  ...identity, originalTransactionId: '123', productId: product, expiresDate: later,
}
function lookup(tx = {}, status = 1, renewal = {}) {
  const verifier = {
    verifyAndDecodeTransaction: async () => ({ ...transaction, ...tx }),
    verifyAndDecodeRenewalInfo: async () => renewal,
  }
  const lastTransactions = [{ status, originalTransactionId: '123' }]
  return appleExpiry({ ...identity, data: [{ lastTransactions }] },
    '123', verifier, 'Production', now)
}

test('Apple matches the verified subscription group, app, product and environment', async () => {
  assert.equal(await lookup(), later)
  for (const patch of [{ originalTransactionId: '456' }, { environment: 'Sandbox' },
    { productId: 'other' }, { bundleId: 'other' }, { revocationDate: now },
    { expiresDate: now }, { isUpgraded: true }]) {
    assert.equal(await lookup(patch), null)
  }
  for (const status of [2, 3, 5, 99]) assert.equal(await lookup({}, status), null)
})

test('Apple grace uses the matching renewal expiry', async () => {
  const renewal = { gracePeriodExpiresDate: later, originalTransactionId: '123' }
  assert.equal(await lookup({ expiresDate: now }, 4, renewal), later)
  assert.equal(await lookup({}, 4, { ...renewal, originalTransactionId: '456' }), null)
  assert.equal(await lookup({}, 4, { ...renewal, gracePeriodExpiresDate: now }), null)
})

const allowed = { limit: async () => ({ success: true }) }
const env = { INSTALL_LIMIT: allowed, NETWORK_LIMIT: allowed }
const purchase = { store: 'google_play', product, proof: 'test-token_1' }
function request(input) {
  return new Request('https://example.org/v1/subscription', {
    method: 'POST', headers: {
      'Content-Type': 'application/json',
      'X-Frigo-Install': '705656e8-81f4-44d0-8f41-787b11f4f7aa',
    },
    body: JSON.stringify(input),
  })
}

test('the route fails closed before sending unknown or unconfigured requests', async () => {
  let calls = 0
  const send = () => { calls++ }
  for (const patch of [{ product: 'free' }, { store: 'fake' }, { proof: '' },
    { proof: '../test' }, { proof: 'x'.repeat(32769) }]) {
    assert.equal((await handle(request({ ...purchase, ...patch }), env, send)).status, 400)
  }
  for (const store of ['app_store', 'google_play']) {
    assert.equal((await handle(request({ ...purchase, store }), env, send)).status, 503)
  }
  assert.equal(calls, 0)
})

test('Play lookup returns only the entitlement and keeps outages distinct from expiry', async () => {
  const { privateKey } = await generateKeyPair('RS256', { extractable: true })
  const config = { ...env, PLAY_SERVICE_ACCOUNT: JSON.stringify({
    client_email: 'test@example.org', private_key: await exportPKCS8(privateKey),
  }) }
  const expiresAt = Date.now() + 60000
  for (const status of [200, 404, 503]) {
    const calls = []
    const response = await handle(request(purchase), config, async (url, options) => {
      calls.push({ url, options })
      if (calls.length === 1) return Response.json({ access_token: 'temporary' })
      return Response.json({
        subscriptionState: 'SUBSCRIPTION_STATE_ACTIVE',
        lineItems: [{ productId: product, expiryTime: new Date(expiresAt).toISOString() }],
      }, { status })
    })
    assert.equal(calls[0].url, 'https://oauth2.googleapis.com/token')
    assert.ok(calls[1].url.endsWith('/com.frigo.app/purchases/subscriptionsv2/tokens/test-token_1'))
    assert.equal(calls[1].options.headers.Authorization, 'Bearer temporary')
    assert.equal(response.status, status === 503 ? 502 : 200)
    assert.deepEqual(await response.json(), status === 503 ? {} : {
      active: status === 200, expiresAt: status === 200 ? expiresAt : null,
    })
  }
})


test('an unsigned Apple transaction never reaches the store or grants access', async () => {
  const config = {
    ...env, APPLE_ROOTS: new X509Certificate(rootCertificates[0]).raw.toString('base64'),
    STORE_SANDBOX: 'true', APPLE_ISSUER: 'issuer', APPLE_KEY_ID: 'test', APPLE_PRIVATE_KEY: 'test',
  }
  let calls = 0
  const response = await handle(request({ ...purchase, store: 'app_store' }), config, () => { calls++ })
  assert.equal(response.status, 502)
  assert.deepEqual(await response.json(), {})
  assert.equal(calls, 0)
})
