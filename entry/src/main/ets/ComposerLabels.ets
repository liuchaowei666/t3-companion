export function modeLabel(mode: string): string {
  switch (mode) {
    case 'approval-required': return '需审批'
    case 'auto-accept-edits': return '自动接受编辑'
    case 'auto': return '自动'
    case 'full-access': return '完全访问'
    case 'plan': return '计划'
    case 'default': return '默认'
    default: return mode || '未设置'
  }
}

export function effortLabel(value: string): string {
  switch (value.toLowerCase()) {
    case '': return '模型默认'
    case 'false':
    case 'off': return '关闭'
    case 'true':
    case 'on': return '开启'
    case 'minimal': return '最低'
    case 'low': return '低'
    case 'medium': return '中'
    case 'high': return '高'
    case 'xhigh': return '超高'
    case 'max': return '最高'
    default: return value
  }
}
