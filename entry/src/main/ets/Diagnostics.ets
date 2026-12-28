export interface DiagnosticSupport {
  huks: boolean
  crypto: boolean
  net: boolean
  push: boolean
}

// Emit only known labels, package metadata and typed counters. Never serialize app state.
export function diagnosticSummary(bundle: string, version: string, offline: boolean,
  stream: string, retries: number, support: DiagnosticSupport): string {
  const mode = ['实时', '重连中', '轮询'].includes(stream) ? stream : '未连接'
  return [
    'bundleName: ' + (bundle === 'com.lcw.t3companion' ? bundle : '未知'),
    'versionName: ' + (/^\d+(\.\d+){1,3}$/.test(version) ? version : '未知'),
    '网络: ' + (offline ? '离线' : '在线'),
    '更新方式: ' + mode,
    '重连次数: ' + (Number.isSafeInteger(retries) && retries >= 0 ? retries : 0),
    'HUKS: ' + (support.huks === true),
    'Crypto: ' + (support.crypto === true),
    'Net: ' + (support.net === true),
    'Push: ' + (support.push === true)
  ].join('\n')
}
