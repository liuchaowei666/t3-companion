// Run the application's actual ArkTS helpers with Node's TypeScript eraser.
// Only OS boundaries are faked. No credentials, network, or device required.
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { load } from './arkts.mjs'
import { readFileSync } from 'node:fs'
import { randomBytes, randomUUID, createHash, generateKeyPairSync, sign, verify } from 'node:crypto'

const sockets = []
class Socket {
  frames = []
  handlers = {}
  on(event, fn) { this.handlers[event] = fn }
  off(event) { delete this.handlers[event] }
  async connect(url, options) { this.url = url; this.options = options; this.handlers.open(); return true }
  async send(data) { this.frames.push(JSON.parse(data)); return true }
  message(data) { this.handlers.message(null, JSON.stringify(data)) }
  async close() { this.closed = true }
}
const http = { RequestMethod: { POST: 'POST', GET: 'GET' }, HttpDataType: { STRING: 1 } }
const webSocket = { createWebSocket() { const socket = new Socket(); sockets.push(socket); return socket } }
const util = {
  TextEncoder: class { encodeInto(value) { return new TextEncoder().encode(value) } },
  TextDecoder: { create: () => ({decodeToString: bytes => new TextDecoder().decode(bytes)}) },
  generateRandomUUID: randomUUID,
  Base64Helper: class { encodeToStringSync(bytes) { return Buffer.from(bytes).toString('base64') } }
}
const asset = {
  Tag: { ALIAS: 1, SECRET: 2, ACCESSIBILITY: 3, CONFLICT_RESOLUTION: 4, RETURN_TYPE: 5 },
  ConflictResolution: { OVERWRITE: 0 }, Accessibility: { DEVICE_UNLOCKED: 1 },
  ErrorCode: { NOT_FOUND: 2 }, ReturnType: { ALL: 1 }
}
const { privateKey, publicKey } = generateKeyPairSync('ec', {namedCurve: 'P-256'})
const huks = {
  HuksTag: {HUKS_TAG_ALGORITHM:1,HUKS_TAG_KEY_SIZE:2,HUKS_TAG_PURPOSE:3,HUKS_TAG_DIGEST:4},
  HuksKeyAlg: {HUKS_ALG_ECC:2}, HuksKeySize: {HUKS_ECC_KEY_SIZE_256:256},
  HuksKeyPurpose: {HUKS_KEY_PURPOSE_SIGN:4,HUKS_KEY_PURPOSE_VERIFY:8}, HuksKeyDigest: {HUKS_DIGEST_SHA256:12},
  isKeyItemExist: async () => true,
  exportKeyItem: async () => ({ outData: publicKey.export({type:'spki', format:'der'}) }),
  initSession: async () => ({handle: 1}),
  finishSession: async (_, options) => ({outData: sign('sha256', options.inData, privateKey)})
}
const cryptoFramework = {createRandom: () => ({generateRandomSync: len => ({data:randomBytes(len)})}),createMd(algorithm) {
  assert.equal(algorithm,'SHA256')
  const hash = createHash('sha256')
  return { update: ({data}) => hash.update(data), digest: () => ({data: hash.digest()}) }
}}
globalThis.canIUse = capability => ['SystemCapability.Security.Huks.Core', 'SystemCapability.Security.CryptoFramework.Rand',
  'SystemCapability.Security.CryptoFramework.MessageDigest'].includes(capability)
const preferences = {}
globalThis.mocks = { rcp:{}, deviceInfo:{sdkApiVersion:26}, preferences, http, webSocket, util, url: {URL: {parseURL: value => new URL(value)}}, asset, huks, cryptoFramework }
const {Client, modelEffort, withEffort, modelChoices, attachmentSize, parseDetail, buildAnswers, canAnswer, groupThreads, recentThreads, subagentLabel,
  formatThreadStatus} = await load('T3')
const {connectRequest, normalizeHeaders} = await load('ConnectHttp')
const {ConnectAuth, validateToken, exchangeForm} = await load('ConnectAuth')
const {RelayClient, relayError} = await load('Relay')
const {HuksDpopSigner, normalizeHtu, derToRawEs256} = await load('Dpop')
const {splitBlocks, messageTime, textRuns, delegatedSummary, stripMarkdownLinks, stripMessageWrappers,
  canOpenLink} = await load('MessageText')
const {environmentSnapshot, saveEnvironments, loadEnvironments} = await load('Storage')
const {saveSecret, loadSecret, removeSecret} = await load('SecureStore')
const origin = 'https://example.test'
const cursor = { eventLogId:'log', snapshotSequence:12 }

test('inbox counts respect search, overlapping requests, active IDs and fresh snapshots', () => {
  const threads = [
    { title:'Build', activeRunId:'one', pendingRuntimeRequest:{} },
    { title:'build docs', status:'running' },
    { title:'Review', pendingRuntimeRequest:{} },
    { title:'Done', status:'completed' }
  ]
  const all = groupThreads(threads,'')
  assert.deepEqual(all.all,threads)
  assert.deepEqual(all.pending,[threads[0],threads[2]])
  assert.deepEqual(all.running,threads.slice(0,2))
  const searched = groupThreads(threads,'  BUILD ')
  assert.deepEqual(searched.all,threads.slice(0,2))
  assert.deepEqual(searched.pending,[threads[0]])
  assert.deepEqual(searched.running,threads.slice(0,2))
  assert.deepEqual(groupThreads([{title:'Build'}],''), {all:[{title:'Build'}], pending:[], running:[], archived:[]})
})

test('archives are searchable separately and subagent labels survive status changes', () => {
  const child = {title:'Fix',createdBy:'agent',blockedOnThreadWait:true}
  const inbox = groupThreads([child], 'fix', 'recent', [{title:'FIX 2'}, {title:'other'}])
  assert.deepEqual(inbox.all,[child])
  assert.deepEqual(inbox.archived,[{title:'FIX 2'}])
  assert.equal(subagentLabel(child),'子任务')
  assert.equal(subagentLabel({runningSubagentCount:0}),'')
  assert.equal(subagentLabel({runningSubagentCount:2}),'2 个子任务运行中')
  assert.equal(formatThreadStatus(child),'等待其他会话')
})

test('recent order compares instants, preserves server ties and leaves invalid dates last', () => {
  const rows = Object.freeze([
    {id:'invalid',updatedAt:'?'},
    {id:'z',updatedAt:'2026-12-28T09:00:00+08:00'},
    {id:'new',updatedAt:'2026-12-28T01:00:00.100Z'},
    {id:'a',updatedAt:'2026-12-28T01:00:00Z'},
    {id:'missing'}
  ])
  assert.deepEqual(recentThreads(rows).map(r=>r.id),['new','z','a','invalid','missing'])
})

test('pending first keeps newest first within both groups and preserves ties across request kinds', () => {
  const rows = recentThreads([
    {id:'input',title:'Fix',updatedAt:'2026-12-24',pendingRuntimeRequest:{kind:'user_input'}},
    {id:'new',title:'Fix',updatedAt:'2026-12-27',status:'running'},
    {id:'approval',title:'Fix',updatedAt:'2026-12-24',pendingRuntimeRequest:{kind:'approval'},activeRunId:'r'},
    {id:'other',title:'Docs',updatedAt:'2026-12-25',pendingRuntimeRequest:{kind:'approval'}},
    {id:'older',title:'Fix',updatedAt:'2026-12-26'}
  ])
  const ids = list => list.map(r=>r.id)
  assert.deepEqual(ids(groupThreads(rows,'','pending_first').all),['other','input','approval','new','older'])
  const inbox = groupThreads(rows,'FIX','pending_first')
  assert.deepEqual(ids(inbox.pending),['input','approval'])
  assert.deepEqual(ids(inbox.running),['approval','new'])
  assert.deepEqual(ids(groupThreads(rows,'','recent').all),['new','older','other','input','approval'])
})

test('session retry count advances on attempted retries only and survives route changes', t => {
  t.mock.timers.enable({apis:['setTimeout','setInterval']})
  const events = []
  const status = (state,count) => events.push([state,count])
  const client = new Client(origin,'test')
  const stream = client.updates(()=>{},status)
  stream.watch(cursor)
  sockets.at(-1).handlers.close()
  assert.deepEqual(events.at(-1),['重连中',0])
  t.mock.timers.tick(1000)
  assert.deepEqual(events.at(-1),['实时',1])
  sockets.at(-1).handlers.error()
  t.mock.timers.tick(2000)
  assert.deepEqual(events.at(-1),['实时',2])
  sockets.at(-1).handlers.close()
  stream.pause()
  t.mock.timers.tick(30000)
  assert.deepEqual(events.at(-1),['轮询',2])
  stream.resume()
  stream.watch(cursor,'another')
  assert.deepEqual(events.at(-1),['实时',2])
  const next = client.updates(()=>{},status)
  next.watch(cursor)
  assert.deepEqual(events.at(-1),['实时',0])
  next.stop()
})

test('subscription state follows login, reconnect, invalid cursor and cancellation', t => {
  t.mock.timers.enable({apis:['setTimeout','setInterval']})
  const states = []
  const stream = new Client(origin,'test').updates(()=>{}, state => states.push(state))
  stream.watch({snapshotSequence: -1})
  assert.equal(states.at(-1),'轮询')
  stream.watch(cursor, 'chat')
  const first = sockets.at(-1)
  assert.equal(states.at(-1),'实时')
  const staleOpen = first.handlers.open
  first.handlers.close()
  staleOpen()
  assert.equal(states.at(-1),'重连中')
  t.mock.timers.tick(1000)
  assert.equal(states.at(-1),'实时')
  t.mock.timers.tick(15000)
  assert.equal(sockets.at(-1).frames.at(-1)._tag,'Ping')
  t.mock.timers.tick(10000)
  assert.equal(states.at(-1),'重连中')
  stream.stop()
  t.mock.timers.tick(60000)
  assert.equal(states.at(-1),'轮询')
})

test('offline pause cancels retry, resumes the applied cursor once and forgets it on stop', t => {
  t.mock.timers.enable({apis:['setTimeout','setInterval']})
  const stream = new Client(origin,'test').updates(()=>{})
  stream.watch(cursor,'chat')
  const socket = sockets.at(-1)
  stream.watch({...cursor,snapshotSequence:19},'chat')
  socket.handlers.error()
  stream.pause()
  t.mock.timers.tick(60000)
  assert.equal(sockets.at(-1),socket)
  assert.ok(socket.closed)
  stream.resume()
  const resumed = sockets.at(-1)
  assert.notEqual(resumed,socket)
  assert.deepEqual(resumed.frames[0].payload,{threadId:'chat',eventLogId:'log',afterSequence:19})
  stream.resume()
  stream.stop()
  stream.resume()
  assert.equal(sockets.at(-1),resumed)
  assert.ok(resumed.closed)
})

test('subscriptions acknowledge, resume, time out, change routes and stop', t => {
  t.mock.timers.enable({apis:['setTimeout','setInterval']})
  let updates = 0
  const stream = new Client(origin,'test').updates(() => updates++)
  stream.watch(cursor)
  const shell = sockets.at(-1)
  assert.equal(shell.frames[0].tag,'orchestration.subscribeShell')
  assert.deepEqual(shell.frames[0].payload,{eventLogId:'log',afterSequence:12})
  shell.message({_tag:'Chunk',requestId:'1',values:[{}]})
  assert.deepEqual(shell.frames.at(-1),{_tag:'Ack',requestId:'1'})
  assert.equal(updates,1)
  stream.watch({...cursor,snapshotSequence:17})
  t.mock.timers.tick(15000)
  assert.equal(shell.frames.at(-1)._tag,'Ping')
  shell.message({_tag:'Pong'})
  t.mock.timers.tick(10000)
  assert.ok(!shell.closed)
  t.mock.timers.tick(5000)
  t.mock.timers.tick(10000)
  assert.ok(shell.closed)
  t.mock.timers.tick(1000)
  const resumed = sockets.at(-1)
  assert.equal(resumed.frames[0].payload.afterSequence,17)
  stream.watch({snapshotSequence:2},'chat')
  assert.ok(resumed.closed)
  const chat = sockets.at(-1)
  assert.equal(chat.frames[0].tag,'orchestration.subscribeThread')
  assert.deepEqual(chat.frames[0].payload,{threadId:'chat',afterSequence:2})
  chat.handlers.error()
  stream.stop()
  t.mock.timers.tick(60000)
  assert.equal(chat,sockets.at(-1))
  assert.ok(chat.closed)
})

async function expectDispatch(job, payload) {
  const socket = sockets.at(-1)
  assert.equal(socket.url, 'wss://example.test/ws?orchestrationProtocol=2')
  assert.deepEqual(socket.options, {header:{Authorization:'Bearer fixture'}})
  assert.deepEqual(socket.frames, [{
    _tag:'Request', id:'1', tag:'orchestration.dispatchCommand', headers:[], payload
  }])
  socket.message({_tag:'Exit',requestId:'1',exit:{_tag:'Success'}})
  await job
}

test('v2 message.dispatch has the exact mobile command envelope for idle and active threads', async t => {
  const client = new Client(origin,'fixture')
  const ids = Array.from({length:4}, () => randomUUID())
  let i = 0
  t.mock.method(util,'generateRandomUUID',()=>ids[i++])
  const common = {type:'message.dispatch',threadId:'t',text:'你好\n',createdBy:'user',
    creationSource:'mobile',attachments:[]}
  await expectDispatch(client.send({id:'t'},common.text),{
    ...common,commandId:ids[0],messageId:ids[1],dispatchMode:{type:'start_immediately'}
  })
  await expectDispatch(client.send({id:'t',activeRunId:'run'},common.text),{
    ...common,commandId:ids[2],messageId:ids[3],dispatchMode:{type:'queue_after_active'}
  })
})

test('v2 thread creation, archive, restore, settle, stop and delete use exact wire fields', async t => {
  const client = new Client(origin,'fixture')
  let seq = 0
  t.mock.method(util,'generateRandomUUID',()=>String(++seq))
  const modelSelection = {instanceId:'local',model:'sample',options:{effort:'high'}}
  const job = client.createThread({id:'p',defaultModelSelection:modelSelection},'  title  ')
  await expectDispatch(job,{type:'thread.create',threadId:'1',commandId:'2',projectId:'p',title:'title',
    createdBy:'user',creationSource:'mobile',branch:null,worktreePath:null,modelSelection,
    interactionMode:'default',runtimeMode:'approval-required'})
  assert.equal((await job).id,'1')
  await expectDispatch(client.archiveThread('1'),{type:'thread.archive',threadId:'1',commandId:'3'})
  await expectDispatch(client.unarchiveThread('1'),{type:'thread.unarchive',threadId:'1',commandId:'4'})
  await expectDispatch(client.settleThread({id:'1',latestRunId:'last'}),
    {type:'thread.settle',threadId:'1',commandId:'5',expectedLatestRunId:'last'})
  const running = {id:'1',activeRunId:'r'}
  await assert.rejects(client.stopThread(running,'old'),/运行状态/)
  await assert.rejects(client.stopThread({id:'1',status:'idle'}),/运行状态/)
  await expectDispatch(client.stopThread(running,'r'),{type:'thread.stop',threadId:'1',commandId:'6'})
  await expectDispatch(client.deleteThread('1'),{type:'thread.delete',threadId:'1',commandId:'7'})
})

test('v2 runtime-request.respond sends only the decision or the exact answer map', async t => {
  const client = new Client(origin,'fixture')
  const thread = {id:'t'}
  const common = {type:'runtime-request.respond',threadId:'t'}
  let commandId
  t.mock.method(util,'generateRandomUUID',()=>commandId)
  for (const decision of ['accept','decline']) {
    commandId = randomUUID()
    const requestId = 'request-'+decision
    await expectDispatch(client.decide(thread,{requestId,prompt:'confirm'},decision),
      {...common,commandId,requestId,decision})
  }
  commandId = randomUUID()
  const input = {requestId:'questions',live:true,questions:[
    {id:'choice',options:[{label:'label',value:'a+b'}],allowCustomAnswer:false},{id:'text',options:[]}
  ]}
  await expectDispatch(client.answer(thread,input,['a+b',' 保留 ']),
    {...common,commandId,requestId:'questions',answers:{choice:'a+b',text:' 保留 '}})
})

test('unoffered, persistent and unknown decisions do not open a socket', async () => {
  const client = new Client(origin,'fixture')
  const count = sockets.length
  for (const decision of ['acceptForSession','acceptAlways','unknown','']) {
    await assert.rejects(client.decide({id:'t'},{requestId:'r',prompt:'confirm'},decision))
  }
  await assert.rejects(client.decide({id:'t'},{requestId:'r',prompt:'  '},'accept'))
  await assert.rejects(client.decide({id:'t'},{requestId:'r',prompt:'confirm',options:[]},'accept'))
  assert.equal(sockets.length,count)
})

test('same draft shares dispatch, retries identical IDs, reconciles a lost acknowledgement', async () => {
  const client = new Client(origin,'test')
  const thread = {id:'t'}
  const first = client.send(thread,'hello')
  assert.equal(client.send(thread,'hello'),first)
  assert.equal(client.unconfirmedText('t'),undefined)
  await assert.rejects(client.send(thread,'changed'),/正在发送/)
  client.discard('t')
  const socket = sockets.at(-1)
  const original = socket.frames[0].payload
  socket.handlers.close()
  await assert.rejects(first)
  assert.equal(client.unconfirmedText('t'),'hello')
  await assert.rejects(client.send(thread,'changed'),/上一条消息未确认/)
  const retry = client.send({...thread,activeRunId:'run'},'hello')
  assert.deepEqual(sockets.at(-1).frames[0].payload,original)
  sockets.at(-1).handlers.close()
  await assert.rejects(retry)
  assert.equal(client.reconcile('t',[{id:original.messageId,role:'user'}]),'hello')
  assert.equal(client.unconfirmedText('t'),undefined)
  const next = client.send(thread,'hello')
  assert.notEqual(sockets.at(-1).frames[0].payload.commandId,original.commandId)
  sockets.at(-1).message({requestId:'1',exit:{_tag:'Success'}})
  await next
})

test('discard frees a lost dispatch, while explicit rejection never offers a retry', async () => {
  const client = new Client(origin,'fixture')
  const first = client.send({id:'a'},'one')
  const original = sockets.at(-1).frames[0].payload
  sockets.at(-1).message({requestId:'1',exit:{_tag:'Unknown'}})
  await assert.rejects(first,/未收到确认/)
  assert.equal(client.unconfirmedText('a'),'one')
  client.discard('a')
  assert.equal(client.unconfirmedText('a'),undefined)
  const next = client.send({id:'a'},'two')
  const fresh = sockets.at(-1).frames[0].payload
  assert.notEqual(fresh.messageId,original.messageId)
  assert.notEqual(fresh.commandId,original.commandId)
  sockets.at(-1).message({requestId:'1',exit:{_tag:'Failure'}})
  await assert.rejects(next,/拒绝/)
  assert.equal(client.unconfirmedText('a'),undefined)
})

test('projection metadata takes precedence over stale runs, with legacy fallback', () => {
  const runs = [{id:'old',status:'running'}]
  const thread = {title:'Example',status:'waiting',activeRunId:'new'}
  const result = parseDetail({...cursor,projection:{thread,runs}})
  assert.equal(result.title,thread.title)
  assert.equal(result.status,thread.status)
  assert.equal(result.activeRunId,'new')
  assert.equal(parseDetail({projection:{runs}}).activeRunId,'old')
  assert.equal(parseDetail({projection:{thread:{activeRunId:null},runs}}).activeRunId,undefined)
})

test('route changes cancel obsolete reads without cancelling a pending dispatch', async () => {
  const pending = Promise.withResolvers()
  let destroyed = 0
  http.createHttp = () => ({request: () => pending.promise, destroy: () => destroyed++})
  const client = new Client(origin, 'fixture')
  const stale = client.detail('a')
  const send = client.send({id:'a'}, 'text')
  const socket = sockets.at(-1)
  client.cancelReads()
  assert.equal(destroyed, 1)
  pending.resolve({responseCode:200,result:'{}'})
  await assert.rejects(stale, /取消/)
  assert.ok(!socket.closed)
  socket.message({requestId:'1',exit:{_tag:'Success'}})
  await send
  assert.equal(client.reconcile('a', [socket.frames[0].payload]), undefined)
})

test('late shell results cannot replace the event log for the new route', async () => {
  const delayed = Promise.withResolvers()
  const client = new Client({origin, read: path => path.startsWith('shell') ? delayed.promise :
    JSON.stringify({snapshotSequence:3,projection:{}})})
  const stale = client.list()
  client.cancelReads()
  delayed.resolve(JSON.stringify({...cursor,threads:[]}))
  await assert.rejects(stale, /取消/)
  assert.equal((await client.detail('b')).eventLogId, undefined)
})

test('double taps, conflicting decisions and stale snapshots cannot repeat an approval', async () => {
  const request = {id:'r',kind:'tool',status:'pending',responseCapability:{type:'live'}}
  const item = {requestId:'r',type:'approval_request',prompt:'confirm'}
  const projection = {runtimeRequests:[request],turnItems:[item]}
  const client = new Client({origin, read: async () => JSON.stringify({...cursor,projection}),
    socketUrl: async () => 'wss://example.test/ws'})
  const thread = {id:'a'}
  const count = sockets.length
  const first = client.decide(thread, item, 'accept')
  await assert.rejects(client.decide(thread, item, 'decline'), /已提交/)
  assert.equal(sockets.length, count + 1)
  sockets.at(-1).message({requestId:'1',exit:{_tag:'Success'}})
  await first
  assert.deepEqual((await client.detail('a')).approvals, [])
  await assert.rejects(client.decide(thread, item, 'accept'), /已提交/)
  assert.equal((await client.detail('b')).approvals.length, 1)
  const other = client.decide({id:'b'}, item, 'decline')
  await Promise.resolve()
  sockets.at(-1).message({requestId:'1',exit:{_tag:'Failure'}})
  await assert.rejects(other, /拒绝/)
  const retry = client.decide({id:'b'}, item, 'decline')
  await Promise.resolve()
  sockets.at(-1).message({requestId:'1',exit:{_tag:'Success'}})
  await retry
  assert.equal(sockets.length, count + 3)
})

test('runtime questions preserve exact option values and exclude unsupported replies', async () => {
  const request = {id:'r',kind:'user_input',status:'pending',responseCapability:{type:'live'}}
  const item = {type:'user_input_request',requestId:'r',questions:[
    {id:'a',options:[{label:'Option',value:' opt '}],allowCustomAnswer:false},
    {id:'b',options:[]}
  ]}
  const data = parseDetail({...cursor,projection:{runtimeRequests:[request,{...request,id:'old',status:'resolved'}],
    turnItems:[item,{...item,requestId:'old'}],runs:[{id:'run',status:'waiting'}]}})
  assert.equal(data.activeRunId,'run')
  assert.equal(data.inputs.length,1)
  const input = data.inputs[0]
  assert.throws(() => buildAnswers(input,['Option','free']))
  assert.equal(canAnswer({...input,live:false}),false)
  assert.equal(canAnswer({...input,questions:[{...item.questions[0],multiSelect:true,minSelections:2}]}),false)
  const sent = new Client(origin,'test').answer({id:'t'},input,[' opt ','free'])
  const socket = sockets.at(-1)
  const cmd = socket.frames[0].payload
  assert.equal(cmd.type,'runtime-request.respond')
  assert.equal(cmd.requestId,'r')
  assert.deepEqual(cmd.answers,{a:' opt ',b:'free'})
  socket.message({requestId:'1',exit:{_tag:'Success'}})
  await sent
})

test('prose headings, bullet lists, emphasis and opaque code keep one selectable text', () => {
  const runs = textRuns('## 日报\n- **构建** 完成\n* `**原样**`\n  + **看 `log`**')
  assert.equal(runs.map(r=>r.text).join(''),'日报\n•  构建 完成\n•  **原样**\n  •  看 log')
  assert.equal(runs[0].heading,2)
  assert.equal(runs.find(r=>r.text==='构建').bold,true)
  assert.equal(runs.find(r=>r.text==='**原样**').bold,false)
  assert.deepEqual(runs.at(-1),{text:'log',code:true,bold:true,heading:0})
})

test('unclosed markup, normal punctuation, duplicate spans and long plain replies', () => {
  for (const literal of ['#tag\n-1\na * b', '**unfinished', 'line `open', '****']) {
    assert.equal(textRuns(literal).map(r=>r.text).join(''),literal)
  }
  assert.equal(textRuns('a **b** a **b**').filter(r=>r.bold).length,2)
  const long = 'plain text\n'.repeat(10000)
  assert.deepEqual(textRuns(long),[{text:long,code:false,bold:false,heading:0}])
})

test('Markdown emphasis supports italic, strikethrough and multi-line bold', () => {
  for (const marker of ['*', '_']) {
    const runs = textRuns('前 ' + marker + '斜体' + marker + ' 后')
    assert.equal(runs.map(r=>r.text).join(''),'前 斜体 后')
    assert.deepEqual(runs.filter(r=>r.italic === true).map(r=>r.text),['斜体'])
    assert.equal(runs.some(r=>r.text.includes(marker)),false)
  }
  const strike = textRuns('保留 ~~删除~~ 结束')
  assert.equal(strike.map(r=>r.text).join(''),'保留 删除 结束')
  assert.deepEqual(strike.filter(r=>r.strike === true).map(r=>r.text),['删除'])
  const multi = textRuns('**第一行\n第二行** 普通')
  assert.equal(multi.map(r=>r.text).join(''),'第一行\n第二行 普通')
  assert.equal(multi.find(r=>r.text.includes('第一行\n第二行')).bold,true)
  assert.equal(multi.find(r=>r.text===' 普通').bold,false)
  assert.equal(textRuns('a * b _ c').map(r=>r.text).join(''),'a * b _ c')
  const nested = textRuns('**粗 *斜* 粗**')
  assert.equal(nested.find(r=>r.text==='斜').bold,true)
  assert.equal(nested.find(r=>r.text==='斜').italic,true)
})

test('fences keep indentation and tolerate partial replies', () => {
  const fence = '```'
  const blocks = splitBlocks(['Intro',fence+'ts','  const x = 1',fence,'End',fence,'y'].join('\r\n'))
  assert.deepEqual(blocks.map(b => b.text),['Intro','  const x = 1','End','y'])
  assert.equal(blocks[1].language,'ts')
  assert.ok(blocks[3].code)
  assert.equal(messageTime('invalid'),'')
})

const scope = ['environment:connect']
const response = {access_token:'fake',token_type:'DPoP',expires_in:60,scope:scope[0],
  issued_token_type:'urn:ietf:params:oauth:token-type:access_token'}
test('cache coalesces, expires five seconds early, isolates sessions and rejects stale results', async t => {
  t.mock.timers.enable({apis:['Date'],now:1000})
  const cache = new ConnectAuth()
  let count = 0
  const get = (session='a') => cache.obtain(origin,session,'key',scope,async () => {
    count++
    return response
  })
  await Promise.all([get(),get()])
  await get()
  assert.equal(count,1)
  t.mock.timers.tick(55000)
  await get()
  await get('b')
  assert.equal(count,3)
  const pending = get('c')
  cache.resetTokenCache()
  await assert.rejects(pending)
  assert.throws(() => validateToken({...response,scope:'mobile:registration'},scope))
  assert.throws(() => validateToken({...response,expires_in:0},scope))
})

test('Relay form preserves requested scope order and rejects duplicates before sending', () => {
  const scopes = ['mobile:registration','environment:connect']
  const form = new URLSearchParams(exchangeForm(origin,'fixture',scopes))
  assert.deepEqual(form.getAll('scope'),[scopes.join(' ')])
  assert.throws(()=>exchangeForm(origin,'fixture',[...scopes,scopes[0]]))
  assert.throws(()=>exchangeForm(origin,'fixture',[]))
  assert.throws(()=>exchangeForm(origin,'fixture',['unrecognized']))
  assert.ok(validateToken({...response,scope:'environment:connect mobile:registration'},scopes))
})

test('Relay wire contract, token rejection refresh, redacted errors', async () => {
  const calls = []
  const endpoint = {httpBaseUrl:origin,wsBaseUrl:'wss://example.test',providerKind:'t3_relay'}
  const invalid = {_tag:'RelayAuthInvalidError',code:'auth_invalid',reason:'invalid_bearer'}
  const connected = {environmentId:'a/b',credential:'fixture',endpoint,expiresAt:'2030-01-01'}
  const results = [[200,{environments:[{environmentId:'a/b',label:'lab',linkedAt:'2026',endpoint}]}],
    [200,response],[401,invalid],[200,{...response,access_token:'new'}],[200,connected],[401,{...invalid,reason:'invalid_dpop'}]]
  http.createHttp = () => ({ destroy() {}, async request(url,options) {
    calls.push({url,...options})
    const [responseCode,result] = results.shift()
    return {responseCode,result:JSON.stringify(result)}
  }})
  const relay = new RelayClient(origin,{thumbprint:async () => 'key',createProof:async x => x.accessToken || 'bootstrap'})
  await relay.listEnvironments('clerk')
  assert.equal(calls[0].header.authorization,'Bearer clerk')
  assert.ok(calls.every(call => call.maxRedirects === 0))
  assert.deepEqual(await relay.connectWithSession('a/b','clerk','phone'),connected)
  assert.equal(calls[1].header['Content-Type'],'application/x-www-form-urlencoded')
  assert.equal(calls[1].header.dpop,'bootstrap')
  assert.deepEqual(Object.fromEntries(new URLSearchParams(calls[1].extraData)),{
    grant_type:'urn:ietf:params:oauth:grant-type:token-exchange', subject_token:'clerk',
    subject_token_type:'urn:ietf:params:oauth:token-type:jwt', requested_token_type:response.issued_token_type,
    client_id:'t3-mobile',resource:origin,scope:scope[0]})
  assert.equal(calls[2].url,origin+'/v1/environments/a%2Fb/connect')
  assert.deepEqual(JSON.parse(calls[2].extraData),{clientKeyThumbprint:'key',deviceId:'phone'})
  assert.equal(calls[4].header.authorization,'DPoP new')
  assert.equal(calls[4].header.dpop,'new')
  await assert.rejects(relay.connectWithSession('a/b','clerk'),/DPoP/)
  assert.deepEqual(JSON.parse(calls[5].extraData),{clientKeyThumbprint:'key'})
  assert.equal(calls.length,6)
  assert.ok(!relayError(500,'private response').message.includes('private response'))
})

test('ES256 proof verifies using a temporary test key, with normalized htu and ath', async () => {
  assert.equal(normalizeHtu('http://example.test'),null)
  assert.equal(normalizeHtu('https://user@example.test'),null)
  assert.throws(() => derToRawEs256(Uint8Array.of(48,6,2,1,1,2,9,2)))
  const signer = new HuksDpopSigner()
  const proof = await signer.createProof({method:'post',url:origin+'/path?q=1#f',accessToken:'fixture'})
  const [header,payload,sig] = proof.split('.')
  assert.ok(verify('sha256',Buffer.from(header+'.'+payload),{key:publicKey,dsaEncoding:'ieee-p1363'},Buffer.from(sig,'base64url')))
  const data = JSON.parse(Buffer.from(payload,'base64url'))
  assert.equal(data.htu,origin+'/path')
  assert.equal(data.htm,'POST')
  assert.equal(data.ath,createHash('sha256').update('fixture').digest('base64url'))
  assert.equal((await signer.thumbprint()).length,43)
})

test('DPoP matches the exact JWK, RFC 7638 digest, unique jti and optional ath', async t => {
  t.mock.timers.enable({apis:['Date'],now:1760000000999})
  const signer = new HuksDpopSigner()
  const {crv,kty,x,y} = publicKey.export({format:'jwk'})
  const digest = value => createHash('sha256').update(value).digest('base64url')
  assert.equal(await signer.thumbprint(),digest(JSON.stringify({crv,kty,x,y})))
  const seen = new Set()
  for (const accessToken of [undefined,'fixture','fixture']) {
    const proof = await signer.createProof({method:'pOsT',url:'https://EXAMPLE.test:443/a%2Fb/?q=1#frag',accessToken})
    const segments = proof.split('.')
    assert.equal(segments.length,3)
    assert.ok(segments.every(part=>/^[a-zA-Z0-9_-]+$/.test(part)))
    const decode = part=>JSON.parse(Buffer.from(part,'base64url'))
    assert.deepEqual(decode(segments[0]),{typ:'dpop+jwt',alg:'ES256',jwk:{kty:'EC',crv:'P-256',x,y}})
    const payload = decode(segments[1])
    assert.match(payload.jti,/^\S+$/)
    assert.ok(!seen.has(payload.jti))
    seen.add(payload.jti)
    assert.deepEqual(payload,{htm:'POST',htu:origin+'/a%2Fb/',jti:payload.jti,iat:1760000000,
      ...(accessToken ? {ath:digest(accessToken)} : {})})
    assert.equal(Buffer.from(segments[2],'base64url').length,64)
  }
  assert.equal(normalizeHtu(origin+'?q=x#f'),origin+'/')
  assert.equal(normalizeHtu(origin+':8443/path#frag'),origin+':8443/path')
  t.mock.method(util,'generateRandomUUID',()=> ' ')
  await assert.rejects(signer.createProof({method:'GET',url:origin}),/证明标识/)
})

test('Asset Store overwrites atomically and distinguishes missing from unavailable', async () => {
  let saved
  asset.add = async attrs => { saved = attrs }
  asset.query = async () => [saved]
  await saveSecret('test','fake')
  assert.equal(saved.get(asset.Tag.CONFLICT_RESOLUTION),asset.ConflictResolution.OVERWRITE)
  assert.equal(await loadSecret('test'),'fake')
  asset.query = asset.remove = async () => {throw {code:asset.ErrorCode.NOT_FOUND}}
  assert.equal(await loadSecret('test'),'')
  await removeSecret('test')
  asset.query = asset.remove = async () => {throw {code:99}}
  await assert.rejects(loadSecret('test'))
  await assert.rejects(removeSecret('test'))
})

test('DPoP fails closed without HUKS or message digest support', async t => {
  const supported = globalThis.canIUse
  t.after(() => { globalThis.canIUse = supported })
  globalThis.canIUse = () => false
  await assert.rejects(new HuksDpopSigner().ensureKey(), /HUKS/)
  globalThis.canIUse = capability => capability.endsWith('Huks.Core')
  await assert.rejects(new HuksDpopSigner().thumbprint(), /SHA-256/)
})

test('Connect readiness verifies a session, shares the cache and discards late responses on disconnect', async () => {
  const signer = {thumbprint:async () => 'key',createProof:async () => 'proof'}
  const relay = new RelayClient(origin+'/', signer)
  assert.equal(relay.origin(),origin)
  let exchanges = 0
  http.createHttp = () => ({destroy() {}, async request(url) {
    if (url.endsWith('/environments')) return {responseCode:200,result:'{"environments":[]}'}
    exchanges++
    return {responseCode:200,result:JSON.stringify(response)}
  }})
  assert.deepEqual(await relay.checkReadiness('fixture'),[])
  await relay.checkReadiness('fixture')
  assert.equal(exchanges,1)
  relay.resetTokenCache()
  await relay.checkReadiness('fixture')
  assert.equal(exchanges,2)
  const pending = relay.checkReadiness('another')
  relay.resetTokenCache()
  await assert.rejects(pending,/断开/)
  assert.equal(exchanges,2)
})

test('saved environments round-trip only trusted metadata and ignore invalid preferences', async () => {
  let raw = ''
  preferences.getPreferences = async () => ({
    get:async () => raw, put:async (_,value) => { raw=value }, flush:async () => {}
  })
  const item = {environmentId:'lab',label:'Lab'}
  const extra = {...item,credential:'private',endpoint:{httpBaseUrl:'private'},linkedAt:'now'}
  assert.equal(await saveEnvironments({}, {origin,environments:[extra]}),true)
  assert.deepEqual(JSON.parse(raw),{origin,environments:[item]})
  assert.deepEqual(await loadEnvironments({}), {origin,environments:[item]})
  assert.throws(() => environmentSnapshot(origin+'?key=private',[item]))
  assert.throws(() => environmentSnapshot(origin,[null]))
  raw = '{'
  assert.equal(await loadEnvironments({}),undefined)
  preferences.getPreferences = async () => { throw new Error('unavailable') }
  assert.equal(await saveEnvironments({}, {origin,environments:[item]}),false)
})

test('first-use key generation and signing request the correct P-256 purposes and SHA-256', async t => {
  const options = purpose => [{tag:1,value:2},{tag:2,value:256},{tag:3,value:purpose},{tag:4,value:12}]
  const calls = []
  t.mock.method(huks,'isKeyItemExist',async () => false)
  huks.generateKeyItem = async (_,opts) => calls.push(opts.properties)
  t.after(() => { delete huks.generateKeyItem })
  t.mock.method(huks,'initSession',async (_,opts) => {
    calls.push(opts.properties)
    return {handle:1}
  })
  await new HuksDpopSigner().createProof({method:'GET',url:origin})
  assert.deepEqual(calls,[options(4|8),options(4)])
})

test('theme resources align and meet text and non-text contrast thresholds', () => {
  const palette = theme => Object.fromEntries(JSON.parse(readFileSync(
    new URL('../entry/src/main/resources/'+theme+'/element/color.json',import.meta.url),'utf8'
  )).color.map(({name,value}) => [name,value]))
  const luminance = color => color.slice(1).match(/../g).reduce((sum,hex,i) => {
    const channel = Number.parseInt(hex,16)/255
    const linear = channel <= 0.04045 ? channel/12.92 : ((channel+0.055)/1.055)**2.4
    return sum + linear * [0.2126,0.7152,0.0722][i]
  },0)
  const base = palette('base')
  const dark = palette('dark')
  assert.deepEqual(Object.keys(base).sort(),Object.keys(dark).sort())
  for (const colors of [base,dark]) {
    for (const [fg,bg,minimum = 4.5] of [['pending','warning_surface',3],['outline','surface',3],
      ['primary_text','page'],['muted_text','page'],['muted_text','surface'],
      ['primary_text','user'],['accent','user'],['accent','surface'],['error_text','page'],
      ['error_text','error_surface'],['error_text','surface'],
      ['warning_text','warning_surface'],['on_accent','accent'],['on_danger','danger'],
      ['running','page',3],['running','surface',3],['error_dot','page',3],['error_dot','surface',3],
      ['pending','page',3],['outline','page',3],['delegated','delegated_surface'],['code_text','code_header'],
      ['secondary_text','page'],['muted_text','user'],['muted_text','warning_surface'],['assistant','user'],
      ['code_text','code_surface'],['assistant','surface'],['muted_text','control']]) {
      const a = luminance(colors[fg]), b = luminance(colors[bg])
      assert.ok((Math.max(a,b)+0.05)/(Math.min(a,b)+0.05) >= minimum,fg+' on '+bg)
    }
  }
})

const {prepareLogin, launchLogin, finishLogin, parseCallback, challenge, CALLBACK} = await load('ClerkAuth')
const {EnvironmentSession} = await load('EnvironmentSession')
const {saveConnectSettings, savePublicRelay, loadConnectSettings} = await load('Storage')
const config = {relay:origin, issuer:'https://issuer.test', clientId:'client_public'}
const metadata = {issuer:config.issuer, authorization_endpoint:config.issuer+'/oauth/authorize',
  token_endpoint:config.issuer+'/oauth/token'}
const endpoint = {httpBaseUrl:'https://host.test',wsBaseUrl:'wss://host.test/ws',providerKind:'t3_relay'}
const link = {environmentId:'lab',endpoint,credential:'bootstrap',expiresAt:'2099-01-01T00:00:00Z'}
const envToken = {...response,access_token:'local',scope:'orchestration:read'}
const signer = {thumbprint:async () => 'key',createProof:async input => 'proof-'+(input.accessToken ?? 'new')}
function mockRequests(...results) {
  const calls = []
  http.createHttp = () => ({destroy(){}, async request(url,options) {
    calls.push({url,...options})
    const [responseCode, body, header] = results.shift()
    return {responseCode, result:JSON.stringify(body), header: header ?? {}}
  }})
  return calls
}

test('RFC 7636 S256, independent random verifier and state, system browser, one-shot code exchange', async () => {
  assert.equal(await challenge('dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk'),
    'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM')
  const calls = mockRequests([200,metadata],[200,metadata],[200,{token_type:'Bearer',access_token:'mock.access.fixture'}])
  const attempt = await prepareLogin(config)
  const other = await prepareLogin(config)
  assert.equal(new Set([attempt.state,attempt.verifier,other.state,other.verifier]).size,4)
  assert.match(attempt.verifier,/^[\w-]{43}$/)
  let want
  await launchLogin({startAbility:async w => want=w},attempt)
  const auth = new URL(want.uri)
  assert.equal(auth.searchParams.get('redirect_uri'),CALLBACK)
  assert.equal(auth.searchParams.get('state'),attempt.state)
  assert.equal(auth.searchParams.get('code_challenge_method'),'S256')
  assert.equal(auth.searchParams.get('code_challenge'),createHash('sha256').update(attempt.verifier).digest('base64url'))
  assert.ok(!want.uri.includes(attempt.verifier))
  const uri = CALLBACK+'?state='+attempt.state+'&code=a%2Bb%3Dc'
  assert.equal(await finishLogin(attempt,uri),'mock.access.fixture')
  await assert.rejects(finishLogin(attempt,uri))
  assert.equal(calls.length,3)
  assert.equal(calls[2].url,metadata.token_endpoint)
  assert.deepEqual(Object.fromEntries(new URLSearchParams(calls[2].extraData)),{
    grant_type:'authorization_code',code:'a+b=c',client_id:config.clientId,redirect_uri:CALLBACK,code_verifier:attempt.verifier})
})

test('malformed callbacks, state substitution, cancellation, expiry and untrusted metadata fail before exchange', async () => {
  for (const uri of ['other://oauth/callback?state=s&code=c',CALLBACK+'/x?state=s&code=c',
    ...['code=c','state=wrong&code=c','state=s&code=c&%73tate=s','state=s&code=a&code=b',
      'state=s&error=denied&code=c','state=s&code=%','state=s&code=','state=s&code=c#state=x'].map(q=>CALLBACK+'?'+q)]) {
    assert.throws(()=>parseCallback(uri,'s'))
  }
  const calls = mockRequests([200,{...metadata,token_endpoint:origin+'/oauth/token'}],[200,metadata])
  await assert.rejects(prepareLogin(config))
  const attempt = await prepareLogin(config)
  await assert.rejects(finishLogin(attempt,CALLBACK+'?state=wrong&code=x'),/状态/)
  attempt.expiresAt = Date.now()
  await assert.rejects(finishLogin(attempt,CALLBACK+'?state='+attempt.state+'&code=x'),/过期/)
  assert.equal(calls.length,2)
})

test('public settings persist only allowlisted fields and reject secret-shaped IDs and URL parameters',async () => {
  let raw
  preferences.getPreferences = async ()=>({put:async (_,value)=>raw=value,get:async ()=>raw,flush:async ()=>{}})
  assert.ok(await saveConnectSettings({}, {...config,access_token:'fixture',verifier:'private'}))
  assert.deepEqual(JSON.parse(raw),config)
  assert.deepEqual(await loadConnectSettings({}),config)
  assert.equal(await saveConnectSettings({}, {...config,issuer:origin+'?private'}),false)
  assert.equal(await saveConnectSettings({}, {...config,clientId:'sk_test_fixture'}),false)
})

test('public Relay URL persists after email or password login and preserves OAuth fields', async () => {
  let raw
  preferences.getPreferences = async ()=>({put:async (_,value)=>raw=value,get:async ()=>raw,flush:async ()=>{}})
  assert.ok(await savePublicRelay({}, 'https://Relay.Example.Test/'))
  assert.deepEqual(JSON.parse(raw), {relay:'https://relay.example.test',issuer:'',clientId:''})
  assert.deepEqual(await loadConnectSettings({}), {relay:'https://relay.example.test',issuer:'',clientId:''})
  assert.ok(await saveConnectSettings({}, config))
  assert.ok(await savePublicRelay({}, 'https://relay2.example.test'))
  assert.deepEqual(JSON.parse(raw), {relay:'https://relay2.example.test',issuer:config.issuer,clientId:config.clientId})
  assert.deepEqual(await loadConnectSettings({}), {relay:'https://relay2.example.test',issuer:config.issuer,clientId:config.clientId})
  assert.equal(await savePublicRelay({}, 'http://relay.example.test'), false)
})

test('Relay cache ignores stale invalidation and rotates by proof key and scope',async () => {
  const cache = new ConnectAuth()
  let count = 0
  const get = (key='key',scopes=scope) => cache.obtain(origin,'fixture',key,scopes,
    async ()=>({...response,scope:scopes.join(' '),access_token:'item'+(++count)}))
  const first = await get()
  cache.invalidate(first)
  assert.equal(await get(),'item2')
  cache.invalidate(first)
  assert.equal(await get(),'item2')
  assert.equal(await get('next'),'item3')
  assert.equal(await get('next',['environment:status']),'item4')
})

const nextTick = () => new Promise(resolve=>setImmediate(resolve))
test('Clerk to picker to verified environment inbox, fresh ticket for subscription and dispatch',async () => {
  const ticket = {ticket:'rpc1',expiresAt:link.expiresAt}
  const calls = mockRequests([200,metadata],[200,{token_type:'Bearer',access_token:'mock.access.fixture'}],
    [200,{environments:[{environmentId:'lab',endpoint,label:'Lab',linkedAt:'2026'}]}],[200,response],[200,link],
    [200,{environmentId:'lab'}],[200,envToken],[200,{...cursor,threads:[]}],[200,ticket],
    [404,{}],[200,{...ticket,ticket:'rpc2'}])
  const attempt = await prepareLogin(config)
  const session = await finishLogin(attempt,CALLBACK+'?code=c&state='+attempt.state)
  const relay = new RelayClient(config.relay, signer)
  const [row] = await relay.checkReadiness(session)
  const linked = await relay.connectWithSession(row.environmentId,session)
  const env = await EnvironmentSession.open(row.environmentId,linked,relay.getSigner())
  const client = new Client(env)
  const shell = await client.list()
  assert.equal(calls[4].url,origin+'/v1/environments/lab/connect')
  assert.equal(calls[5].url,endpoint.httpBaseUrl+'/.well-known/t3/environment')
  assert.deepEqual(calls[5].header,{})
  assert.equal(calls[6].url,endpoint.httpBaseUrl+'/oauth/token')
  assert.deepEqual(Object.fromEntries(new URLSearchParams(calls[6].extraData)),{
    grant_type:'urn:ietf:params:oauth:grant-type:token-exchange',subject_token:'bootstrap',
    subject_token_type:'urn:t3:params:oauth:token-type:environment-bootstrap',
    requested_token_type:'urn:ietf:params:oauth:token-type:access_token',
    client_device_type:'mobile',client_os:'HarmonyOS',client_label:'T3 Companion'
  })
  assert.deepEqual(calls[6].header,{'Content-Type':'application/x-www-form-urlencoded',dpop:'proof-new'})
  assert.equal(calls[7].header.authorization,'DPoP local')
  assert.equal(calls[7].header.dpop,'proof-local')
  const stream = client.updates(()=>{})
  stream.watch(shell)
  await nextTick()
  const ws = sockets.at(-1)
  assert.equal(ws.frames[0].tag,'orchestration.subscribeShell')
  assert.equal(calls[8].url,endpoint.httpBaseUrl+'/api/auth/websocket-ticket/rpc')
  assert.equal(calls[8].header.authorization,'DPoP local')
  assert.equal(ws.url,endpoint.wsBaseUrl+'?orchestrationProtocol=2&wsTicket=rpc1&dpop=proof-rpc1')
  assert.equal(ws.options,undefined)
  stream.stop()
  const sent = client.send({id:'t'},'hello')
  await nextTick()
  assert.equal(calls[10].url,endpoint.httpBaseUrl+'/api/auth/websocket-ticket')
  assert.ok(sockets.at(-1).url.endsWith('wsTicket=rpc2&dpop=proof-rpc2'))
  sockets.at(-1).message({requestId:'1',exit:{_tag:'Success'}})
  await sent
  assert.ok(calls.every(x => x.maxRedirects===0 && !x.usingCache))
})

test('Connect reconnect mints a new RPC ticket, re-proves the fallback and signs the exact upgrade path',async t => {
  t.mock.timers.enable({apis:['setTimeout','setInterval']})
  const issued = ticket=>[200,{ticket,expiresAt:link.expiresAt}]
  const calls = mockRequests([200,link],[200,envToken],issued('one'),[404,{}],issued('two+/='))
  const proofs = []
  const wsBaseUrl = 'wss://gateway.test:8443/rpc/'
  const env = await EnvironmentSession.open('lab',{...link,endpoint:{...endpoint,wsBaseUrl}},{
    createProof:async input=>'p'+proofs.push(input)
  })
  const stream = new Client(env).updates(()=>{})
  t.after(()=>stream.stop())
  stream.watch(cursor,'t')
  await nextTick()
  const first = sockets.at(-1)
  assert.equal(first.url,wsBaseUrl+'?orchestrationProtocol=2&wsTicket=one&dpop=p3')
  first.handlers.close()
  t.mock.timers.tick(1000)
  await nextTick()
  const second = sockets.at(-1)
  assert.notEqual(second,first)
  assert.equal(second.url,wsBaseUrl+'?orchestrationProtocol=2&wsTicket=two%2B%2F%3D&dpop=p6')
  assert.equal(second.options,undefined)
  const base = endpoint.httpBaseUrl+'/api/auth/websocket-ticket'
  const mint = url=>({method:'POST',url,accessToken:'local'})
  const upgrade = accessToken=>({method:'GET',url:'https://gateway.test:8443/rpc/',accessToken})
  assert.deepEqual(proofs,[{method:'POST',url:endpoint.httpBaseUrl+'/oauth/token'},
    mint(base+'/rpc'),upgrade('one'),mint(base+'/rpc'),mint(base),upgrade('two+/=')])
  assert.deepEqual(calls.slice(2).map(({method,url,header,extraData})=>[method,url,header,extraData]),
    [[base+'/rpc','p2'],[base+'/rpc','p4'],[base,'p5']].map(([url,dpop])=>
      ['POST',url,{authorization:'DPoP local',dpop},undefined]))
})

test('ticket mint falls back only for 404 and rejects malformed or expired tickets before signing',async () => {
  const calls = mockRequests([200,link],[200,envToken],[401,{}],[403,{}],[500,{}],
    [200,{ticket:'old',expiresAt:'2000-01-01T00:00:00Z'}],[200,{ticket:' ',expiresAt:link.expiresAt}],
    [200,{ticket:'ok',expiresAt:link.expiresAt}])
  const proofs = []
  const env = await EnvironmentSession.open('lab',{...link,endpoint:{...endpoint,wsBaseUrl:'wss://HOST.test:443/'}},
    {createProof:async input=>'p'+proofs.push(input)})
  for (let i=0;i<5;i++) await assert.rejects(env.socketUrl())
  assert.ok(proofs.every(input=>input.method==='POST'))
  assert.equal(await env.socketUrl(),'wss://host.test/ws?orchestrationProtocol=2&wsTicket=ok&dpop=p8')
  assert.ok(calls.slice(2).every(call=>call.url.endsWith('/websocket-ticket/rpc')))
  assert.equal(calls.length,8)
})

test('ticket expiring while HUKS signs cannot be upgraded',async t => {
  t.mock.timers.enable({apis:['Date'],now:1000})
  mockRequests([200,link],[200,envToken],[200,{ticket:'rpc',expiresAt:new Date(2000).toISOString()}])
  const env = await EnvironmentSession.open('lab',link,{createProof:async input=>{
    if (input.method==='GET') t.mock.timers.tick(1000)
    return 'fixture'
  }})
  await assert.rejects(env.socketUrl(),/票据已过期/)
})

test('environment mismatch and expiry never send bootstrap, approval and bearer downgrade fail closed',async () => {
  const calls = mockRequests([200,{environmentId:'other'}])
  for (const bad of [{...link,environmentId:'other'},{...link,expiresAt:'2000-01-01'},
    {...link,endpoint:{...endpoint,wsBaseUrl:'ws://host.test'}},link]) {
    await assert.rejects(EnvironmentSession.open('lab',bad,signer))
  }
  assert.equal(calls.length,1)
  assert.equal(calls[0].method,'GET')
  mockRequests([200,link],[403,{code:'connect_approval_pending'}],[200,link],[200,{...envToken,token_type:'Bearer'}])
  await assert.rejects(EnvironmentSession.open('lab',link,signer),/批准/)
  await assert.rejects(EnvironmentSession.open('lab',link,signer),/DPoP/)
})

test('WebSocket retries double to 30 seconds, reset on Pong, and stop during ticket issuance',async t => {
  t.mock.timers.enable({apis:['setTimeout','setInterval']})
  const states = []
  const stream = new Client(origin,'fixture').updates(()=>{}, state => states.push(state))
  stream.watch(cursor)
  for (const [index,delay] of [1000,2000,4000,8000,16000,30000,30000,1000].entries()) {
    const prev = sockets.at(-1)
    if (index===7) prev.message({_tag:'Pong'})
    prev.handlers.close()
    assert.equal(states.at(-1),delay >= 8000 ? '轮询' : '重连中')
    t.mock.timers.tick(delay-1)
    assert.equal(sockets.at(-1),prev)
    t.mock.timers.tick(1)
    assert.notEqual(sockets.at(-1),prev)
  }
  stream.stop()
  mockRequests([200,link],[200,envToken],[200,{ticket:'late',expiresAt:link.expiresAt}])
  const env = await EnvironmentSession.open('lab',link,signer)
  const pending = new Client(env).updates(()=>{})
  pending.watch(cursor)
  const late = sockets.at(-1)
  pending.stop()
  await nextTick()
  assert.equal(late.url,undefined)
  assert.ok(late.closed)
})


test('API 15 fallback forbids redirects and closes RemoteCommunicationKit sessions', async t => {
  const {deviceInfo,rcp} = globalThis.mocks
  t.after(()=>{ deviceInfo.sdkApiVersion=26 })
  deviceInfo.sdkApiVersion=15
  let closed = false
  let options
  rcp.Request = class {}
  rcp.createSession = ()=>({close:()=>{closed=true},fetch:async req=>{
    options=req.configuration.transfer
    return {statusCode:200,toString:()=>JSON.stringify(metadata)}
  }})
  await prepareLogin(config)
  assert.equal(options.autoRedirect,false)
  assert.equal(closed,true)
})

test('disconnect during signing prevents a stale connect request', async () => {
  let resume
  const calls = mockRequests()
  const relay = new RelayClient(origin,{...signer,createProof:()=>new Promise(resolve=>{resume=resolve})})
  const pending = relay.connectEnvironment('lab','fixture')
  await nextTick()
  relay.resetTokenCache()
  resume('fixture')
  await assert.rejects(pending,/断开/)
  assert.equal(calls.length,0)
})

test('only environment 401s notify expiry on reads and RPC ticket requests', async () => {
  mockRequests([200,link],[200,envToken],[503,{}],[401,{}],[404,{}],[401,{}])
  const env = await EnvironmentSession.open('lab',link,signer)
  let expired = 0
  env.onExpired = () => expired++
  await assert.rejects(env.read('shell'),/503/)
  assert.equal(expired,0)
  await assert.rejects(env.read('shell'),/过期/)
  assert.equal(expired,1)
  await assert.rejects(env.socketUrl(),/过期/)
  assert.equal(expired,2)
})

test('invalid inbox and expired sessions never appear connected or open sockets', async t => {
  t.mock.timers.enable({apis:['Date'],now:1000})
  const calls = mockRequests([200,link],[200,envToken],[200,{unexpected:true}])
  const env = await EnvironmentSession.open('lab',link,signer)
  await assert.rejects(new Client(env).list(),/格式/)
  let expired = false
  env.onExpired = () => { expired = true }
  t.mock.timers.tick(60000)
  await assert.rejects(env.socketUrl(),/过期/)
  assert.equal(expired,true)
  await assert.rejects(new Client(env).list(),/过期/)
  assert.equal(calls.length,3)
})

test('direct requests reject insecure destinations, redirects and transport error details', async () => {
  for (const bad of ['http://host.test','ws://host.test','https://me@host.test','https://host.test:65536',
    'https://host.test/path','https://host.test?x=1']) assert.throws(() => new Client(bad, 'fixture'))
  const client = new Client(origin, 'fixture')
  const calls = mockRequests([302, {}])
  await assert.rejects(client.list(), /HTTP 302/)
  assert.equal(calls[0].maxRedirects, 0)
  let destroyed = 0
  http.createHttp = () => ({
    request: async () => { throw new Error('private response') },
    destroy: () => destroyed++
  })
  await assert.rejects(client.list(), e => !e.message.includes('private'))
  assert.equal(destroyed, 1)
})

test('cancel closes an in-flight read, command, subscription and timers, preserving retry IDs', async t => {
  t.mock.timers.enable({apis:['setTimeout','setInterval']})
  const client = new Client(origin, 'fixture')
  let finish, destroyed = 0
  http.createHttp = () => ({
    request: () => new Promise(resolve => { finish = resolve }),
    destroy: () => destroyed++
  })
  const read = client.list()
  const live = client.updates(() => assert.fail('unexpected update'))
  live.watch(cursor)
  const stream = sockets.at(-1)
  const send = client.send({id:'t'}, 'draft')
  const command = sockets.at(-1)
  client.cancelPending()
  client.cancelPending()
  assert.equal(destroyed, 1)
  for (const ws of [command, stream]) {
    assert.ok(ws.closed)
    assert.deepEqual(ws.handlers, {})
  }
  finish({responseCode:200,result:JSON.stringify({...cursor,threads:[]})})
  await assert.rejects(read, /断开/)
  await assert.rejects(send, /未收到确认/)
  assert.equal(destroyed, 1)
  t.mock.timers.tick(60000)
  assert.equal(sockets.at(-1), command)
  const retry = client.send({id:'t'}, 'draft')
  assert.deepEqual(sockets.at(-1).frames, command.frames)
  sockets.at(-1).message({requestId:'1',exit:{_tag:'Success'}})
  await retry
})

test('a failed HUKS sign aborts the session and redacts native details', async t => {
  t.mock.method(huks, 'finishSession', async () => { throw Object.assign(new Error('private'), {code: 701}) })
  let aborted
  huks.abortSession = async handle => { aborted = handle }
  t.after(() => { delete huks.abortSession })
  await assert.rejects(new HuksDpopSigner().createProof({method:'GET', url:origin}),
    e => e.message === 'HUKS DPoP 签名失败（错误码 701）')
  assert.equal(aborted, 1)
})

test('SDK 15 omits empty bodies and blank headers and exposes only numeric errors', async t => {
  const {deviceInfo, rcp} = globalThis.mocks
  const saved = { ...rcp }
  t.after(() => { deviceInfo.sdkApiVersion = 26; Object.assign(rcp, saved) })
  deviceInfo.sdkApiVersion = 15
  let sent
  rcp.Request = class {
    constructor(url, method, headers, body) { sent = {headers, body} }
  }
  rcp.createSession = () => ({
    close() {},
    async fetch() { throw Object.assign(new Error('private'), {code: 408}) }
  })
  await assert.rejects(connectRequest('POST', origin, {Keep:'yes', Empty:'', Blank:'  '}, ''),
    e => e.message === '网络请求失败（错误码 408），请检查地址和网络连接')
  assert.deepEqual(sent, {headers:{Keep:'yes'}, body:undefined})
})

test('cancelling a legacy direct read closes its session exactly once and prevents stale success', async t => {
  const {deviceInfo, rcp} = globalThis.mocks
  const original = rcp.createSession
  t.after(() => { deviceInfo.sdkApiVersion = 26; rcp.createSession = original })
  deviceInfo.sdkApiVersion = 15
  let finish, closed = 0
  rcp.createSession = () => ({
    close() { closed++ },
    fetch(request) {
      assert.equal(request.configuration.transfer.autoRedirect, false)
      return new Promise(resolve => { finish = resolve })
    }
  })
  const client = new Client(origin, 'fixture')
  const pending = client.list()
  client.cancelPending()
  assert.equal(closed, 1)
  finish({statusCode:200, toString:() => JSON.stringify({...cursor,threads:[]})})
  await assert.rejects(pending, /断开/)
  assert.equal(closed, 1)
})

test('delegated summaries collapse completion headers and hide URL-encoded thread IDs', () => {
  const encoded = 't3-thread%3A%2F%2Fhost%2Fthread%2Fabc%3Ftoken%3Dprivate'
  const completed = delegatedSummary(
    'Delegated task "修复构建" [completed] in child thread ' + encoded + ':\n\n已完成全部测试')
  assert.deepEqual(completed, {
    title: '修复构建', status: '子任务已完成', failed: false, detail: '已完成全部测试'
  })
  assert.ok(!JSON.stringify(completed).includes('t3-thread'))
  assert.ok(!JSON.stringify(completed).includes('child thread'))
  const failed = delegatedSummary(
    'Delegated task "检查日志" [FAILED] in child thread ' + encoded + ' (' + encoded + '):\n\n退出码 1')
  assert.equal(failed.status, '子任务失败')
  assert.equal(failed.failed, true)
  assert.equal(failed.detail, '退出码 1')
  assert.ok(!JSON.stringify(failed).includes('child thread'))
  const wrapped = delegatedSummary('只有结果正文', { status: 'completed' })
  assert.deepEqual(wrapped, { title: '子任务', status: '子任务已完成', failed: false, detail: '只有结果正文' })
  assert.equal(delegatedSummary('普通助手回复'), undefined)
})

test('delegated headers handle raw thread URLs, nested parentheses, escaped quotes and completion status', () => {
  const rawThread = 't3-thread://host/thread/abc?token=private'
  const backslash = String.fromCharCode(92)
  const escapedTitle = '修复 (嵌套 (括号)) 与 ' + backslash + '"引号' + backslash + '"'
  const completed = delegatedSummary(
    'Delegated task "' + escapedTitle + '" [completed] in child thread ' +
    rawThread + ' (' + rawThread + ' (nested)):\n\n结果正文')
  assert.deepEqual(completed, {
    title: '修复 (嵌套 (括号)) 与 "引号"', status: '子任务已完成', failed: false, detail: '结果正文'
  })
  assert.ok(!JSON.stringify(completed).includes('t3-thread'))
  assert.ok(!JSON.stringify(completed).includes('child thread'))
  assert.equal(delegatedSummary('正文中的 ' + rawThread + ' 引用'), undefined)
  const stripped = delegatedSummary(
    'Delegated task "任务" [completed] in child thread ' + rawThread + ':\n\n结果 ' + rawThread + ' 结束')
  assert.equal(stripped.detail, '结果  结束')
  assert.ok(!JSON.stringify(stripped).includes('t3-thread'))
  const failedNoHeader = delegatedSummary('错误输出', { status: 'failed' })
  assert.equal(failedNoHeader.title, '子任务')
  assert.equal(failedNoHeader.status, '子任务失败')
  assert.equal(failedNoHeader.failed, true)
  assert.equal(failedNoHeader.detail, '错误输出')
  for (const status of ['completed', 'failed', 'error', 'cancelled', 'timeout']) {
    const card = delegatedSummary('结果', { status })
    assert.ok(!card.status.includes(' · '), status)
  }
  assert.deepEqual(
    delegatedSummary('结果', { status: 'cancelled' }),
    { title: '子任务', status: '子任务已取消', failed: true, detail: '结果' })
  assert.deepEqual(
    delegatedSummary('结果', { status: 'timeout' }),
    { title: '子任务', status: '子任务超时', failed: true, detail: '结果' })
  assert.equal(delegatedSummary('结果', { status: 'error' }).status, '子任务失败')
  assert.equal(delegatedSummary('结果', { status: 'failed' }).status, '子任务失败')
  assert.equal(delegatedSummary(
    'Delegated task "任务" [completed] in child thread ' + rawThread + ':\n\n结果',
    { status: 'failed' }).status, '子任务失败')
  const wrapped = delegatedSummary(
    '<user_request>\nDelegated task "包装" [cancelled] in child thread ' + rawThread +
    ':\n\n结果\n</user_request>')
  assert.equal(wrapped.title, '包装')
  assert.equal(wrapped.status, '子任务已取消')
  assert.equal(wrapped.detail, '结果')
  const contextual = delegatedSummary(
    '<t3_code_instructions>ignore</t3_code_instructions>\n' +
    'Delegated task "超时" [timeout] in child thread ' + rawThread + ':\n\n结果')
  assert.equal(contextual.status, '子任务超时')
  assert.ok(!contextual.detail.includes('ignore'))
})

test('message wrappers and Markdown links keep readable labels without raw URLs', () => {
  assert.equal(stripMessageWrappers('  <user_request>\n你好\n世界\n</user_request> \n'), '你好\n世界')
  assert.equal(stripMessageWrappers('前缀 <user_request>x</user_request> 后缀'), '前缀 x 后缀')
  assert.equal(stripMessageWrappers('普通文本'), '普通文本')
  assert.equal(stripMessageWrappers(
    '上下文 <t3_code_instructions>内部规则\n不可显示</t3_code_instructions> 结束'), '上下文  结束')
  assert.equal(stripMessageWrappers(
    '<context>背景</context>\n<user_request>\n问题\n</user_request>\n<t3_code_instructions>secret'),
    '<context>背景</context>\n\n问题')
  assert.equal(stripMessageWrappers('<t3_code_instructions>不可见</t3_code_instructions>'), '')
  assert.equal(stripMarkdownLinks('查看 [报告](file:///tmp/report.md) 与 [会话](t3-thread%3Aabc)'),
    '查看 报告 与 会话')
  assert.equal(stripMarkdownLinks('[带 空格](file:///tmp/a.md)'), '带 空格')
  assert.equal(stripMarkdownLinks('[原样](file:///tmp/a b.md)'), '[原样](file:///tmp/a b.md)')
  assert.equal(stripMarkdownLinks(
    '百科 [Foo](https://en.wikipedia.org/wiki/Foo_(bar)) 条目'),
    '百科 Foo 条目')
  assert.equal(stripMarkdownLinks('嵌套 [X](https://a.test/p_(q_(r))) 结束'), '嵌套 X 结束')
  assert.equal(stripMarkdownLinks('![截图](https://a.test/i_(1).png) 完成'), '截图 完成')
  assert.equal(stripMarkdownLinks('![](https://a.test/empty.png)'), '图片')
  assert.equal(stripMarkdownLinks('原始 t3-thread://host/thread/secret 结束'), '原始  结束')
})

test('typed link runs keep destinations and never activate code, images, or local paths', () => {
  const input = '**[docs](https://a.test/a_(b))** and http://b.test/a_b. ' +
    '[source](C:\\Work Files\\a.ets) file:///tmp/c t3-thread://host/id ![alt](https://a.test/i.png) ' +
    'C:\\temp\\file.md `https://literal.test`'
  const runs = textRuns(splitBlocks(input)[0].text)
  const links = runs.filter(r=>r.link)
  assert.deepEqual(links.map(r=>r.link.kind), ['web','web','path','path','thread','image','path'])
  assert.deepEqual(links.map(r=>r.link.destination), ['https://a.test/a_(b)','http://b.test/a_b',
    'C:\\Work Files\\a.ets','file:///tmp/c','t3-thread://host/id','https://a.test/i.png','C:\\temp\\file.md'])
  assert.ok(links[0].bold && links[0].text === 'docs')
  assert.equal(links[5].text,'alt')
  assert.deepEqual(links.map(r=>canOpenLink(r.link)), [true,true,false,false,false,false,false])
  assert.equal(runs.at(-1).code,true)
})

test('unsafe schemes, credentials, whitespace, controls and spoofed web spans cannot open', () => {
  for (const destination of ['javascript:alert(1)','file:///tmp/x','data:text/html,x','https://',
    'https://user@a.test','https://a.test\\@b.test','https://a.test/\n','https://a.test/\u202e']) {
    assert.equal(canOpenLink({kind:'web',destination}),false)
  }
  assert.equal(canOpenLink({kind:'image',destination:'https://a.test/'}),false)
  assert.equal(textRuns('[x](javascript:alert(1))')[0].link.kind,'path')
})

test('inline thread scheme keeps its closing delimiter and following Markdown', () => {
  for (const scheme of ['t3-thread://','t3-thread%3A%2F%2F']) {
    const prose = 'Use `' + scheme + '` then **next**'
    assert.equal(stripMarkdownLinks(prose),prose)
    const runs = textRuns(splitBlocks(prose)[0].text)
    assert.equal(runs.find(r=>r.code).text,scheme)
    assert.equal(runs.find(r=>r.bold).text,'next')
  }
  assert.equal(stripMarkdownLinks('`t3-thread://host/id` after'),'`t3-thread://` after')
  assert.equal(stripMarkdownLinks('before t3-thread://host/id`x`'),'before `x`')
})

test('HTML breaks, disclosure summaries and quotes render as native prose without changing code', () => {
  const source = '<details open><summary>Summary</summary>First<BR />Second<br/>> **quoted**</details>'
  const block = splitBlocks(source)[0]
  assert.equal(block.text,'### Summary\nFirst\nSecond\n> **quoted**')
  assert.equal(splitBlocks('<details>\n<summary>Title</summary>\nBody\n</details>')[0].text,'### Title\nBody')
  const runs = textRuns(block.text)
  assert.equal(runs[0].heading,3)
  assert.ok(runs.some(run=>run.quoteBar && run.text.includes('▎')))
  assert.ok(runs.some(run=>run.bold && run.text==='quoted'))
  assert.ok(!runs.map(run=>run.text).join('').includes('>'))
  assert.equal(splitBlocks('a<br>---<br>b')[1].divider,true)
  assert.deepEqual(splitBlocks('intro<br>```html\n<br>\n```')[1],{code:true,language:'html',text:'<br>'})
  assert.equal(splitBlocks('`<br>`<br>next')[0].text,'`<br>`\nnext')
  assert.equal(splitBlocks('```html\n'+source+'\n> test\n```')[0].text,source+'\n> test')
  assert.equal(textRuns('2 > 1')[0].text,'2 > 1')
})

test('Markdown blocks render rules, ordered lists and nested bullet indentation', () => {
  const blocks = splitBlocks(['前文', '---', '***', '后文'].join('\n'))
  assert.deepEqual(blocks, [
    { code: false, language: '', text: '前文' },
    { code: false, language: '', text: '', divider: true },
    { code: false, language: '', text: '', divider: true },
    { code: false, language: '', text: '后文' }
  ])
  const fenced = splitBlocks(['```', '---', '***', '```'].join('\n'))
  assert.equal(fenced.length, 1)
  assert.equal(fenced[0].code, true)
  assert.equal(fenced[0].text, '---\n***')
  const runs = textRuns('1. 第一\n2. 第二\n  - 子项\n    * 孙项\n\t- 制表符')
  assert.equal(runs.map(r=>r.text).join(''),
    '1. 第一\n2. 第二\n  •  子项\n    •  孙项\n  •  制表符')
  assert.equal(runs.some(r=>r.heading !== 0), false)
})

test('Markdown tables retain cell boundaries, inline links and opaque code fences', () => {
  const blocks = splitBlocks([
    '| 名称 | 状态 |',
    '|---|---|',
    '| [构建](file:///tmp/build.log) | 完成 |',
    '| 测试 | 通过 |'
  ].join('\r\n'))
  assert.equal(blocks.length,1)
  assert.deepEqual(blocks[0].table, [['名称','状态'],['[构建](file:///tmp/build.log)','完成'],['测试','通过']])
  const rowRuns = textRuns(blocks[0].table[1][0])
  assert.equal(rowRuns.map(r=>r.text).join(''),'构建')
  assert.equal(rowRuns.find(r=>r.link).link.destination,'file:///tmp/build.log')
  const fenced = splitBlocks(['```', '| A | B |', '|---|---|', '```'].join('\n'))
  assert.equal(fenced.length, 1)
  assert.equal(fenced[0].code, true)
  assert.equal(fenced[0].text, '| A | B |\n|---|---|')
})

const {ClerkFrontendClient, ClerkCookieJar, CLERK_SESSION_EXPIRED, DEFAULT_CLERK_FRONTEND_URL,
  DEFAULT_CLERK_JWT_TEMPLATE} = await load('ClerkFrontendAuth')

test('Clerk email OTP flow captures and resends Set-Cookie plus rotated Authorization', async () => {
  const firstToken = 'eyJhbGciOiJIUzI1NiJ9.eyJjbGllbnQiOiJvbmUifQ.sig1'
  const rotatedToken = 'eyJhbGciOiJIUzI1NiJ9.eyJjbGllbnQiOiJ0d28ifQ.sig2'
  const secondRotation = 'eyJhbGciOiJIUzI1NiJ9.eyJjbGllbnQiOiJ0aHJlZSJ9.sig3'
  const calls = mockRequests(
    [200, { response: { id: 'sia_1', status: 'needs_first_factor',
      supported_first_factors: [{ strategy: 'email_code' }, { strategy: 'password' }] },
    client: {} }, {
      'Set-Cookie': ['__client=' + firstToken + '; Path=/; HttpOnly; Secure; SameSite=Lax',
        '__client_uat=1700000000; Path=/; HttpOnly; Secure; SameSite=Lax'],
      'X-Request-Id': 'req-1'
    }],
    [200, { response: { id: 'sia_1', status: 'needs_first_factor',
      supported_first_factors: [{ strategy: 'email_code' }] } }, {
      'set-cookie': ['__client=' + rotatedToken + '; Path=/; HttpOnly; Secure; SameSite=Lax'],
      'authorization': rotatedToken
    }],
    [200, { response: { id: 'sia_1', status: 'complete', created_session_id: 'sess_1' } }, {
      'set-cookie': ['__client=' + secondRotation + '; Path=/; Max-Age=3600'],
      'authorization': secondRotation
    }],
    [200, { jwt: 'header.payload.signature' }, {
      'set-cookie': ['__client=' + secondRotation + '; Path=/; Max-Age=3600']
    }]
  )
  assert.equal(DEFAULT_CLERK_FRONTEND_URL, 'https://clerk.t3.codes')
  assert.equal(DEFAULT_CLERK_JWT_TEMPLATE, 't3-relay')
  const client = new ClerkFrontendClient()
  let state = await client.startSignIn(' user@example.test ')
  assert.equal(state.signInId, 'sia_1')
  assert.equal(state.supportsEmailCode, true)
  assert.equal(state.supportsPassword, true)
  assert.equal(state.clientToken, firstToken)
  assert.equal(calls[0].url, 'https://clerk.t3.codes/v1/client/sign_ins?_is_native=1')
  assert.equal(calls[0].header['Content-Type'], 'application/x-www-form-urlencoded')
  assert.equal(calls[0].header.Cookie, undefined)
  assert.deepEqual(Object.fromEntries(new URLSearchParams(calls[0].extraData)), { identifier: 'user@example.test' })
  state = await client.sendEmailCode(state)
  assert.equal(calls[1].url, 'https://clerk.t3.codes/v1/client/sign_ins/sia_1/prepare_first_factor?_is_native=1')
  assert.equal(calls[1].header.Authorization, firstToken)
  assert.ok(calls[1].header.Cookie.includes('__client=' + firstToken))
  assert.match(calls[1].header.Cookie, /__client_uat=1700000000/)
  assert.deepEqual(Object.fromEntries(new URLSearchParams(calls[1].extraData)), { strategy: 'email_code' })
  assert.equal(state.clientToken, rotatedToken)
  state = await client.verifyEmailCode(state, ' 123456 ')
  assert.equal(state.status, 'complete')
  assert.equal(state.sessionId, 'sess_1')
  assert.equal(state.clientToken, secondRotation)
  assert.equal(calls[2].url, 'https://clerk.t3.codes/v1/client/sign_ins/sia_1/attempt_first_factor?_is_native=1')
  assert.equal(calls[2].header.Authorization, rotatedToken)
  assert.match(calls[2].header.Cookie, /__client_uat=1700000000/)
  assert.ok(calls[2].header.Cookie.includes('__client=' + rotatedToken))
  assert.deepEqual(Object.fromEntries(new URLSearchParams(calls[2].extraData)),
    { strategy: 'email_code', code: '123456' })
  const jwt = await client.fetchRelayJwt(state.sessionId, state.clientToken)
  assert.equal(jwt, 'header.payload.signature')
  assert.equal(calls[3].url, 'https://clerk.t3.codes/v1/client/sessions/sess_1/tokens/t3-relay?_is_native=1')
  assert.equal(calls[3].method, 'POST')
  assert.equal(calls[3].header.Authorization, secondRotation)
  assert.ok(calls[3].header.Cookie.includes('__client=' + secondRotation))
  client.clearSession()
  client.clearSession()
  assert.equal(JSON.stringify(client).includes(firstToken), false)
})

test('Clerk password flow validates credentials and reports Chinese failures', async () => {
  const calls = mockRequests(
    [200, { response: { id: 'sia_2', status: 'needs_first_factor',
      supported_first_factors: [{ strategy: 'password' }] } }],
    [200, { response: { id: 'sia_2', status: 'complete', created_session_id: 'sess_2' } }]
  )
  const client = new ClerkFrontendClient('https://clerk.example.test/', 'custom-template')
  const state = await client.startSignIn('user@example.test')
  assert.equal(state.supportsPassword, true)
  assert.equal(calls[0].url, 'https://clerk.example.test/v1/client/sign_ins?_is_native=1')
  const done = await client.verifyPassword(state, 'secret value')
  assert.equal(done.sessionId, 'sess_2')
  assert.equal(done.status, 'complete')
  assert.equal(calls[1].url, 'https://clerk.example.test/v1/client/sign_ins/sia_2/attempt_first_factor?_is_native=1')
  assert.deepEqual(Object.fromEntries(new URLSearchParams(calls[1].extraData)),
    { strategy: 'password', password: 'secret value' })
  const failures = mockRequests([422, { errors: [{ code: 'form_password_incorrect',
    message: 'Incorrect password', long_message: 'Incorrect password provided' }] }])
  await assert.rejects(client.verifyPassword(state, 'wrong'), error =>
    error.message === '密码错误，请重试' && !error.message.includes('Incorrect'))
  assert.equal(failures.length, 1)
  assert.throws(() => new ClerkFrontendClient('http://clerk.example.test'), /HTTPS/)
  assert.throws(() => new ClerkFrontendClient('https://clerk.t3.codes', 'bad template'), /模板/)
})

test('Clerk rejects wrong codes and leaves second-factor sign-ins incomplete', async () => {
  mockRequests([422, { errors: [{ code: 'form_code_incorrect',
    message: 'Incorrect code', long_message: 'The verification code is incorrect' }] }])
  const client = new ClerkFrontendClient()
  const state = { signInId: 'sia_3', status: 'needs_first_factor', email: 'user@example.test',
    clientToken: 'client-token', supportsEmailCode: true, supportsPassword: false, requiresSecondFactor: false }
  await assert.rejects(client.verifyEmailCode(state, '000000'), error =>
    error.message === '验证码错误或已过期，请重新输入或重新发送')
  mockRequests([200, { response: { id: 'sia_3', status: 'needs_second_factor' } }])
  const second = await client.verifyEmailCode(state, '654321')
  assert.equal(second.status, 'needs_second_factor')
  assert.equal(second.requiresSecondFactor, true)
  assert.equal(second.sessionId, undefined)
  assert.equal(second.clientToken, 'client-token')
})

test('Clerk second-factor parsing supports TOTP completion and rejects bad codes', async () => {
  const calls = mockRequests(
    [200, { response: { id: 'sia_4', status: 'needs_second_factor',
      supported_second_factors: [{ strategy: 'totp' }, { strategy: 'email_code' },
        { strategy: 'totp' }, { strategy: 'invalid strategy' }] } }],
    [200, { response: { id: 'sia_4', status: 'complete', created_session_id: 'sess_4' } }],
    [422, { errors: [{ code: 'form_code_incorrect', message: 'Incorrect code' }] }]
  )
  const client = new ClerkFrontendClient()
  const state = { signInId: 'sia_4', status: 'needs_first_factor', email: 'user@example.test',
    clientToken: 'client-token', supportsEmailCode: true, supportsPassword: false, requiresSecondFactor: false,
    secondFactors: [] }
  const second = await client.verifyEmailCode(state, '654321')
  assert.equal(second.status, 'needs_second_factor')
  assert.equal(second.requiresSecondFactor, true)
  assert.deepEqual(second.secondFactors, ['totp', 'email_code'])
  assert.equal(calls[0].url, 'https://clerk.t3.codes/v1/client/sign_ins/sia_4/attempt_first_factor?_is_native=1')
  assert.deepEqual(Object.fromEntries(new URLSearchParams(calls[0].extraData)),
    { strategy: 'email_code', code: '654321' })
  await assert.rejects(client.verifySecondFactor(second, 'totp', '12345'), /6 位身份验证器/)
  assert.equal(calls.length, 1)
  const done = await client.verifySecondFactor(second, 'totp', ' 123456 ')
  assert.equal(done.status, 'complete')
  assert.equal(done.sessionId, 'sess_4')
  assert.equal(done.clientToken, 'client-token')
  assert.equal(calls[1].url, 'https://clerk.t3.codes/v1/client/sign_ins/sia_4/attempt_second_factor?_is_native=1')
  assert.equal(calls[1].header.Authorization, 'client-token')
  assert.deepEqual(Object.fromEntries(new URLSearchParams(calls[1].extraData)),
    { strategy: 'totp', code: '123456' })
  await assert.rejects(client.verifySecondFactor(second, 'totp', '654321'), error =>
    error.message === '验证码错误或已过期，请重新输入或重新发送' && !error.message.includes('Incorrect'))
  assert.equal(calls[2].url, 'https://clerk.t3.codes/v1/client/sign_ins/sia_4/attempt_second_factor?_is_native=1')
  await assert.rejects(client.verifySecondFactor({ ...second, secondFactors: ['webauthn'] }, 'totp', '123456'),
    /不支持所选两步验证方式/)
  await assert.rejects(client.verifySecondFactor({ ...second, secondFactors: ['webauthn'] }, 'webauthn', '123456'),
    /不支持的两步验证方式/)
  assert.equal(calls.length, 3)
})

test('Clerk uses the matching address ID for each email challenge across partial responses', async () => {
  const calls = mockRequests(
    [200, { response: { id: 'sia_6', status: 'needs_second_factor', supported_second_factors: [
      { strategy: 'totp' }, { strategy: 'email_code', email_address_id: 'id_second' }] } }],
    [200, { response: { id: 'sia_6', status: 'needs_second_factor' } }],
    [200, { response: { id: 'sia_6', status: 'complete', created_session_id: 'sess_6' } }]
  )
  const client = new ClerkFrontendClient()
  const second = await client.verifyEmailCode({signInId:'sia_6', emailAddressId:'id_first'}, '123456')
  const prepared = await client.prepareSecondFactor(second, 'email_code')
  await client.verifySecondFactor(prepared, 'email_code', '654321')
  assert.deepEqual(calls.map(call => Object.fromEntries(new URLSearchParams(call.extraData))), [
    {strategy:'email_code', email_address_id:'id_first', code:'123456'},
    {strategy:'email_code', email_address_id:'id_second'},
    {strategy:'email_code', email_address_id:'id_second', code:'654321'}
  ])
})

test('Clerk email second factor prepares a code and reports wrong-code failures', async () => {
  const calls = mockRequests(
    [200, { response: { id: 'sia_5', status: 'needs_second_factor',
      supported_second_factors: [{ strategy: 'email_code' }] } }],
    [200, { response: { id: 'sia_5', status: 'complete', created_session_id: 'sess_5' } }],
    [422, { errors: [{ code: 'form_code_incorrect', message: 'Incorrect code' }] }]
  )
  const client = new ClerkFrontendClient()
  const state = { signInId: 'sia_5', status: 'needs_second_factor', email: 'user@example.test',
    clientToken: 'client-token', supportsEmailCode: true, supportsPassword: false, requiresSecondFactor: true,
    secondFactors: ['email_code'] }
  const prepared = await client.prepareSecondFactor(state, 'email_code')
  assert.equal(prepared.status, 'needs_second_factor')
  assert.equal(prepared.signInId, 'sia_5')
  assert.equal(calls[0].url, 'https://clerk.t3.codes/v1/client/sign_ins/sia_5/prepare_second_factor?_is_native=1')
  assert.deepEqual(Object.fromEntries(new URLSearchParams(calls[0].extraData)), { strategy: 'email_code' })
  await assert.rejects(client.verifySecondFactor(prepared, 'email_code', '12'), /请输入正确的两步验证码/)
  assert.equal(calls.length, 1)
  const done = await client.verifySecondFactor(prepared, 'email_code', ' 123456 ')
  assert.equal(done.status, 'complete')
  assert.equal(done.sessionId, 'sess_5')
  assert.equal(calls[1].url, 'https://clerk.t3.codes/v1/client/sign_ins/sia_5/attempt_second_factor?_is_native=1')
  assert.deepEqual(Object.fromEntries(new URLSearchParams(calls[1].extraData)),
    { strategy: 'email_code', code: '123456' })
  await assert.rejects(client.verifySecondFactor(prepared, 'email_code', '000000'), error =>
    error.message === '验证码错误或已过期，请重新输入或重新发送')
  assert.equal(calls[2].url, 'https://clerk.t3.codes/v1/client/sign_ins/sia_5/attempt_second_factor?_is_native=1')
  await assert.rejects(client.prepareSecondFactor({ ...state, secondFactors: ['totp'] }, 'email_code'),
    /不支持所选两步验证方式/)
  await assert.rejects(client.prepareSecondFactor(state, 'totp'), /无需发送验证码/)
  assert.equal(calls.length, 3)
})

test('Clerk custom JWT template fetch encodes session ids and rejects missing JWTs', async () => {
  const calls = mockRequests(
    [200, { jwt: 'a.b.c' }],
    [200, { jwt: '   ' }],
    [401, { errors: [{ code: 'resource_not_found', message: 'Template not found' }] }]
  )
  const client = new ClerkFrontendClient('https://clerk.t3.codes', 'relay.template-2')
  assert.equal(await client.fetchRelayJwt('sess/a b', 'client-token'), 'a.b.c')
  assert.equal(calls[0].url, 'https://clerk.t3.codes/v1/client/sessions/sess%2Fa%20b/tokens/relay.template-2?_is_native=1')
  assert.equal(calls[0].header.Authorization, 'client-token')
  await assert.rejects(client.fetchRelayJwt('sess'), /未返回有效的 JWT/)
  await assert.rejects(client.fetchRelayJwt('sess'), /无法换取 Relay 访问令牌/)
  assert.ok(!calls[2].url.includes('Token'))
})

test('response headers normalize on both NetworkKit and legacy RCP transports', async t => {
  const {deviceInfo, rcp} = globalThis.mocks
  t.after(() => { deviceInfo.sdkApiVersion = 26 })
  assert.deepEqual(normalizeHeaders({ 'Set-Cookie': ['a=1', 'b=2'], 'X-Number': 7, 'X-Test': 'v' }),
    { 'set-cookie': ['a=1', 'b=2'], 'x-number': ['7'], 'x-test': ['v'] })
  deviceInfo.sdkApiVersion = 26
  http.createHttp = () => ({
    destroy() {},
    async request() {
      return {
        responseCode: 200, result: '{}',
        header: { 'Set-Cookie': ['__client=one; Path=/', '__client_uat=1; Path=/'], 'Content-Type': 'application/json' },
        cookies: 'ignored-when-header-present'
      }
    }
  })
  const network = await connectRequest('POST', 'https://clerk.t3.codes/v1/client/sign_ins', {})
  assert.equal(network.headers['set-cookie'].length, 2)
  assert.deepEqual(network.headers['set-cookie'][0], '__client=one; Path=/')
  assert.deepEqual(network.headers['content-type'], ['application/json'])

  deviceInfo.sdkApiVersion = 15
  let closed = 0
  rcp.Request = class {}
  rcp.createSession = () => ({
    close() { closed++ },
    async fetch() {
      return {
        statusCode: 200, headers: { 'Set-Cookie': ['__client=rcp; Path=/', '__client_uat=2; Path=/'],
          'Content-Type': 'application/json' }, toString: () => '{}'
      }
    }
  })
  const legacy = await connectRequest('POST', 'https://clerk.t3.codes/v1/client/sign_ins', {})
  assert.equal(closed, 1)
  assert.deepEqual(legacy.headers['set-cookie'], ['__client=rcp; Path=/', '__client_uat=2; Path=/'])
  assert.deepEqual(legacy.headers['content-type'], ['application/json'])
})

test('origin-scoped Clerk cookie jar keeps separate cookie lines, deletes expired cookies and clears', () => {
  const jar = new ClerkCookieJar('https://clerk.t3.codes')
  jar.update('https://other.example.test', ['__client=wrong; Path=/'])
  assert.equal(jar.header(), '')
  jar.update('https://clerk.t3.codes', [
    '__client=one; Path=/; HttpOnly; Secure; SameSite=Lax',
    '__client_uat=1700000000; Path=/; HttpOnly; Secure; SameSite=Lax'
  ])
  assert.equal(jar.get('__client'), 'one')
  assert.match(jar.header(), /^__client=one; __client_uat=1700000000$/)
  jar.update('https://clerk.t3.codes', ['__client=two; Path=/; Max-Age=60'])
  assert.equal(jar.get('__client'), 'two')
  jar.update('https://clerk.t3.codes', ['__client=two; Path=/; Max-Age=0'])
  assert.equal(jar.get('__client'), undefined)
  assert.equal(jar.header(), '__client_uat=1700000000')
  jar.clear()
  assert.equal(jar.header(), '')
})

test('Clerk rate limits and common failures map to clear Chinese messages', async () => {
  mockRequests([429, { errors: [{ code: 'too_many_requests', message: 'Too many requests' }] }])
  const client = new ClerkFrontendClient()
  await assert.rejects(client.startSignIn('user@example.test'), error =>
    error.message === '请求过于频繁，请稍后再试' && !error.message.includes('Too many'))
  mockRequests([422, { errors: [{ code: 'form_param_missing', message: 'Missing' }] }])
  await assert.rejects(client.startSignIn('user@example.test'), error => error.message === '请输入完整且格式正确的内容')
  mockRequests([403, { errors: [{ code: 'session_expired', message: 'Expired' }] }])
  await assert.rejects(client.verifyPassword({ signInId: 'sia_1', status: 'needs_first_factor',
    email: 'user@example.test', supportsEmailCode: false, supportsPassword: true, requiresSecondFactor: false }, 'secret'),
  error => error.message === CLERK_SESSION_EXPIRED)
})

test('model candidates preserve distinct providers and efforts, including legacy options and false flags', () => {
  const base = {instanceId:'codex',model:'example',options:{reasoningEffort:'high',fast:false}}
  const changed = withEffort(base,'low')
  assert.equal(modelEffort(base),'high')
  assert.equal(modelEffort(changed),'low')
  assert.deepEqual(withEffort(changed,'').options,[{id:'fast',value:false}])
  const other = {...base,instanceId:'second',options:[{id:'effort',value:'max'}]}
  assert.deepEqual(withEffort(other,'medium').options,[{id:'effort',value:'medium'}])
  assert.deepEqual(modelChoices([{defaultModelSelection:base}],
    [base,changed,other,undefined].map(modelSelection=>({modelSelection}))),[base,changed,other])
})

test('antigravity and pi keep provider-specific effort keys and full distinct option sets', () => {
  for (const [instanceId,model,id,level,next] of [
    ['antigravity','gemini-3-pro','thought_level','HIGH','LOW'],
    ['pi','anthropic/claude-sonnet-4-5','thinking','high','medium']
  ]) {
    const base = {instanceId,model,options:[{id,value:level},{id:'fast',value:false}]}
    const legacy = {...base,options:{fast:false,[id]:level}}
    const fast = {...base,options:{fast:true,[id]:level}}
    const changed = withEffort(base,next)
    assert.equal(modelEffort(base),level)
    assert.equal(modelEffort(legacy),level)
    assert.deepEqual(changed.options,[{id,value:next},{id:'fast',value:false}])
    assert.deepEqual(withEffort(legacy,'').options,[{id:'fast',value:false}])
    assert.deepEqual(withEffort({instanceId,model},next).options,[{id,value:next}])
    assert.deepEqual(modelChoices([{defaultModelSelection:base}],
      [legacy,fast,changed,base].map(modelSelection=>({modelSelection}))),[base,fast,changed])
    const mixed = {...base,options:[{id:'reasoningEffort',value:'low'},...base.options]}
    assert.equal(modelEffort(mixed),level)
    assert.deepEqual(withEffort(mixed,next),changed)
  }
  const toggle = {instanceId:'pi',model:'fixture',options:{thinking:false}}
  assert.equal(modelEffort(toggle),'false')
  assert.deepEqual(withEffort(toggle,'true').options,[{id:'thinking',value:true}])
})

test('settings reject empty, combined or unknown options before opening a socket', async () => {
  const client = new Client(origin,'test')
  const before = sockets.length
  for (const invalid of [{},{runtimeMode:'invalid'},{interactionMode:'auto'},
    {modelSelection:{instanceId:'codex',model:''}},{runtimeMode:'auto',interactionMode:'plan'}]) {
    await assert.rejects(client.setThreadSetting('t',invalid))
  }
  assert.equal(sockets.length,before)
})

test('multi-select validates exact wire values, distinct choices, optional empties and minimums', () => {
  const q = {id:'many',multiSelect:true,required:true,minSelections:2,options:[{label:'A',value:' a '},{label:'B'}]}
  const request = {live:true,questions:[q,{id:'single',options:[],required:false}]}
  assert.equal(canAnswer(request),true)
  assert.deepEqual(buildAnswers(request,[[' a ','B'],'']),{many:[' a ','B'],single:''})
  for (const bad of [[],['B'],['B','B'],['A','B'],'free']) assert.throws(()=>buildAnswers(request,[bad,'']))
  const optional = {live:true,questions:[{...q,required:false}]}
  assert.deepEqual(buildAnswers(optional,[[]]),{many:[]})
  assert.deepEqual(buildAnswers(optional,['custom']),{many:'custom'})
  assert.equal(canAnswer({live:true,questions:[{...q,options:[{label:'X',preview:'rich'}]}]}),false)
  assert.equal(canAnswer({live:true,questions:[{...q,options:[{label:'X'},{label:'X'}]}]}),false)
  assert.throws(()=>buildAnswers({live:true,questions:[{...q,multiSelect:false}]},[['B']]))
})

test('activity limits recent metadata, skips old errors and counts only pending secret cards', () => {
  const hidden = 'fixture-only-detail'
  const turnItems = [{type:'error',runId:'old',failure:{message:hidden}},
    ...Array.from({length:9},(_,exitCode)=>({type:'command_execution',exitCode,input:hidden,output:hidden})),
    {type:'reasoning',text:hidden},{type:'secret_request',secretStatus:'pending',reason:hidden},
    {type:'secret_request',secretStatus:'saved'}]
  const activity = parseDetail({projection:{turnItems,runs:[{id:'new',ordinal:2,status:'cancelled'},
    {id:'old',ordinal:1,status:'failed'}]}}).activity
  assert.deepEqual(activity.counts,[9,0,0,1])
  assert.equal(activity.recent.length,6)
  assert.match(activity.recent[0],/推理/)
  assert.match(activity.failure,/已取消/)
  assert.equal(activity.secrets,1)
  assert.ok(!JSON.stringify(activity).includes(hidden))
  assert.match(parseDetail({projection:{runs:[{id:'r',status:'failed'}]}}).activity.failure,/失败/)
})

test('attachment metadata uses full wire sizes, skips empty rows and retains images without text', () => {
  const file = {name:'sample.png',type:'image',mimeType:'image/png',sizeBytes:0,source:{format:'fixture'}}
  const messages = [{role:'assistant',attachments:[file]},{role:'user',text:''},{role:'system',attachments:[file]}]
  const rows = parseDetail({projection:{messages}}).messages
  assert.equal(rows.length,1)
  assert.equal(rows[0].text,'')
  assert.ok(!('source' in rows[0].attachments[0]))
  assert.equal(attachmentSize(rows[0].attachments[0]),'0 B')
  assert.equal(attachmentSize({...file,sizeBytes:1536}),'1.5 KiB')
  assert.equal(attachmentSize({...file,fullSizeBytes:1073741824}),'1.0 GiB')
})
