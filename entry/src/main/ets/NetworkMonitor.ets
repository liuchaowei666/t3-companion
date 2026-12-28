import { connection } from '@kit.NetworkKit'

// A registration may complete after the page has hidden or even shown again.
// Only the current listener can publish. Late registrations release themselves.
export class NetworkMonitor {
  private active?: connection.NetConnection
  private registered: boolean = false

  start(changed: (online: boolean) => void): void {
    if (this.active || !canIUse('SystemCapability.Communication.NetManager.Core')) {
      return
    }
    try {
      const listener = connection.createNetConnection()
      this.active = listener
      let observed: boolean | undefined = undefined
      const report = (online: boolean): void => {
        if (this.active === listener && observed !== online) {
          observed = online
          changed(online)
        }
      }
      listener.on('netLost', () => report(false))
      listener.on('netUnavailable', () => report(false))
      listener.on('netAvailable', () => report(true))
      listener.register((error) => {
        if (this.active !== listener) {
          if (!error) {
            this.release(listener)
          }
          return
        }
        if (error) {
          // Fall back to ordinary polling if the network service is unavailable.
          report(true)
          this.active = undefined
          return
        }
        this.registered = true
        if (observed === undefined) {
          try {
            report(connection.hasDefaultNetSync())
          } catch {
            // Continue listening for changes if the initial query fails.
          }
        }
      })
    } catch {
      this.stop()
    }
  }

  stop(): void {
    const listener = this.active
    this.active = undefined
    if (listener && this.registered) {
      this.registered = false
      this.release(listener)
    }
  }

  private release(listener: connection.NetConnection): void {
    try {
      listener.unregister(() => {})
    } catch {
      // Any queued callbacks are already detached from the page.
    }
  }
}
