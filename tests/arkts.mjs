// Load application logic with the OS boundary provided by the test process.
import { registerHooks, stripTypeScriptTypes } from 'node:module'
import { readFileSync } from 'node:fs'

registerHooks({
  resolve(specifier, context, next) {
    if (specifier.startsWith('@kit.')) return {url:'mock:kit',shortCircuit:true}
    if (specifier.startsWith('./') && context.parentURL?.endsWith('.ets')) specifier += '.ets'
    return next(specifier,context)
  },
  load(url, context, next) {
    if (url === 'mock:kit') return { format:'module', shortCircuit:true,
      source:'export const {rcp,deviceInfo,preferences,http,webSocket,connection,util,url,asset,huks,cryptoFramework,liveViewManager,wantAgent,formBindingData,formProvider} = globalThis.mocks' }
    if (!url.endsWith('.ets')) return next(url,context)
    const source = readFileSync(new URL(url),'utf8').replace(/^\s*@Observed\s*$/gm, '')
    return { format:'module', shortCircuit:true, source:stripTypeScriptTypes(source) }
  }
})
export const load = name => import('../entry/src/main/ets/' + name + '.ets')
