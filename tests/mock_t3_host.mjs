// Loopback-only protocol v2 fixture. Only the JSON frames used by Client and
// LiveUpdates are supported. No external packages or application credentials.
import { createServer } from 'node:http'
import { createHash } from 'node:crypto'
import { once } from 'node:events'

function upgrade(socket, key, head, receive) {
  const accept = createHash('sha1').update(key + '258EAFA5-E914-47DA-95CA-C5AB0DC85B11').digest('base64')
  socket.write('HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\n' +
    'Connection: Upgrade\r\nSec-WebSocket-Accept: ' + accept + '\r\n\r\n')
  const write = (opcode, bytes) => {
    if (!socket.writable) return
    const n = bytes.length
    const header = n < 126 ? [128 | opcode, n] : [128 | opcode, 126, n >> 8, n & 255]
    socket.write(Buffer.concat([Buffer.from(header), bytes]))
  }
  const send = value => write(1, Buffer.from(JSON.stringify(value)))
  let buffer = Buffer.alloc(0)
  function parse(chunk) {
    buffer = Buffer.concat([buffer, chunk])
    while (buffer.length >= 2) {
      const opcode = buffer[0] & 15
      let size = buffer[1] & 127
      // Node's client sends masked, unfragmented messages. Bound the fixture to 64 KiB.
      if ((buffer[0] & 240) !== 128 || !(buffer[1] & 128) || size === 127) return socket.destroy()
      const offset = size === 126 ? 4 : 2
      if (buffer.length < offset + 4) return
      if (size === 126) size = buffer.readUInt16BE(2)
      if (buffer.length < offset + 4 + size) return
      const bytes = buffer.subarray(offset + 4, offset + 4 + size)
      for (let i = 0; i < size; i++) bytes[i] ^= buffer[offset + i % 4]
      buffer = buffer.subarray(offset + 4 + size)
      if (opcode === 8) {
        write(8, bytes)
        return socket.end()
      }
      if (opcode === 9) write(10, bytes)
      else if (opcode === 1) {
        try {
          receive(JSON.parse(bytes.toString()), send)
        } catch {
          return socket.destroy()
        }
      } else return socket.destroy()
    }
  }
  socket.on('data', parse)
  parse(head)
}

export async function startMockHost() {
  const project = { id: 'lab', title: 'Local project', defaultModelSelection: { instanceId: 'codex', model: 'test' } }
  const thread = { id: 'lab:1', projectId: project.id, createdBy: 'user', title: 'Local test',
    modelSelection: project.defaultModelSelection, runtimeMode:'approval-required', interactionMode:'default', updatedAt: new Date().toISOString(), status: 'idle' }
  const empty = thread => ({ thread, messages: [], runtimeRequests: [], turnItems: [], runs: [] })
  const projection = empty(thread)
  const records = new Map([[thread.id, projection]])
  const eventLogId = 'local-log'
  const commands = new Set()
  const sockets = new Set()
  const subscribers = new Map()
  const stats = { subscriptions: [], acknowledgements: 0, accepted: 0, duplicates: 0 }
  let snapshotSequence = 1
  let loseAck = false
  function push(changed = thread) {
    snapshotSequence++
    changed.updatedAt = new Date().toISOString()
    for (const notify of subscribers.values()) notify()
  }
  function dispatch(c) {
    if (!c.threadId || !c.commandId) return false
    if (commands.has(c.commandId)) {
      stats.duplicates++
      return true
    }
    let projection = records.get(c.threadId)
    if (c.type === 'thread.create') {
      if (projection || c.projectId !== project.id || !c.title?.trim() || c.initialMessage ||
          c.createdBy !== 'user' || c.creationSource !== 'mobile' || !c.runtimeMode || !c.interactionMode ||
          !c.modelSelection?.instanceId || !c.modelSelection.model || c.branch !== null || c.worktreePath !== null) return false
      projection = empty({id:c.threadId, projectId:c.projectId, title:c.title, createdBy:c.createdBy, status:'idle',
        runtimeMode:c.runtimeMode, interactionMode:c.interactionMode, modelSelection:c.modelSelection})
      records.set(c.threadId, projection)
    }
    if (!projection) return false
    const {thread} = projection
    const field = new Map([
      ['thread.runtime-mode.set','runtimeMode'], ['thread.interaction-mode.set','interactionMode'],
      ['thread.model-selection.set','modelSelection']
    ]).get(c.type)
    if (field) {
      if (Object.keys(c).length !== 4 || !c[field]) return false
      if (field === 'runtimeMode' && !['approval-required','auto-accept-edits','auto','full-access'].includes(c[field])) return false
      if (field === 'interactionMode' && !['default','plan'].includes(c[field])) return false
      if (field === 'modelSelection' && (!c[field].model || !c[field].instanceId)) return false
      thread[field] = c[field]
    } else if (c.type === 'thread.archive') {
      thread.archivedAt = new Date().toISOString()
    } else if (c.type === 'thread.unarchive') {
      thread.archivedAt = null
    } else if (c.type === 'thread.delete') {
      records.delete(c.threadId)
    } else if (c.type === 'thread.settle') {
      if (c.expectedLatestRunId && c.expectedLatestRunId !== thread.latestRunId) return false
      thread.settledAt = new Date().toISOString()
    } else if (c.type === 'thread.stop') {
      if (!thread.activeRunId || 'runId' in c) return false
      thread.status = 'interrupted'
      thread.activeRunId = null
      projection.runs[0].status = 'interrupted'
      projection.runtimeRequests = []
    } else if (c.type === 'message.dispatch' && c.messageId && c.text && c.createdBy === 'user') {
      projection.messages.push({ id: c.messageId, role: 'user', text: c.text, createdAt: new Date().toISOString() })
      thread.activeRunId = 'run'
      thread.latestRunId = 'run'
      thread.status = 'running'
      projection.runs = [{ id: 'run', status: 'waiting' }]
      projection.runtimeRequests = [
        { id: 'approve', kind: 'command_execution', status: 'pending', responseCapability: { type: 'live' } },
        { id: 'input', kind: 'user_input', status: 'pending', responseCapability: { type: 'live' } }
      ]
      projection.turnItems = [
        { type: 'approval_request', requestId: 'approve', requestKind: 'command_execution', prompt: 'Run tests?' },
        { type: 'user_input_request', requestId: 'input', questions: [
          { id: 'suite', header: 'Scope', question: 'Which tests?', allowCustomAnswer: false,
            options: [{ label: 'Everything', description: 'Run all tests', value: 'all' }] }
        ] }
      ]
    } else if (c.type === 'runtime-request.respond') {
      const pending = projection.runtimeRequests.find(r => r.id === c.requestId && r.status === 'pending')
      if (!pending) return false
      if (pending.id === 'multi') {
        if (JSON.stringify(c.answers?.files) !== JSON.stringify(['a','b'])) return false
      } else if (pending.kind === 'user_input' ? c.answers?.suite !== 'all' : !['accept', 'decline'].includes(c.decision)) {
        return false
      }
      pending.status = 'resolved'
    } else if (c.type !== 'thread.create') return false
    thread.pendingRuntimeRequest = projection.runtimeRequests.find(r => r.status === 'pending')
    if (thread.activeRunId && !thread.pendingRuntimeRequest) projection.runs[0].status = 'running'
    commands.add(c.commandId)
    stats.accepted++
    push(thread)
    return true
  }

  const server = createServer((req, res) => {
    const cursor = { eventLogId, snapshotSequence }
    res.setHeader('Content-Type', 'application/json')
    if (req.method !== 'GET' || req.headers['x-t3-orchestration-protocol'] !== '2') {
      res.writeHead(400).end('{}')
    } else if (req.url === '/api/orchestration/shell') {
      const rows = [...records.values()].map(item => item.thread)
      res.end(JSON.stringify({ ...cursor, projects:[project], threads:rows.filter(t=>!t.archivedAt),
        archivedThreads:rows.filter(t=>t.archivedAt) }))
    } else if (req.url.startsWith('/api/orchestration/threads/')) {
      const item = records.get(decodeURIComponent(req.url.split('/').at(-1)))
      if (!item) return res.writeHead(404).end('{}')
      res.end(JSON.stringify({ ...cursor, projection:item }))
    } else res.writeHead(404).end('{}')
  })
  server.on('connection', socket => {
    sockets.add(socket)
    socket.on('error', () => socket.destroy())
    socket.on('close', () => {
      subscribers.delete(socket)
      sockets.delete(socket)
    })
  })
  server.on('upgrade', (req, socket, head) => {
    const key = req.headers['sec-websocket-key']
    if (req.url !== '/ws?orchestrationProtocol=2' || !key || req.headers.upgrade?.toLowerCase() !== 'websocket') {
      return socket.destroy()
    }
    upgrade(socket, key, head, (frame, send) => {
      const { _tag, tag, payload, id } = frame
      if (_tag === 'Ping') return send({ _tag: 'Pong' })
      if (_tag === 'Ack' && subscribers.has(socket)) {
        stats.acknowledgements++
        return
      }
      if (_tag !== 'Request' || !id) return socket.destroy()
      if (tag === 'orchestration.subscribeShell' ||
          (tag === 'orchestration.subscribeThread' && records.has(payload.threadId))) {
        const notify = () => send({ _tag: 'Chunk', requestId: id, values: [{ sequence: snapshotSequence }] })
        subscribers.set(socket, notify)
        stats.subscriptions.push({ tag, ...payload })
        if (payload.afterSequence < snapshotSequence || payload.eventLogId !== eventLogId) notify()
        return
      }
      const success = tag === 'orchestration.dispatchCommand' && dispatch(payload)
      if (success && loseAck) {
        loseAck = false
        return socket.destroy()
      }
      send({ _tag: 'Exit', requestId: id, exit: { _tag: success ? 'Success' : 'Failure' } })
    })
  })
  server.listen(0, '127.0.0.1')
  await once(server, 'listening')
  return {
    origin: 'http://127.0.0.1:' + server.address().port,
    stats,
    loseNextConfirmation() { loseAck = true },
    disconnect() {
      for (const socket of subscribers.keys()) socket.destroy()
      subscribers.clear()
    },
    advancedTimeline() {
      projection.messages.push({id:'file',role:'user',text:'',createdAt:new Date().toISOString(),attachments:[
        {id:'a',type:'file',name:'report.pdf',mimeType:'application/pdf',sizeBytes:2048}
      ]})
      projection.runs = [{id:'r2',status:'failed'}]
      thread.latestRunId = 'r2'
      thread.status = 'failed'
      projection.runtimeRequests = [{id:'multi',kind:'user_input',status:'pending',responseCapability:{type:'live'}}]
      thread.pendingRuntimeRequest = projection.runtimeRequests[0]
      projection.turnItems = [
        {type:'command_execution',status:'completed',exitCode:0},
        {type:'file_change',fileName:'report.pdf'}, {type:'dynamic_tool',toolName:'render'}, {type:'reasoning'},
        {type:'error',runId:'r2',failure:{class:'permission_error'}}, {type:'secret_request',secretStatus:'pending'},
        {type:'user_input_request',requestId:'multi',questions:[
          {id:'files',multiSelect:true,allowCustomAnswer:false,required:true,minSelections:2,
            options:[{label:'First',value:'a'},{label:'Second',value:'b'}]}
        ]}
      ]
      push()
    },
    assistant(text, done = false) {
      projection.messages.push({ id: 'reply-' + snapshotSequence, role: 'assistant', text, createdAt: new Date().toISOString() })
      if (done) {
        projection.runs[0].status = 'completed'
        thread.status = 'completed'
        delete thread.activeRunId
      }
      push()
    },
    async close() {
      const closed = once(server, 'close')
      server.close()
      for (const socket of sockets) socket.destroy()
      await closed
    }
  }
}
