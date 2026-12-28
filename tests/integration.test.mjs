import { test } from 'node:test'
import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import { load } from './arkts.mjs'
import { startMockHost } from './mock_t3_host.mjs'

// Map a single reserved test origin at the OS boundary. Production code must
// still request HTTPS/WSS. The loopback host never receives an auth header.
const origin = 'https://fixture.invalid'
function network(host) {
  const http = {
    HttpDataType: { STRING: 1 }, RequestMethod: { GET: 'GET' },
    createHttp() {
      const controller = new AbortController()
      return {
        async request(url, options) {
          assert.ok(url.startsWith(origin + '/'))
          assert.equal(options.maxRedirects, 0)
          assert.equal(options.header.Authorization, 'Bearer fixture')
          const response = await fetch(host.origin + url.slice(origin.length), {
            headers: { 'x-t3-orchestration-protocol': options.header['x-t3-orchestration-protocol'] },
            signal: controller.signal, redirect: 'error'
          })
          return { responseCode: response.status, result: await response.text() }
        },
        destroy() { controller.abort() }
      }
    }
  }
  const webSocket = {
    createWebSocket() {
      const handlers = {}
      let ws
      return {
        on(name, fn) { handlers[name] = fn },
        off(name) { delete handlers[name] },
        async connect(url, options) {
          assert.equal(url, 'wss://fixture.invalid/ws?orchestrationProtocol=2')
          assert.equal(options.header.Authorization, 'Bearer fixture')
          ws = new WebSocket(host.origin.replace('http:', 'ws:') + new URL(url).pathname + new URL(url).search)
          ws.onopen = () => handlers.open?.()
          ws.onmessage = event => handlers.message?.(null, event.data)
          ws.onerror = () => handlers.error?.()
          ws.onclose = () => handlers.close?.()
          return true
        },
        async send(data) { ws.send(data); return true },
        async close() { ws?.close() }
      }
    }
  }
  return { http, webSocket, deviceInfo: { sdkApiVersion: 26 },
    url: { URL: { parseURL: value => new URL(value) } },
    util: { generateRandomUUID: randomUUID, TextEncoder, Base64Helper: class {} } }
}

async function fixture(t) {
  const host = await startMockHost()
  t.after(() => host.close())
  // The kit module retains its exported objects across tests.
  const boundary = network(host)
  if (!globalThis.mocks) globalThis.mocks = boundary
  else {
    Object.assign(globalThis.mocks.http, boundary.http)
    Object.assign(globalThis.mocks.webSocket, boundary.webSocket)
  }
  const {Client} = await load('T3')
  const client = new Client(origin,'fixture')
  t.after(() => client.cancelPending())
  return {host,client}
}

test('loopback lifecycle creates, sends, stops, settles, archives, restores and deletes', async t => {
  const {client} = await fixture(t)
  const [project] = (await client.list()).projects
  const created = await client.createThread(project,'Lifecycle')
  await client.send(created,'first')
  const running = (await client.list()).threads.find(t=>t.id === created.id)
  assert.ok(running.activeRunId)
  await client.stopThread(running,running.activeRunId)
  assert.equal((await client.detail(created.id)).activeRunId,undefined)
  await client.settleThread(running)
  await client.archiveThread(created.id)
  const archived = await client.list()
  assert.equal(archived.threads.length,1)
  assert.equal(archived.archivedThreads[0].id,created.id)
  assert.ok(archived.archivedThreads[0].settledAt)
  await client.unarchiveThread(created.id)
  assert.equal((await client.list()).threads.length,2)
  await client.deleteThread(created.id)
  assert.equal((await client.list()).threads.length,1)
  await assert.rejects(client.detail(created.id),/404/)
})

test('inbox → chat → lost confirmation → retry → approval & input → push → resume', {timeout: 15000}, async t => {
  const {host,client} = await fixture(t)
  let changes = 0
  const states = []
  const live = client.updates(() => changes++, state => states.push(state))
  const { stats } = host
  const shell = await client.list()
  assert.equal(shell.threads.length, 1)
  live.watch(shell)
  await t.waitFor(() => assert.ok(stats.subscriptions.length === 1))
  assert.equal(stats.subscriptions[0].tag, 'orchestration.subscribeShell')
  const [thread] = shell.threads
  const refresh = async () => {
    const data = await client.detail(thread.id)
    live.watch(data, thread.id)
    return data
  }
  assert.equal((await refresh()).messages.length, 0)
  await t.waitFor(() => assert.ok(stats.subscriptions.length === 2))
  assert.equal(states.at(-1), '实时')
  assert.equal(stats.subscriptions[1].tag, 'orchestration.subscribeThread')
  host.loseNextConfirmation()
  await assert.rejects(client.send(thread, 'test message'), /未收到确认/)
  await client.send(thread, 'test message')
  assert.equal(stats.duplicates, 1)
  assert.equal(stats.accepted, 1)
  const pending = await refresh()
  assert.deepEqual(pending.messages.map(m => m.text), ['test message'])
  assert.ok(pending.activeRunId)
  assert.equal(pending.approvals.length, 1)
  assert.equal(pending.inputs.length, 1)
  await client.decide(thread, pending.approvals[0], 'accept')
  const approved = await refresh()
  assert.equal(approved.approvals.length, 0)
  assert.equal(approved.inputs.length, 1)
  await client.answer(thread, approved.inputs[0], ['all'])
  assert.equal((await refresh()).inputs.length, 0)
  assert.equal(stats.accepted, 3)
  await t.waitFor(() => assert.ok(stats.acknowledgements === 3 && changes === 3))
  host.assistant('in progress')
  await t.waitFor(() => assert.ok(changes === 4 && stats.acknowledgements === 4))
  const latest = await refresh()
  assert.equal(latest.messages.at(-1).text, 'in progress')
  host.disconnect()
  host.assistant('finished offline', true)
  await t.waitFor(() => assert.ok(changes === 5 && stats.acknowledgements === 5), { timeout: 5000 })
  assert.ok(states.includes('重连中'))
  assert.equal(states.at(-1), '实时')
  assert.deepEqual(stats.subscriptions[2], {
    tag: 'orchestration.subscribeThread', threadId: thread.id,
    eventLogId: latest.eventLogId, afterSequence: latest.snapshotSequence
  })
  const recovered = await refresh()
  assert.equal(recovered.messages.at(-1).text, 'finished offline')
  assert.equal(recovered.activeRunId, undefined)
  assert.equal(recovered.snapshotSequence, latest.snapshotSequence + 1)
})

test('loopback round-trips the three V2 setting commands without changing unrelated fields', async t => {
  const {client} = await fixture(t)
  const [thread] = (await client.list()).threads
  const modelSelection = {instanceId:'codex',model:'local',options:[{id:'reasoningEffort',value:'high'}]}
  for (const runtimeMode of ['auto-accept-edits','auto','full-access','approval-required']) {
    await client.setThreadSetting(thread.id,{runtimeMode})
    assert.equal((await client.detail(thread.id)).runtimeMode,runtimeMode)
  }
  await client.setThreadSetting(thread.id,{interactionMode:'plan'})
  await client.setThreadSetting(thread.id,{modelSelection})
  const detail = await client.detail(thread.id)
  assert.equal(detail.interactionMode,'plan')
  assert.equal(detail.runtimeMode,'approval-required')
  assert.deepEqual(detail.modelSelection,modelSelection)
  await client.setThreadSetting(thread.id,{interactionMode:'default'})
  assert.equal((await client.list()).threads[0].interactionMode,'default')
})

test('loopback attachment-only timeline, failure, sensitive notice and checked answer values', async t => {
  const {client,host} = await fixture(t)
  host.advancedTimeline()
  const [thread] = (await client.list()).threads
  const result = await client.detail(thread.id)
  assert.equal(result.messages[0].attachments[0].name,'report.pdf')
  assert.deepEqual(result.activity.counts,[1,1,1,1])
  assert.match(result.activity.failure,/权限不足/)
  assert.equal(result.activity.secrets,1)
  await client.answer(thread,result.inputs[0],[['a','b']])
  assert.equal((await client.detail(thread.id)).inputs.length,0)
  assert.equal((await client.list()).threads[0].pendingRuntimeRequest,undefined)
})
