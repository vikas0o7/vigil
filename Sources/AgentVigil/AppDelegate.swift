import AppKit
import Combine
import SwiftUI

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var viewModel: AppViewModel!
    private var cancellables = Set<AnyCancellable>()
    private var eventMonitor: Any?

    public func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        if DemoSnapshots.isRequested {
            DemoSnapshots.runAndExit()
        }

        viewModel = AppViewModel()

        popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        popover.contentSize = NSSize(width: 368, height: 480)
        popover.contentViewController = NSHostingController(rootView: PopoverRootView(viewModel: viewModel))

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(togglePopover(_:))
            button.imagePosition = .imageLeading
        }

        updateStatusItemAppearance()

        viewModel.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.updateStatusItemAppearance()
                }
            }
            .store(in: &cancellables)
    }

    public func applicationWillTerminate(_ notification: Notification) {
        viewModel?.quitApp()
    }

    @objc private func togglePopover(_ sender: Any?) {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            closePopover(sender)
        } else {
            viewModel.refreshFromDiskAndHardware()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
            startOutsideClickMonitor()
        }
    }

    private func closePopover(_ sender: Any?) {
        popover.performClose(sender)
        stopOutsideClickMonitor()
    }

    public func popoverDidClose(_ notification: Notification) {
        stopOutsideClickMonitor()
    }

    private func startOutsideClickMonitor() {
        stopOutsideClickMonitor()
        eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                if self?.popover.isShown == true {
                    self?.closePopover(nil)
                }
            }
        }
    }

    private func stopOutsideClickMonitor() {
        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
            eventMonitor = nil
        }
    }

    private func updateStatusItemAppearance() {
        guard let button = statusItem?.button, let vm = viewModel else { return }

        let symbolName: String
        if vm.countdownSecondsRemaining != nil {
            symbolName = "timer"
        } else if vm.state.manualPauseRequested || vm.primarySession?.checkpointRequestedAt != nil {
            symbolName = "pause.circle.fill"
        } else if vm.isKeepingAwake {
            symbolName = "eye.fill"
        } else {
            symbolName = "moon.zzz"
        }

        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "AgentVigil")
        image?.isTemplate = true
        button.image = image

        let summary = vm.statusBarSummaryText
        button.title = summary.isEmpty ? "" : " \(summary)"
    }
}
