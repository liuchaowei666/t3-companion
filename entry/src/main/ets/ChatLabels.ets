import type { LiveState } from './LiveUpdates'

export function tabCount(count: number): string {
  return count > 99 ? '99+' : (count > 0 ? String(count) : '')
}

export function isSyncError(message: string): boolean {
  return message.startsWith('同步失败')
}

export function connectionDescription(state: LiveState): string {
  if (state === '实时') {
    return '会话已连接，实时更新'
  }
  return state === '重连中' ? '实时连接重连中，继续轮询' : '会话每七秒轮询更新'
}

// Keep the visible and spoken actions in sync when both kinds are pending.
export function latestAction(inputs: number, approvals: number, includeCount: boolean = true): string {
  if (inputs + approvals === 0) {
    return '回到最新'
  }
  const label = inputs ? '查看问题' : '查看待审批'
  return includeCount ? label + ' · ' + (inputs || approvals) : label
}

function twoDigits(value: number): string {
  return value.toString().padStart(2, '0')
}

// Use local calendar boundaries so yesterday also works across DST and New Year.
export function formatRelativeTime(updatedAt: string, now: number = Date.now()): string {
  const date = new Date(updatedAt)
  if (!Number.isFinite(date.getTime())) {
    return '时间未知'
  }
  const minutes = Math.floor((now - date.getTime()) / 60000)
  if (minutes < 1) {
    return '刚刚'
  }
  if (minutes < 60) {
    return minutes + ' 分钟前'
  }
  const today = new Date(now)
  today.setHours(0, 0, 0, 0)
  if (date.getTime() >= today.getTime()) {
    return Math.floor(minutes / 60) + ' 小时前'
  }
  const year = today.getFullYear()
  today.setDate(today.getDate() - 1)
  if (date.getTime() >= today.getTime()) {
    return '昨天 ' + twoDigits(date.getHours()) + ':' + twoDigits(date.getMinutes())
  }
  return (date.getFullYear() === year ? '' : date.getFullYear() + '/') +
    twoDigits(date.getMonth() + 1) + '/' + twoDigits(date.getDate())
}
