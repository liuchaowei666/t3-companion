import test from 'node:test'
import assert from 'node:assert/strict'
import { load } from './arkts.mjs'

globalThis.mocks = { util: { Base64Helper: class {}, TextEncoder }, url: { URL: { parseURL: value => new URL(value) } } }
const { directHostOrigin, directHostHint, secureOrigin } = await load('ConnectHttp')
const { tabCount } = await load('ChatLabels')
const { diagnosticSummary } = await load('Diagnostics')

test('direct host preview and submit agree and discard deep-link data', () => {
  for (const suffix of ['/', '/some/path?x=1', '?x=1', '#section']) {
    const raw = '  https://HOST.example.com:8443' + suffix + '  '
    assert.equal(directHostOrigin(raw), 'https://host.example.com:8443')
    assert.equal(directHostHint(raw), '将连接至 https://host.example.com:8443')
  }
  assert.throws(() => secureOrigin('https://host.example.com/path'))
  assert.equal(directHostHint('  '), '')
})

test('direct host rejects insecure or ambiguous authorities without echoing input', () => {
  for (const raw of ['http://example.org', 'example.org', 'https:///path', 'https://a@b/path',
    'https://bad host/', 'https://a\\b/', 'https://example.org:65536']) {
    assert.throws(() => directHostOrigin(raw))
    assert.equal(directHostHint(raw), '请输入以 https:// 开头的有效主机地址')
  }
})

test('tab counts hide zero and bound the visible width', () => {
  assert.deepEqual([0, 2, 11, 99, 100, 5000].map(tabCount), ['', '2', '11', '99', '99+', '99+'])
})

test('diagnostics emit exactly the approved fields and ignore unrelated properties', () => {
  const support = { huks: true, crypto: false, net: true, push: false,
    url: 'excluded', token: 'excluded', jwt: 'excluded', cookie: 'excluded',
    email: 'excluded', pushToken: 'excluded', message: 'excluded' }
  assert.equal(diagnosticSummary('com.lcw.t3companion', '0.1.0', false, '实时', 3, support),
    'bundleName: com.lcw.t3companion\nversionName: 0.1.0\n网络: 在线\n更新方式: 实时\n重连次数: 3\nHUKS: true\nCrypto: false\nNet: true\nPush: false')
  const unsafe = 'https://example.org/?excluded=1'
  assert.equal(diagnosticSummary(unsafe, unsafe, true, unsafe, unsafe, { ...support, push: unsafe }),
    'bundleName: 未知\nversionName: 未知\n网络: 离线\n更新方式: 未连接\n重连次数: 0\nHUKS: true\nCrypto: false\nNet: true\nPush: false')
})
