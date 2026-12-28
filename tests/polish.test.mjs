import { test } from 'node:test'
import assert from 'node:assert/strict'
import { load } from './arkts.mjs'

globalThis.mocks = { url: { URL: { parseURL: value => new URL(value) } } }
globalThis.Scroller = class {}
const { formatRelativeTime, isSyncError } = await load('ChatLabels')
const { modeLabel, effortLabel } = await load('ComposerLabels')
const { splitBlocks, TABLE_PREVIEW_ROWS, MessageRenderCache } = await load('MessageText')
const { ChatTimeline } = await load('ChatTimeline')

test('inbox relative times use elapsed minutes and local calendar dates', () => {
  const now = new Date(2026,11,30,10,0).getTime()
  const label = date => formatRelativeTime(date.toISOString(),now)
  assert.equal(label(new Date(now + 3000)), '刚刚')
  assert.equal(label(new Date(now - 59999)), '刚刚')
  assert.equal(label(new Date(now - 720000)), '12 分钟前')
  assert.equal(label(new Date(now - 3600000)), '1 小时前')
  assert.equal(label(new Date(2026,11,29,2,2)), '昨天 02:02')
  assert.equal(label(new Date(2026,11,28,17)), '12/28')
  assert.equal(label(new Date(2025,2,8)), '2025/03/08')
  assert.equal(formatRelativeTime('bad date',now), '时间未知')
})

test('yesterday crosses New Year without rounding by 24 hours', () => {
  const now = new Date(2027,0,1,20).getTime()
  assert.equal(formatRelativeTime(new Date(2026,11,31,0,5).toISOString(),now),'昨天 00:05')
})

test('tables preserve empty and escaped cells, adjacent prose and independent blocks', () => {
  const blocks = splitBlocks('前文\nA | B | C\n:--- | ---: | :---:\nx\\|y | | z\n尾声\n|D|\n|---|\n|值|')
  assert.equal(blocks[0].text,'前文')
  assert.deepEqual(blocks[1].table,[['A','B','C'],['x|y','','z']])
  assert.equal(blocks[2].text,'尾声')
  assert.deepEqual(blocks[3].table,[['D'],['值']])
})

test('plain pipes, partial separators and malformed table headers remain prose', () => {
  for (const text of ['echo a | cat','|a|b|\n|--|','|a|b|\n|---|x|','|---|---|']) {
    assert.deepEqual(splitBlocks(text),[{code:false, language:'',text}])
  }
})

test('long table preview excludes the heading from its limit and retains every data row', () => {
  assert.equal(TABLE_PREVIEW_ROWS,10)
  const lines = Array.from({length:13},(_,i)=>'| '+i+' | ok |')
  const [block] = splitBlocks(['|n|status|','|---|---|',...lines].join('\n'))
  assert.equal(block.table.length,14)
  assert.deepEqual(block.table[TABLE_PREVIEW_ROWS],['9','ok'])
  assert.deepEqual(block.table.at(-1),['12','ok'])
})

test('Markdown cache reuses summary, blocks and table runs across polls and tracks status, edits and expansion', () => {
  const cache = new MessageRenderCache()
  const body = '**hello**\n|n|status|\n|---|---|\n|1|ok|'
  const raw = 'Delegated task "fixture" [completed]\n'+body
  const card = cache.summary(raw,{status:'completed'})
  const parts = cache.blocks(card.detail,true)
  const prose = cache.runs(parts[0].text)
  const cell = cache.runs(parts[1].table[1][1])
  assert.equal(cache.summary(raw,{status:'completed'}),card)
  assert.equal(cache.blocks(body,true),parts)
  assert.equal(cache.runs('**hello**'),prose)
  assert.equal(cache.runs('ok'),cell)
  assert.ok(cache.summary(raw,{status:'failed'}).failed)
  assert.notEqual(cache.blocks(body,false),parts)
  assert.notEqual(cache.runs('ok'),cell)
  assert.equal(cache.summary(body),undefined)
  assert.equal(cache.blocks('Aa',false)[0].text,'Aa')
  assert.equal(cache.blocks('BB',false)[0].text,'BB')
  assert.equal(cache.runs('BB')[0].text,'BB')
  assert.equal(cache.summary(body,{status:'completed'}).detail,body)
})

test('composer summary labels cover every runtime, interaction and effort level', () => {
  assert.deepEqual(['approval-required','auto-accept-edits','auto','full-access','plan','default',''].map(modeLabel),
    ['需审批','自动接受编辑','自动','完全访问','计划','默认','未设置'])
  assert.equal(modeLabel('custom_mode'),'custom_mode')
  assert.deepEqual(['','false','off','true','on','minimal','low','medium','high','xhigh','max','MAX'].map(effortLabel),
    ['模型默认','关闭','关闭','开启','开启','最低','低','中','高','超高','最高','最高'])
  assert.equal(effortLabel('provider-value'),'provider-value')
})

test('only sync failures offer an inline retry action', () => {
  assert.equal(isSyncError('同步失败 · 网络不可用'),true)
  assert.equal(isSyncError('发送失败'),false)
  assert.equal(isSyncError(''),false)
})

test('an empty snapshot stays loaded across polls and clears on navigation', () => {
  const timeline = new ChatTimeline(()=>'',()=>false,()=>true)
  assert.equal(timeline.loaded,false)
  timeline.update([],0,0,true)
  assert.equal(timeline.loaded,true)
  timeline.update([],0,0,false)
  assert.equal(timeline.loaded,true)
  timeline.clearHistory()
  assert.equal(timeline.loaded,false)
})
