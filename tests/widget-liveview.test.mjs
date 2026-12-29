import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync, existsSync } from 'node:fs'
import { load } from './arkts.mjs'

const calls = []
const cards = []
const stores = new Map()
function openStore(name) {
  if (!stores.has(name)) stores.set(name, {})
  const data = stores.get(name)
  return {
    putSync(k,v) { data[k] = v }, deleteSync(k) { delete data[k] }, flushSync() {},
    getSync(k,fallback) { return data[k] ?? fallback },
    async get(k,fallback) { return data[k] ?? fallback },
    async put(k,v) { data[k] = v }, async flush() {}, async getAll() { return data }
  }
}
const manager = {
  getActiveLiveView: async id => ({ id }),
  CapsuleType: { CAPSULE_TYPE_TEXT: 1 },
  isLiveViewEnabled: async () => true,
  startLiveView: async v => { calls.push(['start', v]); return { resultCode: 0 } },
  updateLiveView: async v => { calls.push(['update', v]); return { resultCode: 0 } },
  stopLiveView: async v => { calls.push(['stop', v]); return { resultCode: 0 } }
}
globalThis.canIUse = () => true
globalThis.mocks = {
  preferences: {
    getPreferencesSync: (_,options) => openStore(options.name),
    getPreferences: async (_,name) => openStore(name),
    removePreferencesFromCacheSync() {}, async removePreferencesFromCache() {}
  },
  formBindingData: {createFormBindingData: data => typeof data === 'string' ? JSON.parse(data) : data},
  formProvider: {updateForm: async (id,data) => cards.push([id,data])},
  liveViewManager: manager,
  wantAgent: { OperationType: {}, WantAgentFlags: {}, getWantAgent: async info => info }
}
const { buildWidgetSnapshot: snapshot } = await load('WidgetSnapshot')
const { publishLiveView, buildLiveViewState: state } = await load('LiveViewBridge')
const { publishWidgets, trackForm, widgetBinding } = await load('WidgetStore')
const id = '00000000-0000-4000-8000-000000000001'
const running = { id, title: '更新依赖', status: 'running', updatedAt: '2026-01-02T12:34:00' }
const pending = { ...running, title: '检查构建', pendingRuntimeRequest: { body: 'private' } }
const failed = { ...running, status: 'failed' }

test('snapshot projects only bounded display fields and clears on disconnect', () => {
  const s = snapshot([failed, running, pending, failed], true)
  assert.deepEqual(Object.keys(s).sort(), ['connected','failedCount','items','pendingCount','runningCount',
    'topStatus','topThreadId','topTitle','totalCount','updatedAt'])
  assert.deepEqual(s.items.map(i => i.status), ['pending','running','failed'])
  assert.deepEqual(s.items[0], { threadId: id, title: pending.title, status: 'pending', updatedAt: '12:34' })
  assert.deepEqual([s.pendingCount,s.runningCount,s.failedCount,s.totalCount], [1,2,2,4])
  assert.equal(s.topThreadId, id)
  assert.deepEqual(snapshot([pending], false), { connected:false, failedCount:0, items:[], pendingCount:0,
    runningCount:0, topStatus:'offline', topThreadId:'', topTitle:'', totalCount:0, updatedAt:'' })
})

test('rejects unsafe titles and IDs before truncation, ignores non-display fields', () => {
  for (const title of ['a@b.invalid','a.b.c','https://example.invalid','Bearer private','Cookie=value',
    '会'.repeat(60) + '@', 'token private', 'sk-abcdefghijklmnopqrstu']) {
    const s = snapshot([{ ...running, id: title, title, updatedAt: 'invalid', body:'private', token:'private' }], true)
    assert.deepEqual(s.items[0], { threadId:'', title:'会话', status:'running', updatedAt:'' })
    assert.equal(s.topTitle, '会话')
    assert.equal(s.topThreadId, '')
    assert.ok(!JSON.stringify(s).includes('private'))
  }
  assert.equal(snapshot([{ ...running, title: '甲'.repeat(60) }], true).topTitle, '甲'.repeat(47) + '…')
})

test('form IDs persist independently, removal and disconnect clear visible data', async () => {
  const context = {}
  const offline = snapshot([],false)
  assert.deepEqual(widgetBinding(context),offline)
  trackForm(context,'1',true)
  trackForm(context,'2',true)
  trackForm(context,'1',false)
  const online = snapshot([pending],true)
  await publishWidgets(context,online)
  await publishWidgets(context,online)
  assert.deepEqual(widgetBinding(context),online)
  await publishWidgets(context,offline)
  assert.deepEqual(widgetBinding(context),offline)
  assert.deepEqual(cards,[['2',online],['2',offline]])
  assert.deepEqual(Object.keys(stores.get('t3_form_ids')),['2'])
})

test('failed widget writes skip form updates and allow retrying the same snapshot', async t => {
  const context = {}
  trackForm(context, '9001', true)
  t.after(() => trackForm(context, '9001', false))
  const online = snapshot([pending], true)
  const start = cards.length
  const prefs = globalThis.mocks.preferences
  const open = prefs.getPreferences
  for (const method of ['put', 'flush']) {
    const mock = t.mock.method(prefs, 'getPreferences', async (...args) => ({
      ...await open(...args),
      async [method]() { throw new Error('write failed') }
    }))
    await publishWidgets(context, online)
    mock.mock.restore()
    assert.equal(cards.length, start)
  }
  await publishWidgets(context, online)
  assert.ok(cards.slice(start).some(([id]) => id === '9001'))
})

test('cold launch ends a previously active capsule without reposting its title', async () => {
  await openStore('t3_live_view').put('active',true)
  await publishLiveView(snapshot([],false))
  assert.equal(await openStore('t3_live_view').get('active'),false)
  assert.deepEqual(calls.map(c => c[0]), ['stop'])
  assert.equal(calls[0][1].liveViewData.primary.keepTime, 0)
  calls.length = 0
})

test('priority, duplicate suppression, tap routing and stop transitions', async () => {
  const p = snapshot([running,pending], true)
  const r = snapshot([running], true)
  assert.equal(state(p).label, '待处理 1')
  assert.equal(state(r).label, '运行中 1')
  assert.equal(state(r).title, running.title)
  for (const s of [snapshot([], true), snapshot([failed], true), snapshot([running], false)]) {
    assert.equal(state(s), undefined)
  }
  await Promise.all([publishLiveView(p), publishLiveView({...p,updatedAt:'00:00'}), publishLiveView(r),
    publishLiveView(snapshot([],true)), publishLiveView(snapshot([],false))])
  assert.deepEqual(calls.map(c => c[0]), ['start','update','stop'])
  assert.equal(calls[0][1].liveViewData.primary.clickAction.wants[0].parameters.threadId, id)
})

test('unsupported and denied service calls are silent and rate limited', async () => {
  let checks = 0
  manager.isLiveViewEnabled = async () => { checks++; throw new Error('denied') }
  globalThis.canIUse = () => false
  await publishLiveView(snapshot([pending],true))
  assert.equal(checks,0)
  globalThis.canIUse = () => true
  await publishLiveView(snapshot([pending],true))
  await publishLiveView(snapshot([running],true))
  assert.equal(checks,1)
})

test('form metadata resolves to both ArkTS pages with matching dimensions', () => {
  const root = 'entry/src/main/'
  const read = name => JSON.parse(readFileSync(root + name, 'utf8'))
  const ext = read('module.json5').module.extensionAbilities.find(e => e.name === 'WidgetFormAbility')
  assert.equal(ext.type, 'form')
  assert.equal(ext.srcEntry, './ets/WidgetFormAbility.ets')
  assert.ok(existsSync(root + ext.srcEntry))
  assert.deepEqual(ext.metadata, [{name:'ohos.extension.form',resource:'$profile:form_config'}])
  const forms = read('resources/base/profile/form_config.json').forms
  assert.deepEqual(forms.map(f => [f.name,f.defaultDimension]), [['T3Summary2x2','2*2'],['T3Inbox2x4','2*4']])
  for (const f of forms) {
    assert.deepEqual(f.supportDimensions,[f.defaultDimension])
    assert.equal(f.uiSyntax,'arkts')
    assert.ok(existsSync(root + f.src))
  }
})
