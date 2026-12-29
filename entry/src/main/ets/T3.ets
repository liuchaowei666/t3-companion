import { requireToken } from './ConnectAuth'
import { RequestScope, connectRequest, parseResponse, secureOrigin } from './ConnectHttp'
import type { EnvironmentSession } from './EnvironmentSession'
import type { InboxSort } from './Storage'
import { webSocket } from '@kit.NetworkKit'
import { util } from '@kit.ArkTS'
import type { Cursor, LiveState } from './LiveUpdates'
import { closeSocket, LiveUpdates } from './LiveUpdates'

export interface ModelOption {
  id: string
  value: string | boolean
}

export interface ModelSelection {
  instanceId: string
  model: string
  options?: ModelOption[] | Record<string, string | boolean>
}

export const RUNTIME_MODES: string[] = ['approval-required', 'auto-accept-edits', 'auto', 'full-access']
export const INTERACTION_MODES: string[] = ['default', 'plan']

export interface ThreadSetting {
  runtimeMode?: string
  interactionMode?: string
  modelSelection?: ModelSelection
}

function modelOptions(model: ModelSelection): ModelOption[] {
  const options = model.options
  if (!options) {
    return []
  }
  if (Array.isArray(options)) {
    return options as ModelOption[]
  }
  const legacy = options as Record<string, string | boolean>
  return Object.keys(legacy).map((id: string): ModelOption => {
    return { id: id, value: legacy[id] }
  })
}

function isEffort(option: ModelOption): boolean {
  return option.id === 'reasoningEffort' || option.id === 'effort' ||
    option.id === 'thought_level' || option.id === 'thinking'
}

function providerEffortKey(model: ModelSelection): string {
  switch (model.instanceId) {
    case 'antigravity': return 'thought_level'
    case 'pi': return 'thinking'
    default: return 'reasoningEffort'
  }
}

function effortOption(model: ModelSelection): ModelOption | undefined {
  const options = modelOptions(model)
  // Older clients could append reasoningEffort to a provider-native setting.
  const preferred = providerEffortKey(model)
  return options.find((item: ModelOption) => item.id === preferred) ?? options.find(isEffort)
}

export function modelEffort(model?: ModelSelection): string {
  const value = model ? effortOption(model)?.value : undefined
  return value === undefined ? '' : String(value)
}

export function withEffort(model: ModelSelection, effort: string, example?: ModelSelection): ModelSelection {
  const original = modelOptions(model)
  const active = effortOption(model) ?? (example ? effortOption(example) : undefined)
  const id = active?.id ?? providerEffortKey(model)
  const value = typeof active?.value === 'boolean' ? effort === 'true' : effort
  const options: ModelOption[] = []
  let replaced = false
  for (const item of original) {
    if (!isEffort(item)) {
      options.push(item)
    } else if (effort && item.id === id && !replaced) {
      options.push({ id: id, value: value })
      replaced = true
    }
  }
  if (effort && !replaced) {
    options.push({ id: id, value: value })
  }
  return { instanceId: model.instanceId, model: model.model, options: options }
}

export function modelChoices(projects: Project[], threads: Thread[]): ModelSelection[] {
  const seen = new Set<string>()
  const result: ModelSelection[] = []
  const add = (model?: ModelSelection | null): void => {
    if (model?.model?.trim() && model.instanceId?.trim()) {
      const options = modelOptions(model).map((item: ModelOption) => JSON.stringify([item.id, item.value])).sort()
      const key = JSON.stringify([model.instanceId, model.model, options])
      if (!seen.has(key)) {
        seen.add(key)
        result.push(model)
      }
    }
  }
  projects.forEach((project: Project) => add(project.defaultModelSelection))
  threads.forEach((thread: Thread) => add(thread.modelSelection))
  return result
}

export interface Project {
  id: string
  title: string
  defaultModelSelection?: ModelSelection | null
  archivedAt?: string | null
}

interface PendingSummary {
  id: string
}

export interface Thread {
  id: string
  title: string
  updatedAt: string
  status: string
  activeRunId?: string
  pendingRuntimeRequest?: PendingSummary
  projectId?: string
  createdBy?: string
  runningSubagentCount?: number
  blockedOnThreadWait?: boolean
  modelSelection?: ModelSelection
  runtimeMode?: string
  interactionMode?: string
  settledAt?: string | null
  settledOverride?: string | null
  latestRunId?: string | null
}

export interface Attachment {
  id: string
  name: string
  type: string
  mimeType: string
  sizeBytes: number
  fullSizeBytes?: number
}

export function attachmentSize(file: Attachment): string {
  const bytes = file.fullSizeBytes ?? file.sizeBytes
  if (!Number.isFinite(bytes) || bytes < 0) {
    return '大小未知'
  }
  if (bytes < 1024) {
    return bytes + ' B'
  }
  const units = ['KiB', 'MiB', 'GiB']
  const index = bytes >= 1073741824 ? 2 : (bytes >= 1048576 ? 1 : 0)
  return (bytes / Math.pow(1024, index + 1)).toFixed(1) + ' ' + units[index]
}

export interface Message {
  id: string
  role: string
  text: string
  createdAt: string
  delegatedCompletion?: Object
  attachments?: Attachment[]
}

interface Capability {
  type: string
}

interface Pending {
  id: string
  kind: string
  status: string
  responseCapability: Capability
}

interface Choice {
  decision: string
  warning?: string
  scope?: string
}

export interface Approval {
  type: string
  requestId: string
  requestKind: string
  prompt?: string
  reason?: string
  options?: Choice[]
  pushHooks?: Object
}

export interface QuestionOption {
  label: string
  description: string
  value?: string
  preview?: string
}

export interface Question {
  id: string
  header: string
  question: string
  options: QuestionOption[]
  multiSelect?: boolean
  required?: boolean
  minSelections?: number
  allowCustomAnswer?: boolean
  initialAnswer?: string
}

export interface InputRequest {
  requestId: string
  questions: Question[]
  live: boolean
}

interface ProviderFailure {
  class: string
}

interface TurnItem extends Approval {
  runId?: string
  status?: string
  toolName?: string
  fileName?: string
  exitCode?: number
  failure?: ProviderFailure
  secretStatus?: string
  questions?: Question[]
  responseMode?: string
}

export interface Shell extends Cursor {
  threads: Thread[]
  projects: Project[]
  archivedThreads: Thread[]
}

interface Run {
  ordinal?: number
  id: string
  status: string
}

export interface Projection {
  thread?: Thread
  messages: Message[]
  runtimeRequests: Pending[]
  turnItems: TurnItem[]
  runs: Run[]
}

interface Snapshot extends Cursor {
  projection: Projection
}

interface Exit {
  _tag: string
}

interface ResponseFrame {
  requestId: string
  exit?: Exit
}

interface Mode {
  type: string
}

interface Command {
  commandId: string
  threadId: string
  type: string
  createdBy?: string
  creationSource?: string
  projectId?: string
  title?: string
  modelSelection?: ModelSelection
  runtimeMode?: string
  interactionMode?: string
  branch?: string | null
  worktreePath?: string | null
  expectedLatestRunId?: string
  text?: string
  messageId?: string
  attachments?: string[]
  dispatchMode?: Mode
  requestId?: string
  decision?: string
  answers?: Record<string, Answer>
}

export interface Activity {
  counts: number[]
  recent: string[]
  failure: string
  secrets: number
}

export function emptyActivity(): Activity {
  return { counts: [0, 0, 0, 0], recent: [], failure: '', secrets: 0 }
}

// Only carry display metadata into UI state. Commands, output, reasoning bodies,
// provider error text and secret form fields may contain sensitive data.
function summarize(projection: Projection): Activity {
  const activity = emptyActivity()
  const kinds = ['command_execution', 'dynamic_tool', 'file_change', 'reasoning']
  const labels = ['命令', '工具', '文件', '推理']
  const reasons: Record<string, string> = {
    'usage_limit': '已达到使用限额', 'provider_error': '模型服务出错', 'transport_error': '连接中断',
    'permission_error': '权限不足', 'validation_error': '参数校验失败'
  }
  let latest: Run | undefined = undefined
  for (const run of projection.runs ?? []) {
    if (run.id === projection.thread?.latestRunId) {
      latest = run
      break
    }
    if (!latest || (run.ordinal ?? 0) >= (latest.ordinal ?? 0)) {
      latest = run
    }
  }
  const status = latest?.status ?? projection.thread?.status
  if (status === 'failed' || status === 'cancelled') {
    activity.failure = status === 'failed' ? '运行失败' : '运行已取消'
  }
  const items = projection.turnItems ?? []
  let foundError = false
  for (let index = items.length - 1; index >= 0; index--) {
    const item = items[index]
    if (item.type === 'secret_request' && item.secretStatus === 'pending') {
      activity.secrets++
    }
    if (!foundError && item.type === 'error' && (!latest || !item.runId || latest.id === item.runId)) {
      foundError = true
      const reason = reasons[item.failure?.class ?? ''] || '请在电脑端查看详情'
      activity.failure = (status === 'cancelled' ? '运行已取消' : '执行出错') + ' · ' + reason
    }
    const i = kinds.indexOf(item.type)
    if (i < 0) {
      continue
    }
    activity.counts[i]++
    if (activity.recent.length >= 6) {
      continue
    }
    const detail = i === 1 ? item.toolName : (i === 2 ? item.fileName?.split(/[\\/]/).pop() :
      (i === 0 && item.exitCode !== undefined ? '退出码 ' + item.exitCode : ''))
    const state = item.status ? statusLabel(item.status) : ''
    activity.recent.push(labels[i] + (detail ? ' · ' + detail : '') + (state ? ' · ' + state : ''))
  }
  return activity
}

export interface ThreadDetail extends Cursor, ThreadSetting {
  activity: Activity
  title?: string
  status?: string
  messages: Message[]
  approvals: Approval[]
  inputs: InputRequest[]
  activeRunId?: string
  hasPendingOtherRequest: boolean
}

function displayMessages(messages: Message[]): Message[] {
  const rows: Message[] = []
  for (const message of messages) {
    if (message.role !== 'user' && message.role !== 'assistant') {
      continue
    }
    if (message.attachments?.length) {
      // Snapshot attachments can also carry a large accessibility tree. Keep
      // only fields needed for display and local filename copying.
      const files = message.attachments.map((file: Attachment): Attachment => {
        return { id: file.id, name: file.name, type: file.type, mimeType: file.mimeType,
          sizeBytes: file.sizeBytes, fullSizeBytes: file.fullSizeBytes }
      })
      rows.push({ id: message.id, role: message.role, text: message.text ?? '', createdAt: message.createdAt,
        delegatedCompletion: message.delegatedCompletion, attachments: files })
    } else if (message.text) {
      rows.push(message)
    }
  }
  rows.sort((a: Message, b: Message): number => {
    const ta = Date.parse(a.createdAt)
    const tb = Date.parse(b.createdAt)
    const aValid = Number.isFinite(ta)
    const bValid = Number.isFinite(tb)
    if (aValid && bValid && ta !== tb) {
      return ta - tb
    }
    if (aValid !== bValid) {
      return aValid ? -1 : 1
    }
    return a.id.localeCompare(b.id)
  })
  return rows
}

export function parseDetail(result: Snapshot): ThreadDetail {
  const projection = result.projection
  const pending = new Map<string, Pending>()
  for (const r of projection.runtimeRequests ?? []) {
    if (r.status === 'pending') {
      pending.set(r.id, r)
    }
  }
  const approvals: Approval[] = []
  const inputs: InputRequest[] = []
  for (const item of projection.turnItems ?? []) {
    const request = pending.get(item.requestId)
    if (!request) {
      continue
    }
    const live = request.responseCapability?.type === 'live'
    if (item.type === 'user_input_request' && request.kind === 'user_input') {
      inputs.push({
        requestId: request.id,
        questions: item.questions ?? [],
        live: live && item.responseMode !== 'message'
      })
    } else if (item.type === 'approval_request' && request.kind !== 'user_input' && live) {
      approvals.push(item)
    } else {
      continue
    }
    pending.delete(request.id)
  }
  for (const request of pending.values()) {
    if (request.kind === 'user_input') {
      inputs.push({ requestId: request.id, questions: [], live: false })
      pending.delete(request.id)
    }
  }
  return {
    eventLogId: result.eventLogId,
    snapshotSequence: result.snapshotSequence,
    activity: summarize(projection),
    modelSelection: projection.thread?.modelSelection,
    runtimeMode: projection.thread?.runtimeMode,
    interactionMode: projection.thread?.interactionMode,
    title: projection.thread?.title,
    status: projection.thread?.status,
    activeRunId: projection.thread?.activeRunId !== undefined ? projection.thread.activeRunId || undefined :
      projection.runs?.find((r: Run) =>
      ['preparing', 'starting', 'running', 'waiting'].includes(r.status))?.id,
    approvals: approvals,
    inputs: inputs,
    messages: displayMessages(projection.messages ?? []),
    hasPendingOtherRequest: pending.size > 0
  }
}

export type Answer = string | string[]

export function canAnswer(input: InputRequest): boolean {
  const ids = new Set<string>()
  for (const q of input.questions) {
    if (!q.id || q.id === '__proto__' || ids.has(q.id) || !Array.isArray(q.options) ||
      (q.allowCustomAnswer === false && !q.options.length) || q.options.some((o: QuestionOption) => !!o.preview)) {
      return false
    }
    if (q.multiSelect) {
      const choices = q.options.map((o: QuestionOption) => o.value ?? o.label)
      if (!choices.length || new Set(choices).size !== choices.length || choices.some((v: string) => !v.trim()) ||
        (q.minSelections !== undefined && (!Number.isSafeInteger(q.minSelections) ||
        q.minSelections < 1 || q.minSelections > choices.length))) {
        return false
      }
    }
    ids.add(q.id)
  }
  return input.live && ids.size > 0
}

export function buildAnswers(input: InputRequest, values: Answer[]): Record<string, Answer> {
  if (!canAnswer(input) || values.length !== input.questions.length) {
    throw new Error('请在电脑端处理此请求')
  }
  const answers: Record<string, Answer> = {}
  input.questions.forEach((q: Question, i: number) => {
    const value = values[i]
    const offered = (v: string): boolean => q.options.some((o: QuestionOption) => (o.value ?? o.label) === v)
    if (Array.isArray(value)) {
      if (!q.multiSelect || new Set(value).size !== value.length || !value.every(offered) ||
        ((value.length > 0 || q.required) && value.length < (q.minSelections ?? 1))) {
        throw new Error('请按要求选择选项')
      }
    } else if (typeof value !== 'string' || !value.trim()) {
      if (q.required === false && !q.multiSelect) {
        if (!q.options.length) {
          answers[q.id] = ''
        }
        return
      }
      throw new Error('请回答所有问题后再提交')
    } else if (q.multiSelect ? (q.allowCustomAnswer === false || (!!q.required && !!q.minSelections)) :
      (q.allowCustomAnswer === false && !offered(value))) {
      throw new Error('请选择有效选项')
    }
    answers[q.id] = value
  })
  return answers
}

export function canChoose(item: Approval, decision: string): boolean {
  // This UI only offers one-time decisions, even on hosts without options.
  if ((decision !== 'accept' && decision !== 'decline') ||
    (decision === 'accept' && (!item.prompt?.trim() || item.pushHooks))) {
    return false
  }
  if (!item.options) {
    return true
  }
  return item.options.some((o: Choice) => o.decision === decision && !o.scope && !o.warning)
}

export interface Inbox {
  all: Thread[]
  pending: Thread[]
  running: Thread[]
  archived: Thread[]
}

export function isRunning(t: Thread): boolean {
  return !!t.activeRunId || t.status === 'running'
}

interface TimedThread {
  thread: Thread
  time: number
}

// Sort each snapshot once. Equal timestamps retain the server's order.
export function recentThreads(threads: Thread[]): Thread[] {
  const timed = threads.map((thread: Thread): TimedThread => {
    const time = Date.parse(thread.updatedAt)
    return { thread: thread, time: Number.isFinite(time) ? time : Number.MIN_SAFE_INTEGER }
  })
  return timed.sort((a: TimedThread, b: TimedThread) => b.time - a.time).map((item: TimedThread) => item.thread)
}

// Stable partition keeps the snapshot order within each group, including
// threads which are both running and waiting for an approval or user input.
export function groupThreads(threads: Thread[], query: string, sort: InboxSort = 'recent',
  archived: Thread[] = []): Inbox {
  const q = query.trim().toLowerCase()
  const match = (t: Thread): boolean => (t.title || '').toLowerCase().includes(q)
  const matches = q ? threads.filter(match) : threads
  const pending = matches.filter((t: Thread) => !!t.pendingRuntimeRequest)
  const all = sort === 'pending_first' ? pending.concat(matches.filter((t: Thread) => !t.pendingRuntimeRequest)) : matches
  return {
    all: all,
    pending: pending,
    running: all.filter(isRunning),
    archived: q ? archived.filter(match) : archived
  }
}

export function subagentLabel(t: Thread): string {
  const role = t.createdBy === 'agent' ? '子任务' : ''
  const count = t.runningSubagentCount ?? 0
  return count > 0 ? (role ? role + ' · ' : '') + count + ' 个子任务运行中' : role
}

export function isSettled(t: Thread): boolean {
  return t.settledOverride ? t.settledOverride === 'settled' : !!t.settledAt
}

export function formatThreadStatus(t: Thread): string {
  if (t.pendingRuntimeRequest) {
    return '等待处理'
  }
  if (t.blockedOnThreadWait) {
    return '等待其他会话'
  }
  if (isRunning(t)) {
    return '运行中'
  }
  if (isSettled(t)) {
    return '已办结'
  }
  return statusLabel(t.status)
}

function statusLabel(status: string): string {
  switch (status) {
    case 'running':
      return '运行中'
    case 'pending':
      return '待处理'
    case 'completed':
      return '已完成'
    case 'failed':
      return '失败'
    case 'interrupted':
      return '已停止'
    case 'cancelled':
      return '已取消'
    case 'queued':
      return '排队中'
    case 'preparing':
    case 'starting':
      return '启动中'
    case 'waiting':
      return '等待中'
    case 'rolled_back':
      return '已回退'
    case 'idle':
      return '空闲'
    default:
      return status || '空闲'
  }
}

export class DirectHttpError extends Error {
  status: number

  constructor(status: number) {
    super('主机返回 HTTP ' + status)
    this.status = status
  }
}

export class Client {
  private origin: string
  private token: string = ''
  private session?: EnvironmentSession
  private eventLogId?: string
  private requests: RequestScope = new RequestScope()
  private reads: RequestScope = new RequestScope()
  private responding: Set<string> = new Set()
  private answered: Map<string, Set<string>> = new Map()
  private live?: LiveUpdates
  private pending: Map<string, Command> = new Map()
  private sending: Map<string, Promise<void>> = new Map()

  constructor(origin: string | EnvironmentSession, token: string = '') {
    if (typeof origin !== 'string') {
      this.origin = origin.origin
      this.session = origin
      return
    }
    this.origin = secureOrigin(origin)
    this.token = requireToken(token.trim())
  }

  cancelPending(): void {
    this.live?.stop()
    this.cancelReads()
    this.requests.cancel()
    this.requests = new RequestScope()
  }

  cancelReads(): void {
    this.reads.cancel()
    this.reads = new RequestScope()
  }

  getOrigin(): string {
    return this.origin
  }

  private async openSocket(ws: webSocket.WebSocket, active: () => boolean,
    scope: RequestScope): Promise<boolean> {
    try {
      if (this.session) {
        const target = await this.session.socketUrl(scope)
        return active() ? ws.connect(target) : false
      }
      return ws.connect(this.origin.replace('https:', 'wss:') + '/ws?orchestrationProtocol=2', {
        header: { 'Authorization': 'Bearer ' + this.token }
      })
    } catch {
      throw new Error('WebSocket 连接失败')
    }
  }

  updates(changed: () => void, status?: (state: LiveState, retries: number) => void): LiveUpdates {
    this.live?.stop()
    this.live = new LiveUpdates((ws: webSocket.WebSocket, active: () => boolean, scope: RequestScope) =>
      this.openSocket(ws, active, scope), changed, status)
    return this.live
  }

  private async read(path: string, scope: RequestScope): Promise<string> {
    if (this.session) {
      return this.session.read(path, scope)
    }
    const result = await connectRequest('GET', this.origin + '/api/orchestration/' + path, {
      'Authorization': 'Bearer ' + this.token,
      'x-t3-orchestration-protocol': '2'
    }, undefined, 32 * 1024 * 1024, scope)
    if (result.status !== 200) {
      throw new DirectHttpError(result.status)
    }
    return result.raw
  }

  async list(): Promise<Shell> {
    const scope = this.reads
    const raw = await this.read('shell', scope)
    scope.check()
    const data = parseResponse(raw) as Shell
    if (!Array.isArray(data.threads) || !Number.isSafeInteger(data.snapshotSequence) || data.snapshotSequence < 0) {
      throw new Error('主机返回的会话列表格式无效')
    }
    this.eventLogId = data.eventLogId
    data.threads = recentThreads(data.threads)
    data.archivedThreads = Array.isArray(data.archivedThreads) ? recentThreads(data.archivedThreads) : []
    data.projects = Array.isArray(data.projects) ?
      data.projects.filter((p: Project) => !!p?.id && !!p.title && !p.archivedAt) : []
    return data
  }

  async createThread(project: Project, title: string = '', recent?: ModelSelection): Promise<Thread> {
    const model: ModelSelection = project.defaultModelSelection ?? recent ??
      { instanceId: 'codex', model: 'gpt-6.3-astra' }
    if (!project.id.trim() || project.archivedAt || !model.instanceId?.trim() || !model.model?.trim()) {
      throw new Error('请检查项目和默认模型设置')
    }
    const thread: Thread = {
      id: util.generateRandomUUID(), projectId: project.id, title: title.trim() || '新会话',
      createdBy: 'user', status: 'idle', updatedAt: new Date().toISOString(),
      modelSelection: model, runtimeMode: 'approval-required', interactionMode: 'default'
    }
    await this.dispatch({
      type: 'thread.create', commandId: util.generateRandomUUID(), threadId: thread.id,
      projectId: project.id, title: thread.title, createdBy: 'user', creationSource: 'mobile',
      modelSelection: model, runtimeMode: thread.runtimeMode, interactionMode: thread.interactionMode,
      branch: null, worktreePath: null
    })
    return thread
  }

  async setThreadSetting(id: string, setting: ThreadSetting): Promise<void> {
    const model = setting.modelSelection
    const runtime = setting.runtimeMode
    const interaction = setting.interactionMode
    if (!id || Number(!!model) + Number(runtime !== undefined) + Number(interaction !== undefined) !== 1) {
      throw new Error('请一次修改一项会话设置')
    }
    const commandId = util.generateRandomUUID()
    if (runtime && RUNTIME_MODES.includes(runtime)) {
      return this.dispatch({ type: 'thread.runtime-mode.set', commandId: commandId, threadId: id, runtimeMode: runtime })
    }
    if (interaction && INTERACTION_MODES.includes(interaction)) {
      return this.dispatch({ type: 'thread.interaction-mode.set', commandId: commandId, threadId: id,
        interactionMode: interaction })
    }
    if (model?.instanceId?.trim() && model.model?.trim()) {
      return this.dispatch({ type: 'thread.model-selection.set', commandId: commandId, threadId: id,
        modelSelection: model })
    }
    throw new Error('会话设置无效')
  }

  archiveThread(id: string): Promise<void> {
    return this.dispatch({ type: 'thread.archive', commandId: util.generateRandomUUID(), threadId: id })
  }

  unarchiveThread(id: string): Promise<void> {
    return this.dispatch({ type: 'thread.unarchive', commandId: util.generateRandomUUID(), threadId: id })
  }

  async deleteThread(id: string): Promise<void> {
    await this.dispatch({ type: 'thread.delete', commandId: util.generateRandomUUID(), threadId: id })
    this.pending.delete(id)
    this.answered.delete(id)
  }

  settleThread(t: Thread): Promise<void> {
    return this.dispatch({ type: 'thread.settle', commandId: util.generateRandomUUID(), threadId: t.id,
      expectedLatestRunId: t.latestRunId ?? undefined })
  }

  stopThread(t: Thread, runId?: string): Promise<void> {
    // V2 stops a thread and its delegated tasks. It has no runId wire field.
    if (!isRunning(t) || (runId !== undefined && t.activeRunId !== runId)) {
      return Promise.reject(new Error('运行状态已变化，请刷新后重试'))
    }
    return this.dispatch({ type: 'thread.stop', commandId: util.generateRandomUUID(), threadId: t.id })
  }

  async detail(id: string): Promise<ThreadDetail> {
    if (!id || id === '.' || id === '..') {
      throw new Error('会话标识无效')
    }
    const scope = this.reads
    const raw = await this.read('threads/' + encodeURIComponent(id), scope)
    scope.check()
    // The full HTTP thread endpoint may omit the log ID supplied by shell.
    const snapshot = parseResponse(raw) as Snapshot
    snapshot.eventLogId = snapshot.eventLogId ?? this.eventLogId
    const data = parseDetail(snapshot)
    // A replica can still report an acknowledged request as pending.
    const answered = this.answered.get(id)
    if (answered) {
      for (const requestId of answered) {
        if (!data.approvals.some((a: Approval) => a.requestId === requestId) &&
          !data.inputs.some((i: InputRequest) => i.requestId === requestId)) {
          answered.delete(requestId)
        }
      }
      if (!answered.size) {
        this.answered.delete(id)
      }
      data.approvals = data.approvals.filter((a: Approval) => !answered.has(a.requestId))
      data.inputs = data.inputs.filter((i: InputRequest) => !answered.has(i.requestId))
    }
    return data
  }

  reconcile(id: string, messages: Message[]): string | undefined {
    const cmd = this.pending.get(id)
    if (cmd && messages.some((m: Message) => m.role === 'user' && m.id === cmd.messageId)) {
      this.pending.delete(id)
      return cmd.text
    }
    return undefined
  }

  unconfirmedText(id: string): string | undefined {
    return this.sending.has(id) ? undefined : this.pending.get(id)?.text
  }

  discard(id: string): void {
    if (!this.sending.has(id)) {
      this.pending.delete(id)
    }
  }

  send(t: Thread, text: string): Promise<void> {
    const running = this.sending.get(t.id)
    const previous = this.pending.get(t.id)
    if (running) {
      return previous?.text === text ? running : Promise.reject(new Error('正在发送，请稍候'))
    }
    if (previous && previous.text !== text) {
      return Promise.reject(new Error('上一条消息未确认，请先重试或丢弃'))
    }
    const command: Command = previous ?? {
      type: 'message.dispatch',
      createdBy: 'user',
      creationSource: 'mobile',
      commandId: util.generateRandomUUID(),
      threadId: t.id,
      text: text,
      messageId: util.generateRandomUUID(),
      attachments: [],
      dispatchMode: { type: t.activeRunId ? 'queue_after_active' : 'start_immediately' }
    }
    this.pending.set(t.id, command)
    const job = this.dispatch(command).then(() => {
      this.pending.delete(t.id)
    }).finally(() => {
      this.sending.delete(t.id)
    })
    this.sending.set(t.id, job)
    return job
  }

  async answer(t: Thread, input: InputRequest, values: Answer[]): Promise<void> {
    await this.respond({
      type: 'runtime-request.respond',
      threadId: t.id,
      commandId: util.generateRandomUUID(),
      requestId: input.requestId,
      answers: buildAnswers(input, values)
    })
  }

  decide(t: Thread, item: Approval, decision: string): Promise<void> {
    if (!canChoose(item, decision)) {
      return Promise.reject(new Error('请在电脑端确认此请求'))
    }
    return this.respond({
      type: 'runtime-request.respond',
      threadId: t.id,
      commandId: util.generateRandomUUID(),
      requestId: item.requestId,
      decision: decision
    })
  }

  private async respond(command: Command): Promise<void> {
    const id = command.threadId
    const requestId = command.requestId
    const key = JSON.stringify([id, requestId])
    if (!requestId || this.responding.has(key) || this.answered.get(id)?.has(requestId)) {
      throw new Error('此请求已提交，请等待同步')
    }
    this.responding.add(key)
    try {
      await this.dispatch(command)
      const done = this.answered.get(id) ?? new Set<string>()
      done.add(requestId)
      this.answered.set(id, done)
    } finally {
      this.responding.delete(key)
    }
  }

  private dispatch(command: Command): Promise<void> {
    return new Promise<void>((resolve, reject) => {
      const ws = webSocket.createWebSocket()
      const requests = this.requests
      const ticket = new RequestScope()
      let done = false
      let timer = -1
      const finish = (reason: string): void => {
        if (done) {
          return
        }
        done = true
        clearTimeout(timer)
        requests.untrack(failed)
        ticket.cancel()
        closeSocket(ws)
        if (reason) {
          reject(new Error(reason))
        } else {
          resolve()
        }
      }
      const failed = (): void => finish('未收到确认，请刷新会话核对后再操作')
      requests.track(failed)
      timer = setTimeout(failed, 20000)
      ws.on('open', () => {
        if (done) {
          return
        }
        ws.send(JSON.stringify({
          _tag: 'Request',
          id: '1',
          tag: 'orchestration.dispatchCommand',
          payload: command,
          headers: []
        })).then((ok: boolean) => {
          if (!ok) {
            failed()
          }
        }).catch(failed)
      })
      ws.on('message', (err, raw) => {
        if (done) {
          return
        }
        if (err || typeof raw !== 'string') {
          failed()
          return
        }
        try {
          const frame = JSON.parse(raw) as ResponseFrame
          if (frame.requestId === '1' && frame.exit) {
            if (frame.exit._tag !== 'Success' && frame.exit._tag !== 'Failure') {
              failed()
              return
            }
            if (frame.exit._tag === 'Failure' && this.pending.get(command.threadId) === command) {
              // A definitive refusal is different from an unknown outcome.
              this.pending.delete(command.threadId)
            }
            finish(frame.exit._tag === 'Success' ? '' : '主机拒绝操作，请检查权限或请求状态')
          }
        } catch {
          failed()
        }
      })
      ws.on('error', failed)
      ws.on('close', failed)
      this.openSocket(ws, () => !done, ticket).then((ok: boolean) => {
        if (!ok) {
          failed()
        }
      }).catch(failed)
    })
  }
}
