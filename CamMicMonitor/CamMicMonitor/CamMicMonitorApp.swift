import SwiftUI
import AppKit
import AVFoundation

@main
struct CamMicMonitorApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    
    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}

class AppDelegate: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem!
    var monitor: DeviceMonitor!
    var popover: NSPopover!
    var permissionManager: PermissionManager!
    
    func applicationDidFinishLaunching(_ notification: Notification) {
        permissionManager = PermissionManager.shared
        monitor = DeviceMonitor.shared
        
        setupStatusItem()
        setupPopover()
        
        monitor.startMonitoring()
    }
    
    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        
        if let button = statusItem.button {
            updateStatusIcon(isActive: false)
            button.action = #selector(togglePopover(_:))
            button.target = self
        }
        
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(deviceStatusChanged),
            name: NSNotification.Name("DeviceStatusChanged"),
            object: nil
        )
    }
    
    private func setupPopover() {
        popover = NSPopover()
        popover.contentSize = NSSize(width: 400, height: 500)
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(
            rootView: MainView()
                .environmentObject(monitor)
                .environmentObject(permissionManager)
        )
    }
    
    @objc private func togglePopover(_ sender: AnyObject?) {
        if let button = statusItem.button {
            if popover.isShown {
                popover.performClose(sender)
            } else {
                popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
                popover.contentViewController?.view.window?.makeKey()
            }
        }
    }
    
    @objc private func deviceStatusChanged() {
        DispatchQueue.main.async {
            let isActive = self.monitor.activeApps.count > 0
            self.updateStatusIcon(isActive: isActive)
        }
    }
    
    private func updateStatusIcon(isActive: Bool) {
        guard let button = statusItem.button else { return }
        
        let image = NSImage(size: NSSize(width: 18, height: 18))
        image.lockFocus()
        
        let rect = NSRect(x: 2, y: 2, width: 14, height: 14)
        let path = NSBezierPath(ovalIn: rect)
        
        if isActive {
            NSColor.green.setFill()
            path.fill()
            NSColor.green.setStroke()
        } else {
            NSColor.gray.setFill()
            path.fill()
            NSColor.gray.setStroke()
        }
        path.lineWidth = 1
        path.stroke()
        
        image.unlockFocus()
        image.isTemplate = false
        
        button.image = image
    }
    
    func applicationWillTerminate(_ notification: Notification) {
        monitor.stopMonitoring()
    }
}
