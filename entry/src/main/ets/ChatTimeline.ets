import { MessageWindow } from './MessageWindow'
import type { MessageRow } from './MessageWindow'
import { selectMessageHit } from './MessageSearch'
import type { MessageHit, MessageSelection } from './MessageSearch'
import type { Message } from './T3'

// Owned by the page so that refreshes and navigation can cancel delayed
// jumps even before the list mounts or after its destination disappears.
export class ChatTimeline {
  private history: MessageWindow = new MessageWindow()
  private hits: MessageHit[] = []
  private owner: () => string | undefined
  private polling: () => boolean
  private visible: () => boolean
  private scrollTimer: number = -1
  scroll: Scroller = new Scroller()
  chatMounted: boolean = false
  searchOpen: boolean = false
  searchText: string = ''
  selection: MessageSelection = selectMessageHit([], 0)
  messages: MessageRow[] = []
  loaded: boolean = false
  hasEarlier: boolean = false
  atEnd: boolean = true
  showTop: boolean = false

  constructor(owner: () => string | undefined, polling: () => boolean, visible: () => boolean) {
    this.owner = owner
    this.polling = polling
    this.visible = visible
  }

  update(messages: Message[], previousPending: number, pending: number, manual: boolean): void {
    this.loaded = true
    const last = this.messages[this.messages.length - 1]
    // Rows are mutated in place during streaming, so capture the old values.
    const lastId = last?.id
    const lastText = last?.text
    const attachments = last?.attachments.length ?? 0
    const prevCount = this.messages.length + previousPending
    this.messages = this.history.update(messages, this.atEnd && !this.selection.count)
    this.hasEarlier = this.history.hasEarlier()
    if (this.searchText) {
      this.searchMessages(this.searchText, true)
    }
    const tail = messages[messages.length - 1]
    const count = this.messages.length + pending
    if (count !== prevCount || lastId !== tail?.id || lastText !== tail?.text ||
      attachments !== (tail?.attachments?.length ?? 0) || manual) {
      this.followLatest(prevCount > 0)
    }
  }

  loadEarlier(): void {
    this.pauseFollowing()
    this.messages = this.history.earlier()
    this.hasEarlier = this.history.hasEarlier()
  }

  cancelScroll(): void {
    clearTimeout(this.scrollTimer)
    this.scrollTimer = -1
  }

  resized(): void {
    if (this.scrollTimer === -1) {
      this.followLatest(false)
    }
  }

  followLatest(animate: boolean): void {
    const id = this.owner()
    if (!id || !this.atEnd || !this.polling() || this.selection.count) {
      return
    }
    clearTimeout(this.scrollTimer)
    this.scrollTimer = setTimeout(() => {
      this.scrollTimer = -1
      if (!this.atEnd || this.owner() !== id || !this.polling() || !this.chatMounted) {
        return
      }
      if (animate) {
        this.scroll.scrollEdge(Edge.Bottom, { velocity: 2400 })
      } else {
        this.scroll.scrollEdge(Edge.Bottom)
      }
    }, 60)
  }

  pauseFollowing(): void {
    this.atEnd = false
    this.cancelScroll()
  }

  trackScroll(offset: number, source: ScrollSource): void {
    if (offset < 0 && source !== ScrollSource.SCROLLER && source !== ScrollSource.SCROLLER_ANIMATION &&
      source !== ScrollSource.EDGE_EFFECT) {
      this.pauseFollowing()
    }
  }

  jumpToTop(): void {
    this.pauseFollowing()
    this.scroll.scrollEdge(Edge.Top)
  }

  jumpToLatest(): void {
    this.closeSearch()
    this.atEnd = true
    this.scroll.scrollEdge(Edge.Bottom)
  }

  closeSearch(): void {
    this.searchOpen = false
    this.searchMessages('')
  }

  searchMessages(query: string, refresh: boolean = false): void {
    this.searchText = query
    this.hits = this.history.search(query)
    const retained = refresh ? this.hits.findIndex((hit: MessageHit) => hit.id === this.selection.id) : -1
    this.showMatch(Math.max(0, retained), retained < 0)
  }

  showMatch(index: number, jump: boolean = true): void {
    const previous = this.selection
    this.selection = selectMessageHit(this.hits, index)
    if (!this.selection.count) {
      if (previous.count) {
        this.cancelScroll()
      }
      return
    }
    this.messages = this.history.reveal(this.hits[this.selection.position - 1])
    this.hasEarlier = this.history.hasEarlier()
    if (!jump) {
      return
    }
    this.pauseFollowing()
    const owner = this.owner()
    // Let ArkUI mount newly exposed rows. A refresh can change both
    // the snapshot index and the load-earlier header before this runs.
    this.scrollTimer = setTimeout(() => {
      this.scrollTimer = -1
      if (this.visible() && this.chatMounted && owner && this.owner() === owner && this.selection.count) {
        const hit = this.hits[this.selection.position - 1]
        this.scroll.scrollToIndex(this.history.listIndex(hit), false, ScrollAlign.START)
      }
    }, 60)
  }

  clearHistory(): void {
    this.closeSearch()
    this.messages = this.history.update([], true)
    this.loaded = false
    this.hasEarlier = false
    this.showTop = false
  }
}
