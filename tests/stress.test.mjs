import { test } from 'node:test'
import assert from 'node:assert/strict'
import { load } from './arkts.mjs'

const http = { RequestMethod: { GET: 'GET', POST: 'POST' }, HttpDataType: { STRING: 1 } }
globalThis.mocks = { http, deviceInfo: { sdkApiVersion: 26 }, util: { Base64Helper: class {}, TextEncoder },
  url: { URL: { parseURL: value => new URL(value) } } }
Object.assign(globalThis, { Scroller: class {}, ScrollAlign: { START: 'start' }, Edge: { Bottom: 'bottom' } })
const { splitBlocks, textRuns } = await load('MessageText')
const { ChatTimeline } = await load('ChatTimeline')
const { RelayClient, RelayError } = await load('Relay')
const { connectRequest } = await load('ConnectHttp')

test('streaming fences preserve CRLF indentation, shorter fences, CJK and emoji', () => {
  const body = '  你好 こんにちは 안녕하세요 👩🏽‍💻\n```\n**保留**\n````ts'
  const partial = '```` js\n' + body
  const expected = [{ code: true, language: 'js', text: body }]
  assert.deepEqual(splitBlocks(partial.replaceAll('\n', '\r\n')), expected)
  assert.deepEqual(splitBlocks(partial + '\n`````'), expected)
})

test('100 KiB single-line fenced code stays opaque and copyable with or without a closer', () => {
  const line = '`**a**` '.repeat(12800)
  assert.equal(Buffer.byteLength(line), 100 * 1024)
  for (const end of ['', '\n```']) {
    const blocks = splitBlocks('```txt\n' + line + end)
    assert.equal(blocks.length, 1)
    assert.ok(blocks[0].code && blocks[0].text === line)
  }
})

test('empty and whitespace-only messages and unfinished blank fences emit no blocks', () => {
  for (const input of ['', ' \t\r\n　', '```js', '```\n  \n```']) assert.deepEqual(splitBlocks(input), [])
  assert.deepEqual(textRuns(''), [])
})

test('inline code matches equal backtick runs and keeps inner markup opaque', () => {
  const runs = textRuns('看 **``a`中`**b**👨‍💻``** 结束')
  assert.deepEqual(runs.map(r => [r.text, r.code, r.bold]), [
    ['看 ', false, false], ['a`中`**b**👨‍💻', true, true], [' 结束', false, false]
  ])
})

test('partial inline markers remain literal without swallowing later complete spans', () => {
  for (const literal of ['``a`', '`a``', '`'.repeat(102400), '中文``👋']) {
    const runs = textRuns(literal)
    assert.ok(runs.length === 1 && !runs[0].code && runs[0].text === literal)
  }
  assert.deepEqual(textRuns('``open `ok`').map(r => [r.text, r.code]), [['``open ', false], ['ok', true]])
})

const row = i => ({ id: String(i), role: 'assistant', createdAt: '2026-01-01T00:00:00Z',
  text: i % 100 === 0 ? '中🙂 Match' : 'other' })
function history(t, count = 10000) {
  t.mock.timers.enable({ apis: ['setTimeout'] })
  const timeline = new ChatTimeline(() => 'chat', () => true, () => true)
  const jumps = []
  timeline.chatMounted = timeline.searchOpen = true
  timeline.scroll = { scrollEdge: () => assert.fail('unexpected follow'),
    scrollToIndex: index => jumps.push(timeline.messages[index - Number(timeline.hasEarlier)]?.id) }
  const rows = Array.from({ length: count }, (_, i) => row(i))
  timeline.update(rows, 0, 0, false)
  return { timeline, rows, jumps }
}

test('10,000-row search wraps, reveals the oldest row and retains it across live appends', t => {
  const { timeline, rows, jumps } = history(t)
  timeline.searchMessages(' 中🙂 MATCH ')
  assert.deepEqual(timeline.selection, { id: '9900', position: 1, count: 100 })
  timeline.showMatch(-1)
  assert.equal(timeline.hasEarlier, false)
  timeline.update([...rows, row(10000), row(10001)], 0, 0, false)
  assert.deepEqual(timeline.selection, { id: '0', position: 101, count: 101 })
  t.mock.timers.tick(100)
  assert.deepEqual(jumps, ['0'])
  timeline.showMatch(101)
  t.mock.timers.tick(100)
  assert.deepEqual(jumps, ['0', '10000'])
})

test('removing a pending search hit retargets the jump and removing all hits cancels it', t => {
  const { timeline, rows, jumps } = history(t)
  timeline.searchMessages('match')
  timeline.update(rows.filter(r => r.id !== '9900'), 0, 0, false)
  t.mock.timers.tick(100)
  assert.deepEqual(jumps, ['9800'])
  timeline.showMatch(1)
  timeline.update(rows.filter(r => r.text === 'other'), 0, 0, true)
  t.mock.timers.tick(100)
  assert.deepEqual(timeline.selection, { id: '', count: 0, position: 0 })
  assert.deepEqual(jumps, ['9800'])
})

test('rapid earlier-page expansion reaches the start once, preserving order and row keys', t => {
  const { timeline, rows, jumps } = history(t)
  const tail = timeline.messages.at(-1)
  for (let page = 2; page <= 125; page++) {
    timeline.loadEarlier()
    assert.equal(timeline.messages.length, page * 80)
  }
  const complete = timeline.messages
  for (let i = 0; i < 10; i++) timeline.loadEarlier()
  assert.ok(timeline.messages === complete)
  assert.equal(timeline.messages.at(-1), tail)
  assert.deepEqual(timeline.messages.map(r => r.id), rows.map(r => r.id))
  assert.equal(timeline.hasEarlier, false)
  t.mock.timers.tick(100)
  assert.deepEqual(jumps, [])
})

test('a truncated snapshot still exposes a full page when the first visible row survives', t => {
  const { timeline, rows } = history(t, 160)
  timeline.pauseFollowing()
  timeline.update(rows.slice(0, 81), 0, 0, false)
  assert.equal(timeline.messages.length, 80)
  assert.equal(timeline.messages[0].id, '1')
})

const origin = 'https://relay.test'
const signer = { thumbprint: async () => 'key', createProof: async () => 'proof' }
const grant = { token_type: 'DPoP', expires_in: 60, scope: 'environment:connect', access_token: 'fixture',
  issued_token_type: 'urn:ietf:params:oauth:token-type:access_token' }
const rejected = { _tag: 'RelayAuthInvalidError', code: 'auth_invalid', reason: 'invalid_bearer' }
const endpoint = { httpBaseUrl: 'https://host.test', wsBaseUrl: 'wss://host.test/ws', providerKind: 'manual' }
const record = { environmentId: 'env', label: 'Lab', linkedAt: '2026', endpoint }
const link = { environmentId: 'env', endpoint, credential: 'fixture', expiresAt: '2099-01-01' }

// A finite script makes an extra retry fail immediately. Retain paths only.
function relayScript(...responses) {
  const calls = []
  http.createHttp = () => ({ destroy() {}, async request(url) {
    calls.push(new URL(url).pathname)
    const [responseCode, body] = responses.shift()
    return { responseCode, result: typeof body === 'string' ? body : JSON.stringify(body) }
  } })
  return { relay: new RelayClient(origin, signer), calls }
}

test('two invalid bearer responses stop after one refresh and leave no rejected cache entry', async () => {
  const { relay, calls } = relayScript([200, grant], [401, rejected], [200, { ...grant, access_token: 'second' }],
    [401, rejected], [200, grant], [200, link])
  const exchange = '/v1/client/dpop-token', connect = '/v1/environments/env/connect'
  await assert.rejects(relay.connectWithSession('env', 'fixture'), e => e instanceof RelayError && e.rejectedToken())
  assert.deepEqual(calls, [exchange, connect, exchange, connect])
  await relay.connectWithSession('env', 'fixture')
  assert.deepEqual(calls.slice(4), [exchange, connect])
})

test('malformed 401 and non-bearer failures never cause token refresh', async () => {
  for (const body of ['{broken', null, { ...rejected, reason: 'invalid_dpop' }, { ...rejected, _tag: 'other' }]) {
    const { relay, calls } = relayScript([200, grant], [401, body])
    await assert.rejects(relay.connectWithSession('env', 'fixture'),
      e => e instanceof RelayError && e.status === 401 && !e.message.includes('broken'))
    assert.equal(calls.length, 2)
  }
})

test('malformed JSON during shared exchange rejects both callers and allows the next attempt', async () => {
  const { relay, calls } = relayScript([200, '{broken'], [200, grant], [200, link])
  const connect = () => relay.connectWithSession('env', 'fixture')
  await Promise.all([assert.rejects(connect(), /服务响应格式无效/), assert.rejects(connect(), /服务响应格式无效/)])
  assert.equal(calls.length, 1)
  await connect()
  assert.equal(calls.length, 3)
})

test('valid empty environments remain distinct from malformed responses and records', async () => {
  const { relay } = relayScript([200, { environments: [] }], [200, grant])
  assert.deepEqual(await relay.checkReadiness('fixture'), [])
  for (const bad of ['{broken', '[]', 'null', {}, { environments: {} }, { environments: [null] },
    { environments: [{ ...record, label: 3 }] }, { environments: [{ ...record, endpoint: { ...endpoint, wsBaseUrl: [] } }] }]) {
    await assert.rejects(relayScript([200, bad]).relay.listEnvironments('fixture'), /格式/)
  }
})

test('bad connection fields and non-TLS destinations fail at the Relay boundary', async () => {
  for (const bad of [{ endpoint: { ...endpoint, httpBaseUrl: 'http://host.test' } },
    { endpoint: { ...endpoint, wsBaseUrl: 'ws://host.test' } }, { credential: 7 }, { expiresAt: {} }]) {
    const { relay } = relayScript([200, { ...link, ...bad }])
    await assert.rejects(relay.connectEnvironment('env', 'fixture'), /格式/)
  }
})

test('non-HTTPS origins and requests fail before reaching the transport', async () => {
  const { calls } = relayScript()
  for (const target of ['http://host.test', 'ws://host.test', 'ftp://host.test', '//host.test', 'https://']) {
    assert.throws(() => new RelayClient(target, signer), /HTTPS/)
    await assert.rejects(connectRequest('GET', target, {}), /HTTPS/)
  }
  assert.deepEqual(calls, [])
})
