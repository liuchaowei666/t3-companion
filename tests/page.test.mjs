import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'
import { load } from './arkts.mjs'

const preferences = {}, connection = {}, pasteboard = {}, notificationManager = {}, pushService = {}
globalThis.canIUse = capability => capability === 'SystemCapability.Communication.NetManager.Core'
const asset = {
  Tag:{ALIAS:1, SECRET:2, ACCESSIBILITY:3, CONFLICT_RESOLUTION:4, RETURN_TYPE:5},
  Accessibility:{DEVICE_UNLOCKED:1}, ConflictResolution:{OVERWRITE:1}, ReturnType:{ALL:1},
  remove:async () => {}
}
globalThis.mocks = {asset,preferences,connection,url:{URL:{parseURL:value=>new URL(value)}},util:{Base64Helper:class {},TextEncoder:class {
  encodeInto(value) { return new TextEncoder().encode(value) }
},TextDecoder:{create:()=>({decodeToString:bytes=>new TextDecoder().decode(bytes)})}}}
const {NetworkMonitor} = await load('NetworkMonitor')
const {MessageWindow} = await load('MessageWindow')
const {findMessageHits, selectMessageHit} = await load('MessageSearch')
const {connectionDescription, isSyncError, latestAction} = await load('ChatLabels')
const {messageTime, delegatedSummary, canOpenLink, linkedThreadId, pathPreview, textRuns} = await load('MessageText')
const {DirectHttpError,groupThreads,buildAnswers,isRunning,modelChoices,emptyActivity,canAnswer,modelEffort,withEffort} = await load('T3')
const {RequestScope, secureOrigin, directHostOrigin} = await load('ConnectHttp')
const {ConnectAuth} = await load('ConnectAuth')
const {HuksDpopSigner} = await load('Dpop')
const {RelayClient, RelayError} = await load('Relay')
const {ClerkFrontendClient, CLERK_SESSION_EXPIRED, DEFAULT_CLERK_FRONTEND_URL, DEFAULT_CLERK_JWT_TEMPLATE} = await load('ClerkFrontendAuth')
const {saveDirectSession,loadDirectSession,clearDirectSession,hostProfiles, loadHostProfiles, saveHostProfiles, loadConnectSettings, loadEnvironments, loadDrafts, saveDraft, DRAFT_LIMIT,
  environmentSnapshot, saveEnvironments, savePublicRelay, loadUiPreferences, saveUiPreferences} = await load('Storage')
const {CALLBACK} = await load('ClerkAuth')

// Exercise the real non-rendering page methods. Node cannot parse ArkUI
// builders, so extract the controller portion and supply the OS boundaries.
const source = name => readFileSync(new URL('../entry/src/main/ets/' + name + '.ets', import.meta.url), 'utf8')
function controller(code, name, bindings) {
  return Function(...Object.keys(bindings), stripTypeScriptTypes(code) + '\nreturn ' + name)(...Object.values(bindings))
}
class NavPathStack {
  names = []
  getAllPathName() { return [...this.names] }
  clear() { this.names = [] }
  pushPath({name}) { this.names.push(name) }
  size() { return this.names.length }
  pop() { return this.names.pop() }
}
const file = source('pages/Index')
const page = file.slice(file.indexOf('struct Index {'), file.indexOf('  @Builder', file.indexOf('struct Index {')))
  .replace('struct Index', 'class Index').replace(/@(State|Watch|StorageLink)(\('[^']+'\))? /g, '') + '}'
const ScrollSource = {DRAG:0,FLING:1,EDGE_EFFECT:2,SCROLLER:6,SCROLLER_ANIMATION:7}
class DirectClient {
  constructor(address, token) {
    this.address = address
    this.usedFixture = token === 'synthetic-test-value'
  }
  getOrigin() { return new URL(this.address).origin }
  async list() {
    if (this.address === 'https://failed.test') throw new Error('unavailable')
    return {threads:[]}
  }
  updates() { return {watch(){},stop(){}} }
  cancelPending() {}
}
Object.assign(globalThis, {
  Edge:{Top:'top',Bottom:'bottom'}, ScrollSource, ScrollAlign:{START:'start'}, Scroller:class {}
})
const {ChatTimeline} = await load('ChatTimeline')
const inboxSource = source('components/InboxView')
const InboxView = controller('class InboxView {\n' + inboxSource.slice(inboxSource.indexOf('  private filteredThreads'),
  inboxSource.indexOf('  @Builder')) + '}', 'InboxView', {})
function filteredThreads(page, filter) {
  return Object.assign(new InboxView(), {inbox:page.inbox,filter:page.filter}).filteredThreads(filter)
}
const Index = controller(page, 'Index', {
  buildWidgetSnapshot: () => ({}), publishWidgets() {}, publishLiveView() {},
  NavPathStack, ChatTimeline, modelChoices, emptyActivity, groupThreads, isRunning, saveDraft, loadDrafts, RequestScope, ConnectAuth, HuksDpopSigner, notificationManager, pushService,
  secureOrigin, directHostOrigin, RelayClient, RelayError, ClerkFrontendClient, CLERK_SESSION_EXPIRED,
  DEFAULT_CLERK_FRONTEND_URL, DEFAULT_CLERK_JWT_TEMPLATE, environmentSnapshot, saveEnvironments, savePublicRelay,
  DirectHttpError, saveDirectSession, loadDirectSession, clearDirectSession,
  Client:DirectClient, EnvironmentSession:{open:async()=>({})}, NetworkMonitor, pasteboard, hostProfiles,
  loadHostProfiles, saveHostProfiles, loadConnectSettings, loadEnvironments, loadUiPreferences, saveUiPreferences,
  ROUTE_CHAT:'chat', ROUTE_SETTINGS:'settings'
})
const tick = () => new Promise(resolve => setImmediate(resolve))
const messages = n => Array.from({length:n}, (_, i) => ({id:String(i),text:'row '+i,role:'user',createdAt:''}))
const detail = id => ({messages:[{id,text:id}], approvals:[], inputs:[], hasPendingOtherRequest:false})
function connected(api = {}) {
  const instance = new Index()
  Object.assign(instance, {visible:true, navigationReady:true, isConnected:true,
    api:{cancelReads(){}, cancelPending(){}, reconcile(){}, unconfirmedText(){}, detail:async id => detail(id), ...api}})
  return instance
}

test('cold and warm wants wait for the current stage and publish once', () => {
  const writes = []
  const abilityCode = source('EntryAbility').replace(/^import .*$/gm,'').replace('export default class','class')
  const Ability = controller(abilityCode, 'EntryAbility', {
    UIAbility:class {}, CALLBACK, hilog:{error() {}},
    AppStorage:{setOrCreate:(key,value) => writes.push([key,value])}
  })
  const ability = new Ability()
  const callbacks = []
  const stage = () => ({loadContent:(_,done) => callbacks.push(done)})
  ability.onCreate({parameters:{threadId:'first'}})
  ability.onWindowStageCreate(stage())
  ability.onWindowStageDestroy()
  ability.onNewWant({parameters:{threadId:' second '}})
  ability.onWindowStageCreate(stage())
  callbacks[0]()
  callbacks[1]({code:1})
  assert.deepEqual(writes, [])
  ability.onWindowStageCreate(stage())
  callbacks[2]()
  ability.onNewWant({uri:CALLBACK+'?error=cancelled'})
  ability.onNewWant({parameters:{threadId:' '.repeat(129)}})
  assert.deepEqual(writes, [['pendingThreadId','second'],['oauthCallbackUri',CALLBACK+'?error=cancelled']])
})

test('unavailable host context, failed preferences and teardown are non-fatal', async () => {
  const view = new Index()
  view.getUIContext = () => { throw new Error('detached') }
  await view.restoreConnect()
  assert.equal(view.restoring,false)
  view.getUIContext = () => ({getHostContext:()=>({})})
  const host = Promise.withResolvers()
  preferences.getPreferences = async () => ({get: key => {
    if (key === 'host_origin') return host.promise
    throw new Error('storage unavailable')
  }})
  const restore = view.restoreConnect()
  view.aboutToDisappear()
  host.resolve('https://example.test')
  await restore
  assert.equal(view.address,'')
  await view.restoreConnect()
  assert.equal(view.address,'https://example.test')
  assert.equal(view.saved,undefined)
})

test('profiles normalize HTTPS origins, discard unsafe records and rebuild labels', () => {
  const invalid = ['http://example.test','https://a@example.test','https://example.test/other',
    'https://example.test/?q=1','https://example.test#part','https://example.test:65536']
  const safe = {origin:' https://Example.TEST:443/ ',label:'not the host',lastUsedAt:7,extra:'discard'}
  assert.deepEqual(hostProfiles([null,{},safe,...invalid.map(origin=>({...safe,origin})),
    ...[-1,1.5,Infinity,'1'].map(lastUsedAt=>({...safe,origin:'https://other.test',lastUsedAt}))]),
    [{origin:'https://example.test',label:'example.test',lastUsedAt:7}])
  assert.deepEqual(hostProfiles({}),[])
})

test('profiles deduplicate before the eight-host cap and use the newest timestamp', () => {
  const rows = Array.from({length:12},(_,i)=>({origin:'https://h'+i+'.test',lastUsedAt:i}))
  rows.unshift({origin:'https://H0.TEST:443/',lastUsedAt:18},{origin:'https://h11.test/',lastUsedAt:9})
  assert.deepEqual(hostProfiles(rows).map(h=>[h.label,h.lastUsedAt]),
    [0,11,10,9,8,7,6,5].map(i=>['h'+i+'.test',i || 18]))
})

function memoryPreferences(entries) {
  const values = new Map(entries)
  preferences.getPreferences = async () => ({
    get: async (key, fallback) => values.get(key) ?? fallback,
    put: async (key,value) => values.set(key,value),
    flush: async () => {}
  })
  return values
}

test('UI preferences default independently, persist only permitted strings and tolerate storage failures', async () => {
  const values = memoryPreferences([])
  const defaults = {chatDensity:'comfortable',inboxSort:'recent'}
  assert.deepEqual(await loadUiPreferences({}),defaults)
  values.set('chatDensity',false)
  values.set('inboxSort','pending_first')
  assert.deepEqual(await loadUiPreferences({}),{...defaults,inboxSort:'pending_first'})
  await saveUiPreferences({},{chatDensity:'compact',inboxSort:'other',extra:'discard'})
  assert.deepEqual(Object.fromEntries(values),{...defaults,chatDensity:'compact'})
  preferences.getPreferences = async () => { throw new Error('unavailable') }
  assert.deepEqual(await loadUiPreferences({}),defaults)
  assert.equal(await saveUiPreferences({},defaults),false)
})

test('rapid sort and density changes flush in order and restore on a fresh page', async () => {
  const values = memoryPreferences([])
  const context = () => ({getHostContext:()=>({})})
  const view = new Index()
  view.getUIContext = context
  await view.restoreConnect()
  const saved = preferences.getPreferences
  const gate = Promise.withResolvers()
  let started = 0
  preferences.getPreferences = async () => {
    if (++started === 1) await gate.promise
    return saved()
  }
  view.toggleSort()
  view.toggleDensity()
  view.toggleSort()
  view.toggleSort()
  await tick()
  assert.equal(started,1)
  gate.resolve()
  await view.uiWrite
  assert.deepEqual(Object.fromEntries(values),{chatDensity:'compact',inboxSort:'pending_first'})
  const fresh = new Index()
  fresh.getUIContext = context
  await fresh.restoreConnect()
  assert.equal(fresh.chatDensity,'compact')
  assert.equal(fresh.inboxSort,'pending_first')
  fresh.updateInbox([{id:'a'},{id:'b',pendingRuntimeRequest:{kind:'user_input'}}])
  assert.deepEqual(filteredThreads(fresh).map(t=>t.id),['b','a'])
})

test('a new shell reorders pending requests without losing search, active filter or original order', async () => {
  memoryPreferences([])
  const view = connected()
  view.getUIContext = () => ({getHostContext:()=>({})})
  view.query = 'work'
  view.filter = '运行中'
  const rows = [{title:'work 1',status:'running'},{title:'work 2',status:'running'},{title:'other'}]
  view.updateInbox(rows)
  view.toggleSort()
  view.updateInbox([rows[0],{...rows[1],pendingRuntimeRequest:{kind:'approval'}},rows[2]])
  assert.deepEqual(filteredThreads(view).map(t=>t.title),['work 2','work 1'])
  view.updateInbox(rows)
  assert.deepEqual(filteredThreads(view),rows.slice(0,2))
  assert.equal(view.inbox.pending.length,0)
  assert.equal(view.filter,'运行中')
  await view.uiWrite
})

test('legacy origin restores, profile writes whitelist fields and deletion clears both keys', async () => {
  const values = memoryPreferences([['host_origin','https://Old.test/'],['host_profiles','{']])
  const old = await loadHostProfiles({})
  assert.deepEqual(old,[{origin:'https://old.test',label:'old.test',lastUsedAt:0}])
  const item = {origin:'https://work.test:8080',lastUsedAt:20,label:'discard',unexpected:1}
  assert.equal(await saveHostProfiles({},[...old,item]),true)
  assert.equal(values.get('host_origin'),item.origin)
  const expected = [{origin:item.origin,label:'work.test:8080',lastUsedAt:20},...old]
  assert.deepEqual(JSON.parse(values.get('host_profiles')),expected)
  assert.deepEqual(await loadHostProfiles({}),expected)
  await saveHostProfiles({},[])
  assert.equal(values.get('host_origin'),'')
  assert.deepEqual(await loadHostProfiles({}),[])
})

test('only successful direct login saves the canonical address alongside the legacy host', async t => {
  t.mock.timers.enable({apis:['Date','setInterval'],now:1000})
  const values = memoryPreferences([['host_origin','https://old.test']])
  const view = new Index()
  view.visible = true
  view.getUIContext = () => ({getHostContext:()=>({})})
  await view.restoreConnect()
  view.selectHost('https://failed.test')
  await view.connect()
  assert.equal(values.has('host_profiles'),false)
  view.selectHost('https://New.test:443/')
  await view.connect()
  await view.hostWrite
  view.disconnect()
  assert.equal(values.get('host_origin'),'https://new.test')
  assert.deepEqual(await loadHostProfiles({}),[
    {label:'new.test',origin:'https://new.test',lastUsedAt:1000},
    {label:'old.test',origin:'https://old.test',lastUsedAt:0}
  ])
})

test('quick selection clears prior input and rapid removals cannot restore a forgotten host', async () => {
  const values = memoryPreferences([])
  const view = new Index()
  view.getUIContext = () => ({getHostContext:()=>({})})
  view.updateHosts([{origin:'https://a.test',lastUsedAt:1},{origin:'https://b.test',lastUsedAt:2}])
  view.address = 'https://a.test'
  view.keyText = 'placeholder'
  view.selectHost('https://b.test')
  assert.equal(view.address,'https://b.test')
  assert.equal(view.keyText,'')
  view.removeHost('https://b.test')
  assert.equal(view.address,'')
  await view.hostWrite
  assert.equal(values.get('host_origin'),'https://a.test')
  assert.deepEqual(await loadHostProfiles({}),view.hosts)
})

function mockNetwork(online, pending=false) {
  const listeners = []
  connection.hasDefaultNetSync = () => online
  connection.createNetConnection = () => {
    const listener = {
      handlers:{}, removed:0,
      on(event,fn) { this.handlers[event] = fn },
      register(done) { this.done = done; if (!pending) done() },
      unregister(done) { this.removed++; done() }
    }
    listeners.push(listener)
    return listener
  }
  return listeners
}

test('default network starts offline, deduplicates both loss events and releases exactly once', () => {
  const listeners = mockNetwork(false)
  const monitor = new NetworkMonitor(), events = []
  monitor.start(value=>events.push(value))
  monitor.start(()=>assert.fail('duplicate registration'))
  assert.equal(listeners.length,1)
  const {handlers} = listeners[0]
  handlers.netUnavailable()
  handlers.netAvailable()
  handlers.netAvailable()
  handlers.netLost()
  handlers.netUnavailable()
  monitor.stop()
  monitor.stop()
  handlers.netAvailable()
  assert.deepEqual(events,[false,true,false])
  assert.equal(listeners[0].removed,1)
})

test('a late registration releases only its listener and an event beats the initial query', () => {
  const listeners = mockNetwork(true,true)
  const monitor = new NetworkMonitor(), events = []
  monitor.start(()=>assert.fail('old callback'))
  monitor.stop()
  monitor.start(value=>events.push(value))
  listeners[1].handlers.netLost()
  listeners[1].done()
  listeners[0].done()
  listeners[0].handlers.netAvailable()
  assert.deepEqual(events,[false])
  assert.deepEqual(listeners.map(l=>l.removed),[1,0])
  monitor.stop()
  assert.deepEqual(listeners.map(l=>l.removed),[1,1])
})

test('registration failure leaves polling available and permits another attempt', () => {
  const listeners = mockNetwork(false,true)
  const monitor = new NetworkMonitor(), events = []
  monitor.start(value=>events.push(value))
  listeners[0].done(new Error('unavailable'))
  listeners[0].handlers.netLost()
  monitor.start(value=>events.push(value))
  listeners[1].done()
  monitor.stop()
  assert.deepEqual(events,[true,false])
})

test('network flaps coalesce into one foreground refresh and subscription for the active thread', async t => {
  t.mock.timers.enable({apis:['setTimeout','setInterval']})
  const listeners = mockNetwork(true)
  const calls = []
  const view = connected({detail:async id=>{ calls.push('read '+id); return detail(id) }})
  view.current = {id:'a'}
  view.pathStack.names = ['chat']
  view.live = {stop(){},pause(){},resume:()=>calls.push('resume'),watch:(_,id)=>calls.push('watch '+id)}
  view.onPageShow()
  const {handlers} = listeners[0]
  handlers.netLost()
  assert.equal(view.offline,true)
  assert.equal(view.clock,-1)
  t.mock.timers.tick(8000)
  handlers.netAvailable()
  t.mock.timers.tick(250)
  handlers.netUnavailable()
  handlers.netAvailable()
  handlers.netAvailable()
  t.mock.timers.tick(299)
  assert.deepEqual(calls,[])
  t.mock.timers.tick(1)
  await tick()
  assert.equal(view.offline,false)
  assert.deepEqual(calls,['resume','read a','watch a'])
  handlers.netLost()
  handlers.netAvailable()
  view.onPageHide()
  handlers.netLost()
  view.aboutToDisappear()
  t.mock.timers.tick(8000)
  assert.equal(listeners[0].removed,1)
  assert.equal(calls.length,3)
})

test('lost reads and a stale reconnect timer cannot overwrite a newer epoch', async t => {
  t.mock.timers.enable({apis:['setTimeout','setInterval']})
  const stale = Promise.withResolvers()
  const calls = []
  const view = connected({list:()=>{calls.push('read');return stale.promise}})
  view.live = {stop(){},pause(){},resume:()=>calls.push('resume'),watch:()=>calls.push('watch')}
  view.startPolling()
  const initial = view.refresh(false)
  view.networkChanged(false)
  view.networkChanged(true)
  stale.resolve({threads:[{id:'stale'}]})
  await initial
  assert.deepEqual(view.threads,[])
  view.cancelReads()
  t.mock.timers.tick(301)
  assert.deepEqual(calls,['read'])
  view.onPageHide()
})

test('copying the current thread ID uses local-only clipboard and reports success or failure', async () => {
  const messages = [], writes = []
  const view = connected()
  view.toast = text=>messages.push(text)
  Object.assign(pasteboard,{
    ShareOption:{LOCALDEVICE:1},
    createData:(_,value)=>({value,getProperty:()=>({}),setProperty(p){this.scope=p.shareOption}}),
    getSystemPasteboard:()=>({setData:async data=>writes.push([data.value,data.scope])})
  })
  view.copyThreadId()
  view.current = {id:'current'}
  view.copyThreadId()
  await tick()
  pasteboard.getSystemPasteboard = ()=>{throw new Error('unavailable')}
  view.copyThreadId()
  await tick()
  assert.deepEqual(writes,[['current',1]])
  assert.deepEqual(messages,['会话 ID 已复制到本机','会话 ID 复制失败，请重试'])
})

test('root Back delegates to the OS and only confirmation disconnects', () => {
  const view = connected()
  view.drafts.set('a','keep')
  for (const split of [false,true]) {
    view.splitView = split
    assert.equal(view.onBackPress(),false)
    assert.equal(view.isConnected,true)
    assert.equal(view.drafts.get('a'),'keep')
  }
  const settings = source('components/SettingsView')
  const Settings = controller('class Settings {\n'+settings.slice(settings.indexOf('  private confirmDisconnect'),
    settings.indexOf('  @Builder'))+'}', 'Settings', {})
  let options
  Object.assign(new Settings(),{
    getUIContext:()=>({showAlertDialog:value=>{options=value}}),disconnect:()=>view.disconnect()
  }).confirmDisconnect()
  assert.equal(options.primaryButton.value,'取消')
  options.primaryButton.action()
  assert.equal(view.isConnected,true)
  assert.equal(options.secondaryButton.value,'确认断开')
  options.secondaryButton.action()
  assert.equal(view.isConnected,false)
})

test('serialized drafts are bounded, isolated by host and cleared by explicit disconnect', async () => {
  const values = memoryPreferences([])
  const view = connected()
  view.hostContext = () => ({})
  view.draftScope = 'host A'
  view.openThread({id:'one'})
  view.editDraft('draft one')
  view.openThread({id:'two'})
  view.editDraft('中'.repeat(DRAFT_LIMIT+10))
  view.onPageHide()
  await saveDraft({},'host B','one','unrelated')
  const drafts = await loadDrafts({}, 'host A')
  assert.equal(drafts.get('one'),'draft one')
  assert.equal(drafts.get('two').length,DRAFT_LIMIT)
  view.disconnect()
  assert.equal((await loadDrafts({}, 'host A')).size,0)
  assert.equal((await loadDrafts({}, 'host B')).get('one'),'unrelated')
  assert.ok(!values.get('thread_drafts').includes('draft one'))
})

test('fresh connection restores a saved draft and clears it on ACK even before debounce fires', async t => {
  t.mock.timers.enable({apis:['setTimeout','setInterval']})
  memoryPreferences([])
  const start = async () => {
    const view = new Index()
    Object.assign(view,{visible:true,navigationReady:true,address:'https://draft.test',hostContext:()=>({})})
    await view.connect()
    Object.assign(view.api,{cancelReads(){},unconfirmedText(){},reconcile(){},detail:async id=>detail(id),send:async()=>{}})
    view.openThread({id:'one'})
    return view
  }
  const original = await start()
  original.editDraft('persist')
  t.mock.timers.tick(301)
  original.aboutToDisappear()
  const fresh = await start()
  assert.equal(fresh.draft,'persist')
  fresh.editDraft('amended')
  await fresh.submit()
  t.mock.timers.tick(301)
  assert.equal((await loadDrafts({},fresh.draftScope)).size,0)
  fresh.disconnect()
})

test('new conversation dispatches once after creation and keeps the first message on failure', async () => {
  const calls = []
  const view = connected({
    async createThread(p,title,model) {
      calls.push([p.id,title,model])
      return {id:'new',title}
    },
    async send(t,text) { calls.push([t.id,text]); throw new Error('failed') }
  })
  const model = {instanceId:'test',model:'example'}
  view.applyShell({projects:[{id:'p'}],threads:[{projectId:'p',createdBy:'user',modelSelection:model}],
    archivedThreads:[{id:'hidden'}]})
  view.filter = '已归档'
  assert.equal(filteredThreads(view)[0].id,'hidden')
  const first = view.createThread('p','hello\nworld')
  assert.equal(await view.createThread('p','duplicate'),false)
  assert.equal(await first,true)
  assert.deepEqual(calls,[['p','hello',model],['new','hello\nworld']])
  assert.equal(view.current.id,'new')
  assert.equal(view.filter,'全部')
  assert.equal(view.draft,'hello\nworld')
  assert.equal(view.error,'failed')
})

test('stop confirmation guards cancellation, duplicate taps and run changes', async () => {
  const chat = source('components/ChatView')
  const Chat = controller('class Chat {\n'+chat.slice(chat.indexOf('  private confirmStop'),
    chat.indexOf('  private dismissKeyboard'))+'}', 'Chat', {})
  const dialogs = [], stops = []
  const view = connected({stopThread:async (t,run)=>stops.push([t.id,run])})
  const original = {id:'one',activeRunId:'run'}
  view.current = original
  const control = Object.assign(new Chat(),{running:true,threadId:'one',runId:'run',
    getUIContext:()=>({showAlertDialog:value=>dialogs.push(value)}),
    stopRun:()=>view.threadAction(original,'stop')})
  control.confirmStop()
  control.confirmStop()
  assert.equal(dialogs.length,1)
  dialogs[0].primaryButton.action()
  assert.equal(stops.length,0)
  view.current = {id:'one',activeRunId:'new'}
  control.confirmStop()
  dialogs[1].secondaryButton.action()
  assert.equal(stops.length,0)
  view.current = original
  control.confirmStop()
  dialogs[2].secondaryButton.action()
  dialogs[2].secondaryButton.action()
  await tick()
  assert.deepEqual(stops,[['one','run']])
})

test('swipe delete requires confirmation and closes only the deleted chat', async () => {
  const deletes = []
  const view = connected({deleteThread:async id=>deletes.push(id),list:async()=>({threads:[]})})
  const row = {id:'one',title:'test'}
  view.updateInbox([row])
  view.openThread(row)
  view.editDraft('local')
  let dialog
  const inbox = Object.assign(new InboxView(),{getUIContext:()=>({showAlertDialog:value=>{dialog=value}}),
    threadAction:(t,action)=>view.threadAction(t,action)})
  inbox.confirmDelete(row)
  dialog.primaryButton.action()
  assert.deepEqual(deletes,[])
  inbox.confirmDelete(row)
  dialog.secondaryButton.action()
  dialog.secondaryButton.action()
  await tick()
  assert.deepEqual(deletes,['one'])
  assert.equal(view.current,undefined)
  assert.equal(view.drafts.has('one'),false)
  assert.deepEqual(view.pathStack.names,[])
})

function markdownController() {
  const md = source('components/MarkdownView')
  const Markdown = controller('class Markdown {\n'+md.slice(md.indexOf('  private async openWeb'),
    md.indexOf('  @Builder'))+'}', 'Markdown', {canOpenLink,linkedThreadId,pathPreview})
  return new Markdown()
}

test('native link dialog requires confirmation and offers only local copy for images and paths', async () => {
  const opened = [], copied = []
  let dialog
  const web = {kind:'web',destination:'https://example.test/x'}
  const control = Object.assign(markdownController(),{
    getUIContext:()=>({showAlertDialog:value=>{dialog=value},getHostContext:()=>({openLink:async v=>opened.push(v)})}),
    copyLink:v=>copied.push(v)})
  control.linkActions(web)
  assert.deepEqual(opened,[])
  dialog.buttons[1].action()
  assert.deepEqual(copied,[web.destination])
  assert.deepEqual(opened,[])
  control.linkActions(web)
  dialog.buttons[2].action()
  for (const link of [{kind:'path',destination:'file:///tmp/a'},{...web,kind:'image'},
    {kind:'path',destination:'C:\\Work Files\\'+'long'.repeat(18)+'.ets?detail=1'}]) {
    control.linkActions(link)
    assert.equal(dialog.buttons,undefined)
    assert.doesNotMatch(dialog.message,/tmp|Work Files|example\.test|detail=1/)
    assert.ok(dialog.message.length < 55)
    assert.equal(dialog.secondaryButton.value,'复制路径')
    dialog.secondaryButton.action()
    assert.equal(copied.at(-1),link.destination)
    await control.openWeb(link)
  }
  assert.deepEqual(opened,[web.destination])
})

test('non-web labels retain native tap targets without leaking the workstation path', () => {
  const path = 'C:\\Work Files\\draft.ets'
  const [label] = textRuns('[查看文件]('+path+')')
  assert.equal(label.text,'查看文件')
  assert.equal(label.link.destination,path)
  assert.equal(textRuns('['+path+']('+path+')')[0].text,'draft.ets')
  assert.equal(textRuns('file:///tmp/report.md?view=1')[0].text,'report.md')
  assert.equal(pathPreview('file:///home%2Fwork%2Freport.md#L5'),'report.md')
  assert.doesNotMatch(source('components/MarkdownView'),/〔|〕/)
})

test('linked navigation guards sends but keeps in-flight approval completion and the new draft guard', async () => {
  const pending = Promise.withResolvers()
  const view = connected({decide:()=>pending.promise, unconfirmedText:id=>id==='b'?'draft':''})
  const rows = [{id:'a'},{id:'b'}]
  view.updateInbox(rows)
  view.openThread(rows[0])
  await tick()
  const open = view.linkedThreadAction('b')
  view.sending = true
  open()
  assert.equal(view.current.id,'a')
  view.sending = false
  view.approvals = [{requestId:'approval'}]
  const job = view.submit(view.approvals[0],'accept',undefined,[],'a')
  assert.equal(view.busy,true)
  open()
  assert.equal(view.current.id,'b')
  pending.resolve()
  await job
  await tick()
  assert.equal(view.busy,false)
  assert.equal(view.unconfirmed,true)
  view.linkedThreadAction('a')()
  assert.equal(view.current.id,'b')
})

test('thread dialogs resolve v2 and encoded links only in the current inbox and recheck after polling', async () => {
  const view = connected()
  const rows = [{id:'one'},{id:'two'}]
  view.updateInbox(rows)
  view.openThread(rows[0])
  view.draft = 'keep'
  let dialog, copied
  const control = Object.assign(markdownController(),{
    getUIContext:()=>({showAlertDialog:value=>{dialog=value}}),
    threadAction:id=>view.linkedThreadAction(id),copyLink:value=>{copied=value}})
  const link = {kind:'thread',destination:'t3-thread://v2/environment/two?ref=one'}
  control.linkActions(link)
  assert.equal(dialog.buttons[2].value,'打开会话')
  assert.equal(view.current.id,'one')
  dialog.buttons[1].action()
  assert.equal(copied,link.destination)
  view.updateInbox([rows[0]])
  dialog.buttons[2].action()
  assert.equal(view.current.id,'one')
  for (const destination of [link.destination,'t3-thread://one/missing#one','t3-thread://host/%xx']) {
    control.linkActions({kind:'thread',destination})
    assert.match(dialog.message,/请在电脑端打开/)
    assert.doesNotMatch(dialog.message,/t3-thread|environment/)
    assert.equal(dialog.secondaryButton.value,'复制链接')
    dialog.secondaryButton.action()
    assert.equal(copied,destination)
  }
  view.updateInbox(rows)
  control.linkActions({kind:'thread',destination:encodeURIComponent(link.destination)})
  dialog.buttons[2].action()
  await tick()
  assert.equal(view.current.id,'two')
  assert.equal(view.drafts.get('one'),'keep')
  assert.deepEqual(view.pathStack.names,['chat'])
  assert.equal(linkedThreadId('t3-thread://host/thread/abc-123'),'abc-123')
  const id = 'thread:delegated-task:command%3Amcp%3Atools%3Adelegate-task%3A42'
  const base = 't3-thread://v2/12345678-1234-4567-8901-123456789abc/'
  assert.equal(linkedThreadId(base + id + '?q=one#two'), id)
  assert.equal(linkedThreadId(base + 'one%2Ftwo'), '')
  assert.equal(linkedThreadId(base + '%xx'), '')
  view.updateInbox([{id:decodeURIComponent(id)}, {id}, ...rows])
  view.busy = true
  view.linkedThreadAction(linkedThreadId(base + id))()
  assert.equal(view.current.id, id)
  view.busy = false
  view.updateInbox([{id:decodeURIComponent(id)}, ...rows])
  view.linkedThreadAction(linkedThreadId(base + id))()
  assert.equal(view.current.id, decodeURIComponent(id))
  assert.equal(view.linkedThreadAction(linkedThreadId(base + id.replaceAll('%3A','%253A'))), undefined)
})

test('email and second-factor fields accept the same 4–10 digit range as their controllers', async () => {
  const fields = source('components/LoginView').match(/\.type\(InputType\.Number\)\.maxLength\(\d+\)/g)
  assert.deepEqual(fields,Array(2).fill('.type(InputType.Number).maxLength(10)'))
  for (const second of [false,true]) {
    const accepted = []
    const email = 'fixture@example.test'
    const view = Object.assign(new Index(),{
      clerkEmail:email,clerkState:{email,signInId:'fixture',supportsEmailCode:true},
      clerkCodeSent:true,clerkSecondStage:second,clerkSecondFactorPrepared:true,
      clerkSecondFactorStrategy:'email_code',relayAddress:'https://relay.example.test',
      clerkClientFor:()=>({
        async verifyEmailCode(_,code) {accepted.push(code.length);throw new Error('fixture')},
        async verifySecondFactor(_,strategy,code) {accepted.push(code.length);throw new Error('fixture')}
      })})
    for (const length of [3,4,9,10,11]) {
      view.clerkCode = view.clerkSecondFactorCode = '0'.repeat(length)
      await view.loginWithClerk()
    }
    assert.deepEqual(accepted,[4,9,10])
  }
})

test('login error appears before each active CTA and input changes clear stale failures', () => {
  const login = source('components/LoginView')
  const Login = controller('class Login {\n'+login.slice(login.indexOf('  private submitLogin'),
    login.indexOf('  @Builder'))+'}', 'Login', {})
  const form = new Login()
  assert.equal(form.activeErrorTarget(),'direct')
  Object.assign(form,{connectMode:true,showAdvanced:true})
  form.submitLogin('session',()=>{})
  assert.equal(form.activeErrorTarget(),'session')
  form.showAdvanced = false
  assert.equal(form.activeErrorTarget(),'clerk')
  Object.assign(form,{clerkSecondStage:true,clerkSecondFactorStrategy:'email_code'})
  assert.equal(form.activeErrorTarget(),'factor')
  form.connectReady = true
  assert.equal(form.activeErrorTarget(),'environment')
  assert.ok(login.indexOf("this.inlineError('direct')") < login.indexOf("label: this.reading ? '正在连接…'"))
  assert.match(login,/inlineError\('direct'\)\s+PrimaryButton\(/)
  for (const target of ['clerk','browser','session','factor']) {
    assert.match(login,new RegExp("inlineError\\('"+target+"'\\)\\s+(?:Primary)?Button\\("))
  }
  for (const field of ['issuer','clientId','clerkSession','clerkEmail','clerkCode','clerkPassword',
    'clerkSecondFactorCode','relayAddress','keyText']) {
    const handler = login.split('.onChange(').slice(1).map(s=>s.split('})')[0])
      .find(s=>s.includes('this.'+field+' = v'))
    assert.ok(handler?.includes("this.error = ''"),field)
  }
})

test('question selection keeps wire values out of custom inputs and preserves exact option strings', () => {
  const card = source('components/QuestionCard')
  const QuestionCard = controller('class QuestionCard {\n'+card.slice(card.indexOf('  aboutToAppear()'),
    card.indexOf('  build()'))+'}', 'QuestionCard', {canAnswer,buildAnswers})
  const request = {live:true,questions:[
    {id:'one',initialAnswer:' raw ',options:[{label:'Shown',value:' raw '},{label:'Other'}]},
    {id:'two',initialAnswer:'free',options:[]}
  ]}
  const q = Object.assign(new QuestionCard(),{request})
  q.aboutToAppear()
  assert.deepEqual(q.custom,['','free'])
  assert.deepEqual(buildAnswers(request,q.answers()),{one:' raw ',two:'free'})
  q.editAnswer(0,'typed')
  assert.deepEqual(q.selected[0],[])
  assert.equal(q.answers()[0],'typed')
  q.selectOption(0,1)
  assert.equal(q.custom[0],'')
  assert.equal(q.answers()[0],'Other')
  q.selectOption(0,0)
  assert.equal(q.custom[0],'')
  assert.equal(q.answers()[0],' raw ')
  assert.match(card,/TextArea\(\{ text: this.custom\[i\]/)
  assert.match(card,/color: this.checked\(i, index\) \? ACCENT : OUTLINE/)
})

test('notification denial, Push Kit failure and timestamped success are distinct', async () => {
  const view = connected()
  view.getUIContext = () => ({getHostContext:()=>({})})
  let enabled = false, requests = 0, attempts = 0
  notificationManager.isNotificationEnabled = async()=>enabled
  notificationManager.requestEnableNotification = async()=>{ requests++ }
  pushService.getToken = async()=>{attempts++;throw new Error('unavailable')}
  await view.enablePush()
  assert.equal(view.pushInfo,'通知权限被拒绝（系统设置中开启）')
  assert.equal(attempts,0)
  enabled = true
  await view.enablePush()
  assert.equal(requests,1)
  assert.equal(view.pushInfo,'Push Kit 令牌获取失败（检查签名/AGC/relay.py）')
  enabled = false
  notificationManager.requestEnableNotification = async()=>{enabled=true}
  pushService.getToken = async()=> 'fixture'
  await view.enablePush()
  assert.match(view.pushInfo,/已获取 Push Kit 令牌 · .*\d/)
  assert.ok(!view.pushInfo.includes('fixture'))
  assert.equal(view.pushBusy,false)
})

test('expired environment stops polling and reconnect retains saved public configuration', async () => {
  const view = connected()
  const saved = {origin:'https://relay.test',environments:[{environmentId:'lab',label:'Lab'}]}
  Object.assign(view,{saved,relayAddress:saved.origin,issuer:'https://issuer.test',clientId:'public',
    connectReady:true,verifiedSession:'fixture',relay:{connectWithSession:async()=>({}),getSigner(){},resetTokenCache(){}}})
  const client = await view.environmentClient('lab',view.epoch)
  view.api = client
  view.startPolling()
  client.address.onExpired()
  assert.equal(view.clock,-1)
  assert.equal(view.sessionExpired,true)
  view.reconnectEnvironment()
  assert.equal(view.isConnected,false)
  assert.equal(view.connectMode,true)
  assert.equal(view.sessionExpired,false)
  assert.equal(view.saved,saved)
  assert.equal(view.relayAddress,saved.origin)
  assert.equal(view.issuer,'https://issuer.test')
  assert.equal(view.clientId,'public')
  assert.equal(view.verifiedSession,'')
  client.address.onExpired()
  assert.equal(view.sessionExpired,false)
})

test('pending thread waits for navigation and fetches on first open', async () => {
  const view = connected()
  view.navigationReady = false
  view.pendingThreadId = 'b'
  view.api.detail = async id=>({...detail(id),title:'Deep link',status:'running',activeRunId:'r'})
  view.onPendingThreadChange()
  assert.equal(view.pendingThreadId,'b')
  assert.deepEqual(view.pathStack.names,[])
  view.navigationReady = true
  view.openPendingThreadIfReady()
  await tick()
  assert.equal(view.pendingThreadId,'')
  assert.equal(view.timeline.messages[0].id,'b')
  assert.equal(view.current.title,'Deep link')
  assert.equal(view.current.activeRunId,'r')
  view.updateInbox([{id:'b',title:'stale',updatedAt:'date',status:'idle',pendingRuntimeRequest:{}}])
  await view.refresh()
  assert.equal(view.inbox.running[0].status,'running')
  assert.equal(view.inbox.pending[0].title,'Deep link')
  assert.equal(view.threads[0].updatedAt,'date')
  assert.deepEqual(view.pathStack.names,['chat'])
})

test('A then B ignores late details, shell completion, scroll and old subscription', async t => {
  t.mock.timers.enable({apis:['setTimeout']})
  const a = Promise.withResolvers(), b = Promise.withResolvers(), shell = Promise.withResolvers()
  const view = connected({detail:id=>id==='a'?a.promise:b.promise, list:()=>shell.promise})
  const watched = []
  view.clock = 1
  view.live = {stop(){},watch:(_,id)=>watched.push(id)}
  view.openThread({id:'a'})
  const oldInbox = view.refreshInbox()
  view.scheduleRefresh()
  view.draft = 'keep A'
  view.openThread({id:'b'})
  b.resolve(detail('b'))
  await tick()
  a.resolve({...detail('a'),approvals:[{}],activeRunId:'old'})
  shell.resolve({threads:[{id:'old'}]})
  await oldInbox
  await tick()
  t.mock.timers.tick(400)
  assert.deepEqual(watched,['b'])
  assert.deepEqual(view.pathStack.names,['chat'])
  assert.equal(view.timeline.messages[0].id,'b')
  assert.equal(view.current.activeRunId,undefined)
  assert.deepEqual(view.approvals,[])
  assert.deepEqual(view.threads,[])
  assert.equal(view.draft,'')
  assert.equal(view.drafts.get('a'),'keep A')
})

test('split Back removes the first destination and leaves the inbox connected with the draft retained', async () => {
  const view = connected()
  view.splitView = true
  view.openThread({id:'a'})
  await tick()
  view.draft = 'unsent'
  view.leaveChat()
  assert.equal(view.onBackPress(), true)
  assert.equal(view.pathStack.size(), 0)
  assert.equal(view.current, undefined)
  assert.equal(view.isConnected, true)
  view.openSettings()
  assert.equal(view.onBackPress(), true)
  assert.equal(view.pathStack.size(), 0)
  view.openThread({id:'a'})
  assert.equal(view.draft, 'unsent')
  view.splitView = false
  assert.equal(view.onBackPress(), false)
  assert.deepEqual(view.pathStack.names, ['chat'])
})

function chatBack(view) {
  const chat = source('components/ChatView').replaceAll('\r\n','\n')
  assert.ok(chat.includes('.onBackPressed(() => this.handleBack())'))
  assert.match(chat, /if \(!this\.handleBack\(\)\) \{\s*this\.popChat\(\)/)
  const [, body] = chat.match(/private handleBack\(\): boolean \{([\s\S]+?)\n  \}/)
  return Function(body).call(view)
}

test('Back during settings, approval, answer or archive keeps command completion and refreshes the inbox', async () => {
  for (const command of ['setting','approval','answer','archive']) {
    const pending = Promise.withResolvers()
    const wait = () => pending.promise
    const thread = {id:'a'}
    let lists = 0
    const view = connected({setThreadSetting:wait,decide:wait,answer:wait,archiveThread:wait,
      async list() {lists++;return {threads:[thread]}}})
    view.splitView = true
    view.updateInbox([thread])
    view.openThread(thread)
    await tick()
    view.draft = 'keep draft'
    view.approvals = [{requestId:'approval'}]
    view.inputs = [{requestId:'answer'}]
    const job = command === 'setting' ? view.changeSetting('a',{interactionMode:'plan'}) :
      command === 'approval' ? view.submit(view.approvals[0],'accept',undefined,[],'a') :
      command === 'answer' ? view.submit(undefined,'',view.inputs[0],[],'a') : view.threadAction(thread,'archive')
    assert.equal(view.busy,true)
    assert.equal(chatBack(view),false)
    assert.equal(view.current,undefined)
    assert.equal(view.drafts.get('a'),'keep draft')
    assert.equal(view.onBackPress(),true)
    assert.equal(view.pathStack.size(),0)
    pending.resolve()
    await job
    await tick()
    assert.equal(view.busy,false)
    assert.equal(lists,1)
    assert.equal(view.current,undefined)
  }
})

test('chat and split Back guard dispatch and unconfirmed sends until settled or discarded', async () => {
  const ack = Promise.withResolvers()
  let lost = false
  const view = connected({send:()=>ack.promise,unconfirmedText:()=>lost?'draft':'',discard:()=>{lost=false}})
  view.splitView = true
  view.openThread({id:'a'})
  view.draft = 'draft'
  const job = view.submit()
  assert.equal(chatBack(view),true)
  assert.equal(view.onBackPress(),true)
  assert.equal(view.pathStack.size(),1)
  lost = true
  ack.reject(new Error('lost'))
  await job
  assert.equal(view.sending,false)
  assert.equal(view.unconfirmed,true)
  assert.equal(chatBack(view),true)
  assert.equal(view.onBackPress(),true)
  assert.equal(view.pathStack.size(),1)
  view.discardMessage()
  assert.equal(chatBack(view),false)
  assert.equal(view.onBackPress(),true)
  assert.equal(view.pathStack.size(),0)
})

test('background dispatch settles on ACK or offers per-thread retry and discard after lost ACK', async t => {
  t.mock.timers.enable({apis:['setTimeout','setInterval']})
  mockNetwork(true)
  let ack = Promise.withResolvers(), pending, reads = 0, cancels = 0
  const sent = []
  const view = connected({
    detail:async id=>{reads++;return detail(id)},
    cancelPending(){cancels++},
    unconfirmedText:id=>id==='a'?pending:undefined,
    discard:id=>{assert.equal(id,'a');pending=undefined},
    async send(thread,text) {
      sent.push(text)
      try {await ack.promise; pending=undefined} catch (e) {pending=text;throw e}
    }
  })
  view.openThread({id:'a'})
  view.draft = 'one'
  let job = view.submit()
  view.onPageHide()
  assert.equal(view.busy,true)
  assert.equal(cancels,0)
  ack.resolve()
  await job
  assert.equal(view.draft,'')
  assert.equal(view.busy,false)
  view.onPageShow()
  ack = Promise.withResolvers()
  view.draft = 'two'
  job = view.submit()
  view.onPageHide()
  ack.reject(new Error('lost'))
  await job
  view.onPageShow()
  assert.equal(view.unconfirmed,true)
  assert.equal(view.error,'')
  view.openThread({id:'b'})
  assert.equal(view.unconfirmed,false)
  view.openThread({id:'a'})
  assert.equal(view.unconfirmed,true)
  view.draft = 'edited'
  await view.submit(undefined,'',undefined,[],'',true)
  assert.deepEqual(sent,['one','two','two'])
  assert.equal(view.draft,'edited')
  const before = reads
  view.discardMessage()
  assert.equal(reads,before+1)
  assert.equal(view.unconfirmed,false)
  assert.equal(view.draft,'edited')
  assert.equal(pending,undefined)
  view.onPageHide()
})

test('failed send survives switching threads and late success preserves replacement text', async () => {
  const view = connected({send:async()=>{throw new Error('offline')}})
  view.openThread({id:'a'})
  view.draft = '  keep me  '
  await view.submit()
  assert.equal(view.error,'offline')
  view.openThread({id:'b'})
  view.openThread({id:'a'})
  assert.equal(view.draft,'  keep me  ')
  const sent = Promise.withResolvers()
  view.api.send = () => sent.promise
  const job = view.submit()
  view.draft = 'replacement'
  sent.resolve()
  await job
  assert.equal(view.draft,'replacement')
})

test('stale dialog, changed prompt, and double taps cannot submit another approval', async () => {
  const ack = Promise.withResolvers()
  let submissions = 0
  const view = connected({decide:()=>{ submissions++; return ack.promise }})
  const item = {requestId:'r',prompt:'confirm'}
  view.current = {id:'b'}
  view.approvals = [item]
  const approve = (owner, card=item) => view.submit(card,'accept',undefined,[],owner)
  await approve('a')
  await approve('b',{...item,prompt:'old'})
  assert.equal(submissions,0)
  const first = approve('b')
  await approve('b')
  ack.resolve()
  await first
  await approve('b')
  assert.equal(submissions,1)
})

test('clear filters resets both search and chip without fetching or losing the inbox', () => {
  const view = connected()
  view.filter = '待处理'
  view.query = 'missing'
  const rows = [{title:'one'},{title:'two',pendingRuntimeRequest:{}}]
  view.updateInbox(rows)
  assert.deepEqual(filteredThreads(view),[])
  view.clearFilters()
  assert.equal(view.filter,'全部')
  assert.equal(view.query,'')
  assert.deepEqual(filteredThreads(view),rows)
  assert.equal(filteredThreads(view, '待处理').length,1)
})

test('day labels follow the local calendar through midnight, month and year boundaries', t => {
  const local = (month,day,hour=12)=>new Date(2026,month,day,hour,5)
  t.mock.timers.enable({apis:['Date'],now:local(11,31,23).getTime()})
  const history = new MessageWindow()
  const data = [local(-1,30),local(0,2),local(11,30),local(11,31,0),null,local(11,31,1)]
    .map((date,id)=>({id:String(id),createdAt:date?.toISOString() ?? 'bad'}))
  const rows = history.update(data,true)
  assert.deepEqual(rows.map(row=>row.dayLabel),['2025-12-30','01-02','昨天','今天','',''])
  assert.equal(messageTime(data[3].createdAt),'00:05')
  t.mock.timers.tick(3600000)
  const next = history.update(data,false)
  assert.deepEqual(next.map(row=>row.dayLabel),['2025-12-30','2026-01-02','2026-12-30','昨天','',''])
  assert.notEqual(next[3].key,rows[3].key)
  assert.equal(next[5],rows[5])
})

test('loading earlier pages moves a same-day separator to the new first row', () => {
  const history = new MessageWindow()
  const data = messages(81).map(row=>({...row,createdAt:new Date().toISOString()}))
  const first = history.update(data,true)
  assert.equal(first[0].dayLabel,'今天')
  const all = history.earlier()
  assert.equal(all[0].dayLabel,'今天')
  assert.equal(all[1].dayLabel,'')
  assert.notEqual(first[0].key,all[1].key)
  assert.equal(first[1],all[2])
})

test('chat labels keep spoken actions consistent with visible priorities and connection state', () => {
  assert.equal(latestAction(0,0),'回到最新')
  assert.equal(latestAction(0,2),'查看待审批 · 2')
  assert.equal(latestAction(1,2),'查看问题 · 1')
  assert.equal(latestAction(1,2,false),'查看问题')
  assert.match(connectionDescription('实时'),/已连接/)
  assert.match(connectionDescription('重连中'),/重连中/)
  assert.match(connectionDescription('轮询'),/七秒/)
})

test('message search skips empty and whitespace queries and returns an empty counter for misses', () => {
  for (const query of ['', ' \t ', 'missing']) {
    const hits = findMessageHits(messages(81),query)
    assert.deepEqual(hits,[])
    assert.deepEqual(selectMessageHit(hits,-1),{id:'',position:0,count:0})
  }
})

test('message search is case insensitive, literal and counts messages newest first', () => {
  const rows = messages(4)
  rows[0].text = 'A.B a.b'
  rows[1].text = 'axb'
  rows[3].role = 'assistant'
  rows[3].text = '代码\nA.b'
  assert.deepEqual(findMessageHits(rows,' a.B '),[{id:'3',index:3},{id:'0',index:0}])
  assert.deepEqual(findMessageHits(rows,'代码'),[{id:'3',index:3}])
})

test('message search wraps in both directions including a single result', () => {
  const hits = findMessageHits(messages(3),'row')
  assert.deepEqual(selectMessageHit(hits,-1),{id:'0',position:3,count:3})
  assert.deepEqual(selectMessageHit(hits,3),{id:'2',position:1,count:3})
  assert.deepEqual(selectMessageHit(hits.slice(1,2),1),{id:'1',position:1,count:1})
})

test('search expands enough 80-row pages and accounts for the optional load-earlier item', () => {
  const history = new MessageWindow()
  const rows = history.update(messages(321),true)
  const hits = history.search('row')
  assert.equal(history.reveal(hits[79]),rows)
  assert.equal(history.listIndex(hits[79]),1)
  assert.equal(history.reveal(hits[80]).length,160)
  assert.equal(history.listIndex(hits[80]),80)
  assert.equal(history.reveal(hits[319]).length,320)
  assert.equal(history.listIndex(hits[319]),1)
  assert.equal(history.reveal(hits[320]).length,321)
  assert.equal(history.listIndex(hits[320]),0)
  assert.equal(history.listIndex(hits[0]),320)
})

test('search scrolls to the final selection and preserves it during incoming messages', async t => {
  t.mock.timers.enable({apis:['setTimeout']})
  const rows = messages(241), calls = []
  rows[4].text = 'target'
  rows[201].text = 'TARGET'
  const view = connected({detail:async()=>({...detail('a'),messages:rows.slice()})})
  Object.assign(view,{current:{id:'a'},clock:1})
  Object.assign(view.timeline,{chatMounted:true,searchOpen:true,
    scroll:{scrollToIndex:(...args)=>calls.push(args),scrollEdge:()=>assert.fail('unexpected follow')}})
  await view.refresh(false)
  view.timeline.searchMessages('target')
  assert.deepEqual(view.timeline.selection,{id:'201',position:1,count:2})
  view.timeline.showMatch(1)
  assert.equal(view.timeline.messages.length,240)
  assert.equal(view.timeline.atEnd,false)
  rows.unshift({id:'before',text:'unrelated'})
  rows.push({id:'after',text:'target'})
  await view.refresh(false)
  t.mock.timers.tick(80)
  assert.deepEqual(view.timeline.selection,{id:'4',position:3,count:3})
  assert.deepEqual(calls,[[4,false,'start']])
  await view.refresh(false)
  t.mock.timers.tick(80)
  assert.equal(calls.length,1)
  rows[5].text = 'edited'
  await view.refresh(false)
  t.mock.timers.tick(80)
  assert.deepEqual(view.timeline.selection,{id:'after',position:1,count:2})
  assert.deepEqual(calls[1],[241,false,'start'])
})

test('clearing, closing and changing threads discard pending search jumps without touching inbox search', async t => {
  t.mock.timers.enable({apis:['setTimeout']})
  const view = connected()
  Object.assign(view,{current:{id:'a'},query:'inbox'})
  Object.assign(view.timeline,{chatMounted:true,searchOpen:true,
    scroll:{scrollToIndex:()=>assert.fail('stale jump')}})
  await view.refresh(false)
  view.timeline.searchMessages('a')
  view.timeline.searchMessages(' ')
  t.mock.timers.tick(80)
  assert.equal(view.timeline.selection.count,0)
  view.timeline.searchMessages('a')
  view.timeline.closeSearch()
  t.mock.timers.tick(80)
  assert.equal(view.timeline.searchOpen,false)
  view.timeline.searchOpen = true
  view.timeline.searchMessages('a')
  view.openThread({id:'b'})
  await tick()
  t.mock.timers.tick(80)
  assert.equal(view.timeline.searchText,'')
  assert.equal(view.timeline.selection.count,0)
  assert.equal(view.timeline.searchOpen,false)
  assert.equal(view.query,'inbox')
  assert.equal(view.timeline.messages[0].id,'b')
})

test('upward gestures cancel pending auto-scroll and sending preserves scrollback until explicit return',async t=>{
  t.mock.timers.enable({apis:['setTimeout']})
  let n = 81
  const calls = []
  const view = connected({detail:async()=>({...detail('t'),messages:messages(n)}),send:async()=>{}})
  Object.assign(view,{current:{id:'t'},clock:1})
  Object.assign(view.timeline,{chatMounted:true,scroll:{scrollEdge:(...args)=>calls.push(args)}})
  await view.refresh(false)
  t.mock.timers.tick(60)
  assert.deepEqual(calls,[['bottom']])
  n++
  await view.refresh(false)
  view.timeline.trackScroll(-10,ScrollSource.DRAG)
  t.mock.timers.tick(60)
  view.draft = 'hello'
  n++
  await view.submit()
  await tick()
  t.mock.timers.tick(100)
  assert.equal(view.timeline.atEnd,false)
  assert.equal(view.timeline.messages[0].id,'2')
  assert.equal(calls.length,1)
  view.timeline.jumpToLatest()
  for (const source of [ScrollSource.EDGE_EFFECT,ScrollSource.SCROLLER,ScrollSource.SCROLLER_ANIMATION]) {
    view.timeline.trackScroll(-5,source)
  }
  assert.equal(view.timeline.atEnd,true)
  n++
  await view.refresh(false)
  t.mock.timers.tick(60)
  assert.equal(calls.at(-1)[0],'bottom')
  assert.ok(calls.at(-1)[1].velocity>0)
  view.timeline.jumpToTop()
  assert.equal(view.timeline.atEnd,false)
  assert.deepEqual(calls.at(-1),['top'])
  await view.refresh(true)
  t.mock.timers.tick(60)
  assert.equal(calls.length,4)
})

test('layout changes cannot move a detached, switched or manually scrolled chat', t=>{
  t.mock.timers.enable({apis:['setTimeout']})
  const calls = []
  const view = connected()
  Object.assign(view,{current:{id:'a'},clock:1})
  Object.assign(view.timeline,{chatMounted:true,scroll:{scrollEdge:edge=>calls.push(edge)}})
  view.timeline.followLatest(false)
  view.current = {id:'b'}
  t.mock.timers.tick(60)
  view.timeline.followLatest(false)
  view.timeline.chatMounted = false
  t.mock.timers.tick(60)
  view.timeline.chatMounted = true
  view.timeline.trackScroll(-1,ScrollSource.FLING)
  view.timeline.followLatest(false)
  t.mock.timers.tick(60)
  assert.deepEqual(calls,[])
  view.timeline.atEnd = true
  view.timeline.followLatest(false)
  t.mock.timers.tick(60)
  assert.deepEqual(calls,['bottom'])
})

test('loading earlier messages cancels follow and preserves scrollback through a resize', t => {
  t.mock.timers.enable({apis:['setTimeout']})
  const timeline = new ChatTimeline(() => 'a', () => true, () => true)
  timeline.chatMounted = true
  timeline.scroll = {scrollEdge:()=>assert.fail('scrolled away from loaded history')}
  timeline.update(messages(81), 0, 0, false)
  assert.equal(timeline.hasEarlier, true)
  timeline.loadEarlier()
  timeline.resized()
  t.mock.timers.tick(100)
  assert.equal(timeline.hasEarlier, false)
  assert.equal(timeline.atEnd, false)
  assert.equal(timeline.messages[0].id, '0')
})

test('pending cards trigger follow once and resize does not replace a scheduled search jump', t => {
  t.mock.timers.enable({apis:['setTimeout']})
  const timeline = new ChatTimeline(() => 'a', () => true, () => true)
  const calls = []
  timeline.chatMounted = true
  timeline.scroll = {scrollEdge:edge=>calls.push(edge),scrollToIndex:index=>calls.push(index)}
  const rows = messages(3)
  timeline.update(rows, 0, 0, false)
  t.mock.timers.tick(60)
  timeline.update(rows, 0, 1, false)
  timeline.resized()
  t.mock.timers.tick(60)
  timeline.searchMessages('row 1')
  timeline.resized()
  t.mock.timers.tick(60)
  assert.deepEqual(calls, ['bottom','bottom',1])
})

test('message window handles empty, exact page, partial page and long histories', () => {
  const history = new MessageWindow()
  for (const n of [0,1,79,80,81,161,10000]) {
    const rows = history.update(messages(n),true)
    assert.equal(rows.length,Math.min(80,n))
    assert.equal(history.hasEarlier(),n>80)
    if (n) assert.equal(rows.at(-1).id,String(n-1))
  }
  history.update(messages(161),true)
  assert.equal(history.earlier()[0].id,'1')
  assert.equal(history.earlier().length,161)
  assert.equal(history.hasEarlier(),false)
  assert.deepEqual(history.update([],true),[])
  assert.deepEqual(history.earlier(),[])
})

test('scrollback keeps its anchor across streaming, prepends and return to latest', () => {
  const history = new MessageWindow()
  history.update(messages(240),true)
  const rows = history.earlier()
  const next = messages(241)
  next[239].text = 'x'.repeat(100000)
  next.unshift({id:'extra',text:'earlier'})
  const updated = history.update(next,false)
  assert.equal(updated[0],rows[0])
  assert.equal(updated.length,161)
  assert.equal(updated.at(-2).key,rows.at(-1).key)
  assert.equal(updated.at(-2),rows.at(-1))
  assert.equal(updated.at(-2).text,'x'.repeat(100000))
  assert.ok(updated.at(-2).key.length<20)
  assert.equal(history.update(next,true).length,80)
  assert.equal(history.update(messages(5),false).length,5)
})

test('stable row keys preserve delegated card expansion while streaming updates mutate text', () => {
  const history = new MessageWindow()
  const created = new Date().toISOString()
  const first = history.update([{ id:'delegated-1', role:'assistant', createdAt:created,
    text:'Delegated task "子任务" [completed] in child thread t3-thread://host/thread/abc:\n\n部分输出' }], true)
  const row = first[0]
  assert.equal(row.key,'delegated-1|今天')
  const expanded = new Map([[row.key,true]])
  const updated = history.update([{ id:'delegated-1', role:'assistant', createdAt:created,
    text:'Delegated task "子任务" [completed] in child thread t3-thread://host/thread/abc:\n\n完成输出',
    delegatedCompletion:{ status:'failed' } }], true)
  assert.equal(updated[0],row)
  assert.equal(updated[0].key,'delegated-1|今天')
  assert.equal(updated[0].text.endsWith('完成输出'),true)
  assert.equal(updated[0].delegatedCompletion.status,'failed')
  assert.equal(expanded.get(updated[0].key),true)
  assert.equal(delegatedSummary(updated[0].text, updated[0].delegatedCompletion).status,'子任务失败')
})

test('ChatTimeline detects in-place streaming text updates for follow-latest', t => {
  t.mock.timers.enable({apis:['setTimeout']})
  const timeline = new ChatTimeline(() => 'chat', () => true, () => true)
  const calls = []
  timeline.chatMounted = true
  timeline.scroll = { scrollEdge: edge => calls.push(edge), scrollToIndex: () => {} }
  const rows = messages(1)
  timeline.update(rows,0,0,false)
  t.mock.timers.tick(60)
  const first = timeline.messages[0]
  const next = [{ ...rows[0], text:'streamed delta' }]
  timeline.update(next,0,0,false)
  assert.equal(timeline.messages[0],first)
  assert.equal(timeline.messages[0].text,'streamed delta')
  t.mock.timers.tick(60)
  assert.deepEqual(calls,['bottom','bottom'])
})

function stubClerk(t, overrides = {}) {
  const original = {
    startSignIn: ClerkFrontendClient.prototype.startSignIn,
    sendEmailCode: ClerkFrontendClient.prototype.sendEmailCode,
    verifyEmailCode: ClerkFrontendClient.prototype.verifyEmailCode,
    verifyPassword: ClerkFrontendClient.prototype.verifyPassword,
    prepareSecondFactor: ClerkFrontendClient.prototype.prepareSecondFactor,
    verifySecondFactor: ClerkFrontendClient.prototype.verifySecondFactor,
    fetchRelayJwt: ClerkFrontendClient.prototype.fetchRelayJwt,
    checkReadiness: RelayClient.prototype.checkReadiness
  }
  const base = { signInId:'sia_test', status:'needs_first_factor', email:'user@example.test',
    clientToken:'client-token', supportsEmailCode:true, supportsPassword:true, requiresSecondFactor:false,
    secondFactors:[] }
  const calls = []
  ClerkFrontendClient.prototype.startSignIn = async function(email) {
    calls.push('start')
    return base
  }
  ClerkFrontendClient.prototype.sendEmailCode = async function(state) {
    calls.push('send')
    return { ...state }
  }
  ClerkFrontendClient.prototype.verifyEmailCode = async function(state, code) {
    calls.push('code')
    if (code === '000000') throw new Error('验证码错误或已过期，请重新输入或重新发送')
    if (code === '222222') {
      return { ...state, status:'needs_second_factor', requiresSecondFactor:true,
        secondFactors:['totp','email_code'] }
    }
    return { ...state, status:'complete', sessionId:'sess_test' }
  }
  ClerkFrontendClient.prototype.verifyPassword = async function(state, password) {
    calls.push('password')
    return { ...state, status:'complete', sessionId:'sess_password' }
  }
  ClerkFrontendClient.prototype.prepareSecondFactor = async function(state, strategy) {
    calls.push('prepare:' + strategy)
    return { ...state, secondFactors: state.secondFactors.length ? state.secondFactors : [strategy] }
  }
  ClerkFrontendClient.prototype.verifySecondFactor = async function(state, strategy, code) {
    calls.push('second:' + strategy + ':' + code)
    if (code === '000000') throw new Error('验证码错误或已过期，请重新输入或重新发送')
    return { ...state, status:'complete', requiresSecondFactor:false, sessionId:'sess_second' }
  }
  ClerkFrontendClient.prototype.fetchRelayJwt = async function(sessionId, clientToken) {
    calls.push('jwt:' + sessionId + ':' + clientToken)
    return 'relay.jwt.fixture'
  }
  RelayClient.prototype.checkReadiness = async function(token) {
    calls.push('relay:' + token)
    return [{ environmentId:'env_1', label:'Lab', linkedAt:'2026-01-01',
      endpoint:{ httpBaseUrl:'https://host.test', wsBaseUrl:'wss://host.test/ws', providerKind:'t3_relay' } }]
  }
  Object.assign(ClerkFrontendClient.prototype, overrides)
  t.after(() => {
    Object.assign(ClerkFrontendClient.prototype, {
      startSignIn: original.startSignIn, sendEmailCode: original.sendEmailCode,
      verifyEmailCode: original.verifyEmailCode, verifyPassword: original.verifyPassword,
      prepareSecondFactor: original.prepareSecondFactor, verifySecondFactor: original.verifySecondFactor,
      fetchRelayJwt: original.fetchRelayJwt
    })
    RelayClient.prototype.checkReadiness = original.checkReadiness
  })
  return calls
}

test('Clerk email sign-in reports wrong-code and 2FA failures and clears transient state', async t => {
  memoryPreferences([])
  const calls = stubClerk(t)
  const view = new Index()
  view.getUIContext = () => ({getHostContext:()=>({})})
  view.relayAddress = 'https://relay.example.test'
  view.clerkEmail = 'user@example.test'
  await view.sendClerkCode()
  assert.equal(view.clerkCodeSent, true)
  assert.equal(view.clerkState.signInId, 'sia_test')
  assert.equal(view.clerkUsePassword, false)
  view.clerkCode = '000000'
  await view.loginWithClerk()
  assert.equal(view.error, '验证码错误或已过期，请重新输入或重新发送')
  assert.equal(view.clerkCode, '')
  assert.equal(view.clerkEmail, 'user@example.test')
  assert.equal(view.clerkCodeSent, true)
  view.clerkCode = '222222'
  await view.loginWithClerk()
  assert.equal(view.error, '')
  assert.equal(view.clerkCode, '')
  assert.equal(view.clerkCodeSent, true)
  assert.equal(view.clerkSecondStage, true)
  assert.equal(view.clerkSecondFactorStrategy, 'totp')
  assert.equal(view.clerkSecondFactorPrepared, true)
  view.clerkUsePassword = true
  view.clerkPassword = 'secret'
  view.resetConnect()
  assert.equal(view.clerkEmail, '')
  assert.equal(view.clerkCode, '')
  assert.equal(view.clerkPassword, '')
  assert.equal(view.clerkUsePassword, false)
  assert.equal(view.clerkCodeSent, false)
  assert.equal(view.clerkState, undefined)
  assert.equal(view.clerkSecondStage, false)
  assert.equal(view.clerkSecondFactorStrategy, '')
  assert.equal(view.clerkSecondFactorCode, '')
  assert.equal(view.clerkSecondFactorPrepared, false)
  assert.deepEqual(calls, ['start','send','code','code'])
})

test('Clerk TOTP second factor completes login and clears second-stage state', async t => {
  memoryPreferences([])
  const calls = stubClerk(t)
  const view = new Index()
  view.getUIContext = () => ({getHostContext:()=>({})})
  view.relayAddress = 'https://relay.example.test'
  view.clerkEmail = 'user@example.test'
  await view.sendClerkCode()
  view.clerkCode = '222222'
  await view.loginWithClerk()
  assert.equal(view.clerkSecondStage, true)
  assert.equal(view.clerkSecondFactorStrategy, 'totp')
  assert.equal(view.clerkSecondFactorPrepared, true)
  assert.equal(view.clerkResendSeconds, 0)
  assert.equal(view.connectReady, false)
  view.clerkSecondFactorCode = '12345'
  await view.loginWithClerk()
  assert.equal(view.error, '请输入 6 位身份验证器验证码')
  view.clerkSecondFactorCode = '000000'
  await view.loginWithClerk()
  assert.equal(view.error, '验证码错误或已过期，请重新输入或重新发送')
  assert.equal(view.clerkSecondFactorCode, '')
  assert.equal(view.clerkSecondStage, true)
  view.clerkSecondFactorCode = '654321'
  await view.loginWithClerk()
  assert.equal(view.error, '')
  assert.equal(view.connectReady, true)
  assert.equal(view.verifiedSession, 'relay.jwt.fixture')
  assert.equal(view.clerkSecondStage, false)
  assert.equal(view.clerkSecondFactorStrategy, '')
  assert.equal(view.clerkSecondFactorCode, '')
  assert.equal(view.clerkSecondFactorPrepared, false)
  assert.deepEqual(calls, ['start','send','code','second:totp:000000','second:totp:654321',
    'jwt:sess_second:client-token','relay:relay.jwt.fixture'])
  view.resetConnect()
})

test('Clerk email second factor prepares, rate-limits resend and completes login', async t => {
  t.mock.timers.enable({apis:['setInterval','setTimeout']})
  memoryPreferences([])
  const calls = stubClerk(t)
  ClerkFrontendClient.prototype.verifyEmailCode = async function(state, code) {
    calls.push('code')
    return { ...state, status:'needs_second_factor', requiresSecondFactor:true,
      secondFactors:['email_code'] }
  }
  const view = new Index()
  view.getUIContext = () => ({getHostContext:()=>({})})
  view.relayAddress = 'https://relay.example.test'
  view.clerkEmail = 'user@example.test'
  await view.sendClerkCode()
  view.clerkCode = '123456'
  await view.loginWithClerk()
  assert.equal(view.clerkSecondStage, true)
  assert.equal(view.clerkSecondFactorStrategy, 'email_code')
  assert.equal(view.clerkSecondFactorPrepared, true)
  assert.equal(view.clerkResendSeconds, 60)
  assert.equal(view.error, '')
  await view.sendSecondFactorCode()
  assert.match(view.error, /60 秒后再重新发送/)
  t.mock.timers.tick(60000)
  assert.equal(view.clerkResendSeconds, 0)
  await view.sendSecondFactorCode()
  assert.equal(view.error, '')
  assert.equal(view.clerkResendSeconds, 60)
  view.clerkSecondFactorCode = '654321'
  await view.loginWithClerk()
  assert.equal(view.error, '')
  assert.equal(view.connectReady, true)
  assert.equal(view.clerkSecondStage, false)
  assert.equal(view.clerkResendSeconds, 0)
  assert.equal(view.resendTimer, -1)
  assert.deepEqual(calls, ['start','send','code','prepare:email_code','prepare:email_code',
    'second:email_code:654321','jwt:sess_second:client-token','relay:relay.jwt.fixture'])
  view.resetConnect()
})

test('unsupported second factor keeps login open and points to browser OAuth', async t => {
  memoryPreferences([])
  const calls = stubClerk(t)
  ClerkFrontendClient.prototype.verifyEmailCode = async function(state) {
    calls.push('code')
    return { ...state, status:'needs_second_factor', requiresSecondFactor:true, secondFactors:['webauthn'] }
  }
  const view = new Index()
  view.getUIContext = () => ({getHostContext:()=>({})})
  view.relayAddress = 'https://relay.example.test'
  view.clerkEmail = 'user@example.test'
  await view.sendClerkCode()
  view.clerkCode = '123456'
  await view.loginWithClerk()
  assert.equal(view.clerkSecondStage, true)
  assert.equal(view.clerkSecondFactorStrategy, '')
  assert.equal(view.clerkSecondFactorPrepared, false)
  assert.match(view.error, /两步验证方式暂不支持.*浏览器/)
  assert.equal(view.connectReady, false)
  view.clerkSecondFactorCode = '123456'
  await view.loginWithClerk()
  assert.match(view.error, /两步验证方式暂不支持.*浏览器/)
  assert.equal(view.clerkSecondStage, true)
  assert.deepEqual(calls, ['start','send','code'])
  view.resetConnect()
  assert.equal(view.clerkSecondStage, false)
})

test('Clerk code login fetches the JWT and synchronizes Relay environments', async t => {
  memoryPreferences([])
  const calls = stubClerk(t)
  const view = new Index()
  view.getUIContext = () => ({getHostContext:()=>({})})
  view.relayAddress = 'https://relay.example.test'
  view.clerkEmail = 'user@example.test'
  await view.sendClerkCode()
  view.clerkCode = '654321'
  await view.loginWithClerk()
  assert.equal(view.error, '')
  assert.equal(view.reading, false)
  assert.equal(view.connectReady, true)
  assert.equal(view.verifiedSession, 'relay.jwt.fixture')
  assert.deepEqual(calls, ['start','send','code','jwt:sess_test:client-token','relay:relay.jwt.fixture'])
  assert.deepEqual(view.saved, { origin:'https://relay.example.test', environments:[{environmentId:'env_1',label:'Lab'}] })
  assert.equal(view.clerkEmail, '')
  assert.equal(view.clerkCode, '')
  assert.equal(view.clerkCodeSent, false)
  assert.equal(view.clerkUsePassword, false)
  view.resetConnect()
  assert.equal(view.connectReady, false)
})

test('password mode signs in directly without sending an email code and persists the Relay URL', async t => {
  const values = memoryPreferences([])
  const calls = stubClerk(t)
  const view = new Index()
  view.getUIContext = () => ({getHostContext:()=>({})})
  view.relayAddress = 'Relay.Example.Test/'
  view.clerkEmail = 'user@example.test'
  view.clerkUsePassword = true
  view.clerkPassword = 'secret'
  await view.loginWithClerk()
  assert.equal(view.error, '')
  assert.equal(view.reading, false)
  assert.equal(view.connectReady, true)
  assert.equal(view.verifiedSession, 'relay.jwt.fixture')
  assert.deepEqual(calls, ['start','password','jwt:sess_password:client-token','relay:relay.jwt.fixture'])
  assert.equal(view.relayAddress, 'https://relay.example.test')
  assert.equal(JSON.parse(values.get('connect_public_config')).relay, 'https://relay.example.test')
  const fresh = new Index()
  fresh.getUIContext = () => ({getHostContext:()=>({})})
  await fresh.restoreConnect()
  assert.equal(fresh.relayAddress, 'https://relay.example.test')
  view.resetConnect()
})

test('unsupported login factors fail with clear guidance before verification', async t => {
  memoryPreferences([])
  const calls = stubClerk(t)
  ClerkFrontendClient.prototype.startSignIn = async function() {
    calls.push('start')
    return { signInId:'sia_none', status:'needs_first_factor', email:'user@example.test',
      supportsEmailCode:false, supportsPassword:false, requiresSecondFactor:false }
  }
  const view = new Index()
  view.getUIContext = () => ({getHostContext:()=>({})})
  view.relayAddress = 'https://relay.example.test'
  view.clerkEmail = 'user@example.test'
  view.clerkUsePassword = true
  view.clerkPassword = 'secret'
  await view.loginWithClerk()
  assert.equal(view.error, '该账号未启用密码登录，请改用邮箱验证码登录')
  assert.equal(view.connectReady, false)
  assert.deepEqual(calls, ['start'])
  view.resetConnect()
  view.clerkEmail = 'user@example.test'
  await view.sendClerkCode()
  assert.equal(view.error, '该账号未启用邮箱验证码登录，请改用密码登录')
  assert.equal(view.clerkCodeSent, false)
  assert.deepEqual(calls, ['start','start'])
})

test('resend countdown blocks the button for 60s, reuses the sign-in and clears its timer', async t => {
  t.mock.timers.enable({apis:['setInterval','setTimeout']})
  memoryPreferences([])
  const calls = stubClerk(t)
  const view = new Index()
  view.getUIContext = () => ({getHostContext:()=>({})})
  view.relayAddress = 'https://relay.example.test'
  view.clerkEmail = 'user@example.test'
  await view.sendClerkCode()
  assert.equal(view.clerkResendSeconds, 60)
  assert.notEqual(view.resendTimer, -1)
  await view.sendClerkCode()
  assert.match(view.error, /60 秒后再重新发送/)
  assert.deepEqual(calls, ['start','send'])
  t.mock.timers.tick(1000)
  assert.equal(view.clerkResendSeconds, 59)
  t.mock.timers.tick(59000)
  assert.equal(view.clerkResendSeconds, 0)
  assert.equal(view.resendTimer, -1)
  await view.sendClerkCode()
  assert.equal(view.clerkResendSeconds, 60)
  assert.equal(view.error, '')
  assert.deepEqual(calls, ['start','send','send'])
  view.onPageHide()
  assert.equal(view.resendTimer, -1)
  assert.equal(view.clerkResendSeconds, 0)
  await view.sendClerkCode()
  assert.notEqual(view.resendTimer, -1)
  view.resetConnect()
  assert.equal(view.resendTimer, -1)
  assert.equal(view.clerkResendSeconds, 0)
  assert.equal(view.clerkCodeSent, false)
})

test('Relay 401 refreshes the Clerk JWT from the active in-memory session and retries', async t => {
  memoryPreferences([])
  const calls = stubClerk(t)
  let jwtCount = 0
  ClerkFrontendClient.prototype.fetchRelayJwt = async function(sessionId, clientToken) {
    calls.push('jwt:' + sessionId + ':' + clientToken)
    jwtCount++
    return jwtCount === 1 ? 'expired.jwt' : 'fresh.jwt'
  }
  RelayClient.prototype.checkReadiness = async function(token) {
    calls.push('relay:' + token)
    if (token === 'expired.jwt') {
      throw new RelayError(401, {_tag:'RelayAuthInvalidError',code:'auth_invalid',reason:'invalid_bearer'}, 'Relay 认证失败')
    }
    return [{ environmentId:'env_1', label:'Lab', linkedAt:'2026-01-01',
      endpoint:{ httpBaseUrl:'https://host.test', wsBaseUrl:'wss://host.test/ws', providerKind:'t3_relay' } }]
  }
  const view = new Index()
  view.getUIContext = () => ({getHostContext:()=>({})})
  view.relayAddress = 'https://relay.example.test'
  view.clerkEmail = 'user@example.test'
  await view.sendClerkCode()
  view.clerkCode = '654321'
  await view.loginWithClerk()
  assert.equal(view.error, '')
  assert.equal(view.connectReady, true)
  assert.equal(view.verifiedSession, 'fresh.jwt')
  assert.deepEqual(calls, ['start','send','code','jwt:sess_test:client-token','relay:expired.jwt',
    'jwt:sess_test:client-token','relay:fresh.jwt'])
  view.resetConnect()
})

test('an expired Clerk JWT that cannot be refreshed reports Clerk login expired', async t => {
  memoryPreferences([])
  const calls = stubClerk(t)
  let jwtCount = 0
  ClerkFrontendClient.prototype.fetchRelayJwt = async function(sessionId, clientToken) {
    calls.push('jwt:' + sessionId)
    jwtCount++
    if (jwtCount === 1) return 'expired.jwt'
    throw new Error('Clerk session ended')
  }
  RelayClient.prototype.checkReadiness = async function(token) {
    calls.push('relay:' + token)
    throw new RelayError(401, {_tag:'RelayAuthInvalidError',code:'auth_invalid',reason:'invalid_bearer'}, 'Relay 认证失败')
  }
  const view = new Index()
  view.getUIContext = () => ({getHostContext:()=>({})})
  view.relayAddress = 'https://relay.example.test'
  view.clerkEmail = 'user@example.test'
  await view.sendClerkCode()
  view.clerkCode = '654321'
  await view.loginWithClerk()
  assert.equal(view.error, CLERK_SESSION_EXPIRED)
  assert.equal(view.connectReady, false)
  assert.equal(view.clerkState, undefined)
  assert.equal(view.clerkResendSeconds, 0)
  assert.deepEqual(calls, ['start','send','code','jwt:sess_test','relay:expired.jwt','jwt:sess_test'])
})

test('switching login mode clears Clerk transient state, jar, countdown and pending timer', async t => {
  t.mock.timers.enable({apis:['setInterval','setTimeout']})
  memoryPreferences([])
  const calls = stubClerk(t)
  const view = new Index()
  view.getUIContext = () => ({getHostContext:()=>({})})
  view.relayAddress = 'https://relay.example.test'
  view.clerkEmail = 'user@example.test'
  await view.sendClerkCode()
  const client = view.clerkClient
  let cleared = 0
  const original = client.clearSession.bind(client)
  client.clearSession = () => { cleared++; original() }
  view.clerkCode = '123456'
  view.switchClerkMode(true)
  assert.equal(cleared, 1)
  assert.equal(view.clerkClient, undefined)
  assert.equal(view.clerkUsePassword, true)
  assert.equal(view.clerkCodeSent, false)
  assert.equal(view.clerkCode, '')
  assert.equal(view.clerkPassword, '')
  assert.equal(view.clerkResendSeconds, 0)
  assert.equal(view.resendTimer, -1)
  assert.equal(view.clerkEmail, 'user@example.test')
  assert.deepEqual(calls, ['start','send'])
  view.resetConnect()
})

test('environment connect refreshes an expired JWT once before continuing', async t => {
  memoryPreferences([])
  const calls = stubClerk(t)
  let jwtCount = 0
  ClerkFrontendClient.prototype.fetchRelayJwt = async function(sessionId, clientToken) {
    calls.push('jwt:' + sessionId)
    jwtCount++
    return jwtCount === 1 ? 'expired.jwt' : 'fresh.jwt'
  }
  const originalConnect = RelayClient.prototype.connectWithSession
  t.after(() => { RelayClient.prototype.connectWithSession = originalConnect })
  let connectCount = 0
  RelayClient.prototype.connectWithSession = async function(id, token) {
    calls.push('connect:' + token)
    connectCount++
    if (token === 'expired.jwt') {
      throw new RelayError(401, {_tag:'RelayAuthInvalidError',code:'auth_invalid',reason:'invalid_bearer'}, 'Relay 认证失败')
    }
    return { environmentId:id, credential:'fixture', expiresAt:'2099-01-01',
      endpoint:{ httpBaseUrl:'https://host.test', wsBaseUrl:'wss://host.test/ws', providerKind:'t3_relay' } }
  }
  const view = new Index()
  view.getUIContext = () => ({getHostContext:()=>({})})
  view.relayAddress = 'https://relay.example.test'
  view.clerkEmail = 'user@example.test'
  await view.sendClerkCode()
  view.clerkCode = '654321'
  await view.loginWithClerk()
  assert.equal(view.connectReady, true)
  assert.equal(view.verifiedSession, 'expired.jwt')
  const client = await view.environmentClient('env_1', view.epoch)
  assert.equal(connectCount, 2)
  assert.ok(client)
  assert.equal(view.verifiedSession, 'fresh.jwt')
  assert.deepEqual(calls, ['start','send','code','jwt:sess_test','relay:expired.jwt',
    'connect:expired.jwt','jwt:sess_test','connect:fresh.jwt'])
  view.resetConnect()
})

test('question card toggles multi-select while keeping optional custom answers exclusive', () => {
  const card = source('components/QuestionCard')
  const QuestionCard = controller('class QuestionCard {\n'+card.slice(card.indexOf('  aboutToAppear()'),
    card.indexOf('  build()'))+'}', 'QuestionCard', {canAnswer,buildAnswers})
  const options = [{label:'A',value:' a '},{label:'B'}]
  const request = {live:true,questions:[
    {id:'required',multiSelect:true,required:true,minSelections:2,options},
    {id:'extra',multiSelect:true,options}
  ]}
  const q = Object.assign(new QuestionCard(),{request})
  q.aboutToAppear()
  assert.equal(q.ready(),false)
  q.selectOption(0,0)
  assert.equal(q.ready(),false)
  q.selectOption(0,1)
  assert.equal(q.ready(),true)
  assert.deepEqual(q.answers(),[[' a ','B'],[]])
  q.selectOption(1,1)
  q.editAnswer(1,'custom')
  assert.deepEqual(q.answers(),[[' a ','B'],'custom'])
  q.selectOption(1,0)
  assert.deepEqual(q.answers()[1],[' a '])
  q.selectOption(0,1)
  assert.equal(q.ready(),false)
  assert.match(card,/请在电脑端打开并回复/)
})

test('composer uses provider effort keys from current and recent selections, including after a reset', () => {
  const src = source('components/ComposerSettings')
  const Composer = controller('class Composer {\n'+src.slice(src.indexOf('  private snapshot'),
    src.indexOf('  @Builder'))+'}', 'Composer', {modelEffort,withEffort})
  for (const [instanceId,model,id,level] of [['antigravity','gemini-3-pro','thought_level','HIGH'],
    ['pi','openai/gpt-5','thinking','high']]) {
    const base = {instanceId,model,options:[{id,value:level},{id:'fast',value:false}]}
    const defaultModel = withEffort(base,'')
    const applied = []
    const ui = Object.assign(new Composer(),{owner:'t',threadId:'t',model:defaultModel,
      models:[base,{...base,instanceId:'other',options:{reasoningEffort:'max'}}],
      change:(_,setting)=>applied.push(setting.modelSelection)})
    ui.original = ui.snapshot()
    assert.deepEqual(ui.efforts(),['',level])
    ui.changeEffort(level)
    assert.deepEqual(applied[0].options,[{id:'fast',value:false},{id,value:level}])
    assert.equal(modelEffort(applied[0]),level)
  }
})

test('composer confirms full access, rejects stale sheets, and scopes effort choices to the selected provider', () => {
  const src = source('components/ComposerSettings')
  const Composer = controller('class Composer {\n'+src.slice(src.indexOf('  private snapshot'),
    src.indexOf('  @Builder'))+'}', 'Composer', {modelEffort})
  const model = {instanceId:'codex',model:'test',options:{reasoningEffort:'high'}}
  const changes = []
  let dialog
  const ui = Object.assign(new Composer(),{owner:'a',threadId:'a',runtime:'auto',model,
    models:[model,{...model,options:{reasoningEffort:'ultra'}},{...model,instanceId:'other',options:{effort:'max'}}],
    change:(id,setting)=>changes.push([id,setting]),getUIContext:()=>({showAlertDialog:d=>{dialog=d}})})
  ui.original = ui.snapshot()
  assert.equal(ui.distinctModels().length,2)
  assert.ok(ui.efforts().includes('ultra'))
  assert.ok(!ui.efforts().includes('max'))
  ui.changeMode('full-access')
  assert.equal(changes.length,0)
  ui.threadId = 'b'
  dialog.secondaryButton.action()
  assert.equal(changes.length,0)
  ui.threadId = 'a'
  ui.changeMode('full-access')
  dialog.secondaryButton.action()
  assert.deepEqual(changes,[['a',{runtimeMode:'full-access'}]])
  ui.runtime = 'approval-required'
  ui.changeMode('auto')
  assert.equal(changes.length,1)
})

test('setting change uses current thread only and refreshes detail and shell row after acknowledgment', async () => {
  const calls = []
  const view = connected({setThreadSetting:async(id,setting)=>calls.push([id,setting]),
    detail:async id=>({...detail(id),interactionMode:'plan',runtimeMode:'auto',
      activity:{...emptyActivity(),failure:'运行失败'}})})
  const thread = {id:'a',interactionMode:'default',runtimeMode:'approval-required'}
  view.updateInbox([thread])
  view.current = thread
  await view.changeSetting('b',{interactionMode:'plan'})
  view.offline = true
  await view.changeSetting('a',{interactionMode:'plan'})
  view.offline = false
  await view.changeSetting('a',{interactionMode:'plan'})
  await tick()
  assert.deepEqual(calls,[['a',{interactionMode:'plan'}]])
  assert.equal(view.current.interactionMode,'plan')
  assert.equal(view.threads[0].runtimeMode,'auto')
  assert.equal(view.activity.failure,'运行失败')
  view.leaveChat()
  assert.deepEqual(view.activity,emptyActivity())
})

test('attachment-only observed rows preserve identity across file metadata updates and search', () => {
  const window = new MessageWindow()
  const original = {id:'f',role:'user',attachments:[{name:'one'}]}
  const [row] = window.update([original],true)
  assert.equal(row.text,'')
  assert.deepEqual(window.search('missing'),[])
  const [next] = window.update([{...original,attachments:[{name:'two'}]}],true)
  assert.equal(next,row)
  assert.equal(next.attachments[0].name,'two')
  window.update([{...original,attachments:[]}],true)
  assert.deepEqual(row.attachments,[])
})

test('environment switch retains public configuration and connects only after fresh membership validation', async t => {
  stubClerk(t)
  const environments = [{environmentId:'old',label:'Old'},{environmentId:'env_1',label:'Lab'}]
  for (const scenario of ['ok','removed','different relay']) {
    const view = connected()
    const saved = {origin:'https://relay.test',environments}
    Object.assign(view,{saved,environmentId:'old',relayAddress:saved.origin,issuer:'https://issuer.test',
      clientId:'public',pendingThreadId:'stale'})
    assert.equal(view.environmentLabel(),'Old')
    view.switchEnvironment('unknown')
    view.switchEnvironment('old')
    assert.equal(view.isConnected,true)
    view.switchEnvironment('env_1')
    assert.equal(view.isConnected,false)
    assert.equal(view.connectMode,true)
    assert.equal(view.saved,saved)
    assert.equal(view.pendingThreadId,'')
    assert.equal(view.relayAddress,saved.origin)
    assert.equal(view.issuer,'https://issuer.test')
    assert.equal(view.clientId,'public')
    const targets = []
    view.connect = async id=>targets.push(id)
    if (scenario==='different relay') view.relayAddress='https://elsewhere.test'
    RelayClient.prototype.checkReadiness = async()=>scenario==='removed'?[]:environments
    await view.checkConnect(undefined,'','fixture')
    assert.deepEqual(targets,scenario==='ok'?['env_1']:[])
    if (scenario!=='ok') assert.match(view.error,/不可用/)
    view.resetConnect()
  }
})

test('badges ignore filters, clear only opened requests and re-count a new request on the same thread', async t => {
  const previous = globalThis.canIUse
  t.after(()=>{globalThis.canIUse=previous;delete notificationManager.setBadgeNumber})
  const calls = []
  notificationManager.setBadgeNumber = async count=>calls.push(count)
  globalThis.canIUse = cap=>cap==='SystemCapability.Notification.Notification'
  const view = connected({decide:async()=>{}})
  const rows = ['a','b'].map(id=>({id,pendingRuntimeRequest:{id:'req-'+id}}))
  view.query = 'hidden'
  view.applyShell({threads:rows})
  await view.badgeWrite
  assert.equal(view.inbox.pending.length,0)
  view.openThread(rows[0])
  await tick()
  await view.badgeWrite
  assert.deepEqual(calls,[2,1])
  const approval = {requestId:'req-a'}
  view.approvals = [approval]
  await view.submit(approval,'accept',undefined,[],'a')
  await view.badgeWrite
  assert.deepEqual(calls,[2,1,1])
  view.leaveChat()
  view.applyShell({threads:rows})
  await view.badgeWrite
  assert.equal(calls.length,3)
  view.applyShell({threads:[{...rows[0],pendingRuntimeRequest:{id:'new'}},rows[1]]})
  await view.badgeWrite
  assert.equal(calls.at(-1),2)
  view.disconnect()
  await view.badgeWrite
  assert.equal(calls.at(-1),0)
})

test('sync failure banner exposes retry and clears after a successful refresh', async () => {
  let fail = true
  const view = connected({list: async()=>{
    if (fail) throw new Error('网络不可用')
    return {threads:[{id:'t1',title:'恢复会话',updatedAt:'date',status:'idle'}]}
  }})
  view.updateInbox([])
  await view.refresh(true)
  assert.equal(view.error,'同步失败 · 网络不可用')
  assert.equal(isSyncError(view.error),true)
  assert.equal(view.listRefreshing,false)
  fail = false
  await view.refresh(true)
  assert.equal(view.error,'')
  assert.equal(view.threads.length,1)
  assert.equal(view.listRefreshing,false)
  const inbox = source('components/InboxView')
  const chat = source('components/ChatView')
  assert.match(inbox, /if \(isSyncError\(this\.error\)\)/)
  assert.match(chat, /if \(isSyncError\(this\.error\)\)/)
  assert.match(inbox, /accessibilityText\('重试同步会话列表'\)/)
  assert.match(chat, /accessibilityText\('重试同步当前会话'\)/)
})

test('long-press copy on prose and tables uses the same chat feedback toast', () => {
  const md = source('components/MarkdownView')
  assert.match(md, /\.onCopy\(\(\) => this\.copied\('已复制'\)\)/)
  assert.match(md, /\.onCopy\(\(\) => this\.copied\('代码已复制'\)\)/)
  assert.match(source('components/ChatView'), /copied: \(message: string\) => this\.copied\(message\)/)
  assert.match(source('pages/Index'), /copied: \(message: string\) => this\.toast\(message\)/)
})

test('unavailable badge API, permission failure and a later retry never interrupt shell updates', async t => {
  const previous = globalThis.canIUse
  t.after(()=>{globalThis.canIUse=previous;delete notificationManager.setBadgeNumber})
  const view = connected()
  let calls = 0
  notificationManager.setBadgeNumber = async()=>{if (++calls===1) throw new Error('denied')}
  globalThis.canIUse = ()=>false
  view.applyShell({threads:[]})
  await view.badgeWrite
  assert.equal(calls,0)
  globalThis.canIUse = ()=>true
  const shell = {threads:[{id:'t',pendingRuntimeRequest:{id:'p'}}]}
  view.applyShell(shell)
  await view.badgeWrite
  assert.equal(view.inbox.pending.length,1)
  view.applyShell(shell)
  await view.badgeWrite
  assert.equal(calls,2)
})

function directFixture() {
  const origin = 'https://saved.test'
  const values = memoryPreferences([])
  const assets = new Map()
  const alias = query => new TextDecoder().decode(query.get(asset.Tag.ALIAS))
  asset.remove = async query => { assets.delete(alias(query)) }
  asset.add = async record => { assets.set(alias(record), record) }
  asset.query = async query => assets.has(alias(query)) ? [assets.get(alias(query))] : []
  const page = () => Object.assign(new Index(), {getUIContext:()=>({getHostContext:()=>({})})})
  const first = page()
  first.address = origin
  first.keyText = 'synthetic-test-value'
  return {first,page,origin,values,assets}
}

test('direct login saves the asset, restores without filling the field, and disconnect retains history', async () => {
  const {first,page,origin,values,assets} = directFixture()
  await first.connect()
  await first.hostWrite
  const fresh = page()
  await fresh.restoreConnect()
  assert.equal(values.get('saved_direct_origin'),origin)
  assert.ok(assets.has('t3_direct_token'))
  assert.equal(JSON.stringify([...values]).includes('synthetic-test-value'),false)
  assert.equal(fresh.isConnected,true)
  assert.equal(fresh.api.getOrigin(),origin)
  assert.equal(fresh.api.usedFixture,true)
  assert.equal(fresh.keyText,'')
  await fresh.hostWrite
  const history = values.get('host_profiles')
  fresh.disconnect()
  await tick()
  assert.equal(assets.size,0)
  assert.equal(values.get('saved_direct_origin'),'')
  assert.equal(values.get('host_profiles'),history)
  const next = page()
  await next.restoreConnect()
  assert.equal(next.isConnected,false)
  assert.equal(next.address,origin)
})

for (const status of [401,403]) {
  test('automatic direct HTTP '+status+' invalidates the credential only', async t => {
    const {first,page,values,assets} = directFixture()
    await first.connect()
    t.mock.method(DirectClient.prototype,'list',async () => { throw new DirectHttpError(status) })
    const fresh = page()
    await fresh.restoreConnect()
    assert.equal(fresh.error,'上次连接已失效，请重新连接')
    assert.equal(fresh.isConnected,false)
    assert.equal(values.get('saved_direct_origin'),'')
    assert.equal(assets.size,0)
    assert.ok(values.get('host_profiles'))
  })
}

test('transient direct failure preserves encrypted session for same-host retry', async t => {
  const {first,page,origin,values,assets} = directFixture()
  await first.connect()
  const list = t.mock.method(DirectClient.prototype,'list',async () => { throw new Error('offline') })
  const fresh = page()
  await fresh.restoreConnect()
  assert.equal(fresh.isConnected,false)
  assert.equal(fresh.address,origin)
  assert.equal(fresh.retryOrigin,origin)
  assert.equal(values.get('saved_direct_origin'),origin)
  assert.equal(assets.size,1)
  list.mock.restore()
  await fresh.restoreDirect({},true)
  assert.equal(fresh.isConnected,true)
})

test('editing during asset lookup and cancellation during shell fetch supersede restore', async t => {
  const {first,page,assets} = directFixture()
  await first.connect()
  const gate = Promise.withResolvers()
  const query = asset.query
  asset.query = async request => { await gate.promise; return query(request) }
  const editing = page()
  const pending = editing.restoreConnect()
  await tick()
  editing.selectHost('https://different.test')
  gate.resolve()
  await pending
  assert.equal(editing.address,'https://different.test')
  assert.equal(editing.isConnected,false)
  const shell = Promise.withResolvers()
  t.mock.method(DirectClient.prototype,'list',()=>shell.promise)
  const fresh = page()
  const restoring = fresh.restoreConnect()
  await tick()
  assert.equal(fresh.restoringDirect,true)
  fresh.cancelDirectRestore()
  fresh.connectMode = true
  shell.reject(new DirectHttpError(401))
  await restoring
  assert.equal(fresh.connectMode,true)
  assert.equal(fresh.isConnected,false)
  assert.equal(fresh.reading,false)
  assert.equal(fresh.error,'')
  assert.equal(assets.size,1)
})

test('missing asset or unsafe origin never starts a connection', async () => {
  const {page,values,origin} = directFixture()
  for (const value of [origin,'http://unsafe.test','https://user@unsafe.test']) {
    values.set('saved_direct_origin',value)
    const fresh = page()
    await fresh.restoreConnect()
    assert.equal(fresh.isConnected,false)
  }
})

test('disconnect wins over a pending encrypted write', async () => {
  const {first,values,assets} = directFixture()
  const gate = Promise.withResolvers()
  const add = asset.add
  asset.add = async record => { await gate.promise; await add(record) }
  await first.connect()
  first.disconnect()
  gate.resolve()
  await tick()
  assert.equal(values.get('saved_direct_origin'),'')
  assert.equal(assets.size,0)
})
