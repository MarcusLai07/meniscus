// The notices above the dock's middle (docs/DOCK.md, "Notices"): a small piece that comes for two seconds on the display the pointer
// is on. Clicks go through it.

import AppKit
import BarModel
import Engine
import SwiftUI

struct NoticeView: View {
    static let height: CGFloat = 38, widest: CGFloat = 420
    var notice: DockNotice
    var theme: Theme

    var body: some View {
        HStack(spacing: 10) {
            // As wide for every volume.
            Image(systemName: notice.symbol).font(.system(size: 15, weight: .semibold)).frame(width: 24)
            if let level = notice.level {
                LiquidTube(level: level, theme: theme, wash: theme.kit == .liquid ? nil : [theme.accent, theme.accent]).frame(width: 130, height: 8).accessibilityHidden(true)
                Text(notice.text).font(theme.font(13, .semibold, digits: true)).frame(width: 50, alignment: .trailing)
            } else {
                Text(notice.text).font(theme.font(13, .semibold)).truncationMode(.middle)
            }
        }
        .lineLimit(1)
        .foregroundStyle(Color(theme.text))
        .padding(.leading, 12).padding(.trailing, 16)
        .frame(height: Self.height)
        .background(Island(theme: theme, radius: theme.kit == .liquid ? Self.height / 2 : min(theme.radius * 1.4, Self.height / 2), glass: true))
        .frame(maxWidth: Self.widest)
        .accessibilityElement(children: .combine)
    }
}

private final class NoticeModel: ObservableObject {
    @Published var notice: DockNotice?
    @Published var theme = Theme.classic
}

private struct NoticeHost: View {
    @ObservedObject var model: NoticeModel

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.clear
            if let notice = model.notice {
                NoticeView(notice: notice, theme: model.theme).fixedSize()
                    .transition(.opacity.combined(with: .offset(y: Motion.isReduced ? 0 : 10)))
            }
        }
        .animation(Motion.spring ?? .easeOut(duration: 0.15), value: model.notice == nil)
    }
}

@MainActor
final class DockNoticeBoard {
    /// The display it shows on, and where it ends there. Global, from the top left.
    var place: () -> (display: DisplayInfo, bottom: CGFloat)? = { nil }
    var theme = Theme.classic { didSet { model.theme = theme } }

    private let watch = NoticeWatch(), model = NoticeModel(), tile = Tile(level: Tile.dock, clickThrough: true)
    private var notices = DockNotices()
    private var ending: DispatchWorkItem?

    init() {
        let model = model
        tile.contentView = NSHostingView(rootView: NoticeHost(model: model))
        watch.onNotice = { [weak self] notice in MainActor.assumeIsolated { self?.show(notice) } }
    }

    func start() { watch.start() }

    func stop() {
        watch.stop()
        ending?.cancel()
        notices = DockNotices()
        model.notice = nil
        tile.hide()
    }

    func show(_ notice: DockNotice) {
        let now = ProcessInfo.processInfo.systemUptime, already = notices.showing != nil
        notices.show(notice, now: now)
        guard let place = place() else { return }
        // It stays where it came while it goes on.
        if !already {
            let height = NoticeView.height + 12
            tile.move(to: CGRect(x: place.display.frame.midX - NoticeView.widest / 2, y: place.bottom - height, width: NoticeView.widest, height: height), animated: false)
        }
        tile.show()
        tile.orderFrontRegardless()
        model.notice = notices.showing
        end()
    }

    private func end() {
        ending?.cancel()
        guard let ends = notices.ends else { return }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.notices.tick(now: ProcessInfo.processInfo.systemUptime)
                guard self.notices.showing == nil else { return self.end() }
                self.model.notice = nil
                // Once it has faded.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { MainActor.assumeIsolated { if self.notices.showing == nil { self.tile.hide() } } }
            }
        }
        ending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + max(ends - ProcessInfo.processInfo.systemUptime, 0), execute: work)
    }
}
