import AppKit
import SwiftUI
import IOKit.ps
import Carbon.HIToolbox
import ServiceManagement
import ApplicationServices
import Network
import QuartzCore
import CoreAudio
import Combine
import UniformTypeIdentifiers
import ScreenCaptureKit

// MARK: - Okna

final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Wspólny przepis na bezramkowe, nieaktywujące okno z zawartością SwiftUI.
/// Wołający ustawia tylko to, czym pasek różni się od menu Start.
func makePanel<P: NSPanel, V: View>(_ type: P.Type, contentRect: NSRect,
                                    level: NSWindow.Level,
                                    behavior: NSWindow.CollectionBehavior,
                                    root: V) -> P {
    let p = P(contentRect: contentRect, styleMask: [.borderless, .nonactivatingPanel],
              backing: .buffered, defer: false)
    p.level = level
    p.collectionBehavior = behavior
    p.isOpaque = false
    p.backgroundColor = .clear
    p.hidesOnDeactivate = false
    let host = FirstMouseHostingView(rootView: root)
    host.sizingOptions = []
    p.contentView = host
    return p
}

final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

struct VisualEffect: NSViewRepresentable {
    var material: NSVisualEffectView.Material
    var cornerRadius: CGFloat = 0

    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = .behindWindow
        v.state = .active
        if cornerRadius > 0 { v.maskImage = Self.mask(cornerRadius) }
        return v
    }

    func updateNSView(_ v: NSVisualEffectView, context: Context) { v.material = material }

    static func mask(_ r: CGFloat) -> NSImage {
        let edge = 2 * r + 1
        let img = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.set()
            NSBezierPath(roundedRect: rect, xRadius: r, yRadius: r).fill()
            return true
        }
        img.capInsets = NSEdgeInsets(top: r, left: r, bottom: r, right: r)
        img.resizingMode = .stretch
        return img
    }
}

final class StartMenu: NSObject, NSWindowDelegate {
    static let shared = StartMenu()
    private var panel: KeyPanel!
    var widoczny: Bool { panel?.isVisible == true }
    /// Gdzie menu jest na ekranie, gdy jest otwarte — puszczona nad nim ikona z paska
    /// nie jest odpinana.
    var ramka: NSRect? { widoczny ? panel.frame : nil }
    private var lastClose = Date.distantPast
    private var activatedSelf = false

    func setup() {
        let p = makePanel(KeyPanel.self,
                          contentRect: NSRect(origin: .zero, size: Config.startSize(na: barScreenFrame)),
                          level: .popUpMenu,
                          behavior: [.canJoinAllSpaces, .transient, .ignoresCycle, .fullScreenAuxiliary],
                          root: StartMenuView())
        p.hasShadow = true
        p.delegate = self
        panel = p

        // Strzałki po wynikach i po liście A–Z, Esc zamyka
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self, self.panel.isKeyWindow else { return e }
            let model = AppModel.shared
            switch Int(e.keyCode) {
            case kVK_DownArrow: model.moveSelection(1); return nil
            case kVK_UpArrow: model.moveSelection(-1); return nil
            case kVK_RightArrow: return model.moveSelectionHorizontally(1) ? nil : e
            case kVK_LeftArrow: return model.moveSelectionHorizontally(-1) ? nil : e
            case kVK_Escape: self.hide(); return nil
            default: return e
            }
        }
    }

    func toggle() {
        if panel.isVisible { hide(); return }
        if Date().timeIntervalSince(lastClose) < 0.25 { return } // klik w Start zamknął menu przez utratę fokusu
        show()
    }

    func show() {
        if panel.isVisible { return }
        WindowPeek.shared.hide()
        if Settings.shared.szukajPlikow { WyszukiwaniePlikow.shared.odswiezOstatnie() }
        let f = ekranPodKursorem
        let s = Config.startSize(na: f)
        let final = NSRect(x: f.midX - s.width / 2, y: f.minY + Config.barHeight + 10,
                           width: s.width, height: s.height)
        AppModel.shared.resetStart()

        // wysuwanie z dołu; przy „Ogranicz ruch" samo przenikanie
        let bezRuchu = OgraniczonyRuch.wlaczony
        panel.alphaValue = 0
        panel.setFrame(bezRuchu ? final : final.offsetBy(dx: 0, dy: -28), display: true)
        panel.makeKeyAndOrderFront(nil)
        if !panel.isKeyWindow {
            activatedSelf = true
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
        }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = bezRuchu ? 0.12 : 0.18
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            if !bezRuchu { self.panel.animator().setFrame(final, display: true) }
            self.panel.animator().alphaValue = 1
        } completionHandler: {
            self.panel.invalidateShadow()
        }
    }

    func hide() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        lastClose = Date()
        if activatedSelf {
            activatedSelf = false
            AppModel.shared.frontmostApp?.activate(options: [])
        }
    }

    func windowDidResignKey(_ notification: Notification) { hide() }
}
