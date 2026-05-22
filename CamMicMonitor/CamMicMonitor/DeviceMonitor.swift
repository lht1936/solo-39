import Foundation
import AppKit
import AVFoundation
import Combine

class DeviceMonitor: ObservableObject {
    static let shared = DeviceMonitor()
    
    @Published var activeApps: [AppDeviceUsage] = []
    @Published var isCameraActive: Bool = false
    @Published var isMicrophoneActive: Bool = false
    
    private var timer: Timer?
    private var historyManager = HistoryManager.shared
    private var permissionManager = PermissionManager.shared
    
    private init() {}
    
    func startMonitoring() {
        checkDevicePermissions()
        
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.pollDeviceUsage()
        }
        
        NotificationCenter.default.addObserver(
            forName: NSNotification.Name.AVCaptureDeviceWasConnected,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.pollDeviceUsage()
        }
        
        NotificationCenter.default.addObserver(
            forName: NSNotification.Name.AVCaptureDeviceWasDisconnected,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.pollDeviceUsage()
        }
    }
    
    func stopMonitoring() {
        timer?.invalidate()
        timer = nil
    }
    
    private func checkDevicePermissions() {
        let cameraStatus = AVCaptureDevice.authorizationStatus(for: .video)
        let micStatus = AVCaptureDevice.authorizationStatus(for: .audio)
        
        if cameraStatus == .notDetermined {
            AVCaptureDevice.requestAccess(for: .video) { _ in }
        }
        
        if micStatus == .notDetermined {
            AVCaptureDevice.requestAccess(for: .audio) { _ in }
        }
    }
    
    private func pollDeviceUsage() {
        DispatchQueue.global(qos: .background).async { [weak self] in
            guard let self = self else { return }
            
            let cameraDevices = AVCaptureDevice.devices(for: .video)
            let micDevices = AVCaptureDevice.devices(for: .audio)
            
            var cameraInUse = false
            var micInUse = false
            
            for device in cameraDevices {
                if device.isInUseByAnotherApplication || device.isSuspended {
                    cameraInUse = true
                    break
                }
            }
            
            for device in micDevices {
                if device.isInUseByAnotherApplication || device.isSuspended {
                    micInUse = true
                    break
                }
            }
            
            DispatchQueue.main.async {
                self.isCameraActive = cameraInUse
                self.isMicrophoneActive = micInUse
                
                self.updateActiveApps(cameraActive: cameraInUse, micActive: micInUse)
            }
        }
    }
    
    private func updateActiveApps(cameraActive: Bool, micActive: Bool) {
        let runningApps = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
        
        var newActiveApps: [AppDeviceUsage] = []
        
        for app in runningApps {
            guard let bundleID = app.bundleIdentifier,
                  let appName = app.localizedName else { continue }
            
            var usingCamera = false
            var usingMicrophone = false
            
            if cameraActive || micActive {
                let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
                for window in windows {
                    if let windowOwnerPID = window[kCGWindowOwnerPID as String] as? pid_t,
                       windowOwnerPID == app.processIdentifier {
                        if cameraActive {
                            usingCamera = true
                        }
                        if micActive {
                            usingMicrophone = true
                        }
                        break
                    }
                }
            }
            
            if usingCamera || usingMicrophone {
                let usage = AppDeviceUsage(
                    bundleID: bundleID,
                    appName: appName,
                    processID: app.processIdentifier,
                    isUsingCamera: usingCamera,
                    isUsingMicrophone: usingMicrophone,
                    startTime: Date()
                )
                
                newActiveApps.append(usage)
                
                if !activeApps.contains(where: { $0.bundleID == bundleID }) {
                    handleNewActiveApp(usage)
                }
                
                historyManager.recordUsage(
                    bundleID: bundleID,
                    appName: appName,
                    deviceType: usingCamera ? .camera : .microphone
                )
            }
        }
        
        activeApps = newActiveApps
        
        NotificationCenter.default.post(
            name: NSNotification.Name("DeviceStatusChanged"),
            object: nil
        )
    }
    
    private func handleNewActiveApp(_ usage: AppDeviceUsage) {
        let status = permissionManager.checkPermission(for: usage.bundleID)
        
        switch status {
        case .deny:
            terminateApp(pid: usage.processID)
        case .ask:
            showPermissionAlert(for: usage)
        case .allow:
            break
        }
    }
    
    private func showPermissionAlert(for usage: AppDeviceUsage) {
        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.messageText = "应用正在尝试访问设备"
            alert.informativeText = "\"\(usage.appName)\" 正在尝试访问\(usage.isUsingCamera ? "摄像头" : "")\(usage.isUsingCamera && usage.isUsingMicrophone ? "和" : "")\(usage.isUsingMicrophone ? "麦克风" : "")。是否允许？"
            alert.alertStyle = .warning
            
            let allowButton = alert.addButton(withTitle: "允许")
            let allowAlwaysButton = alert.addButton(withTitle: "始终允许")
            let denyButton = alert.addButton(withTitle: "拒绝")
            let denyAlwaysButton = alert.addButton(withTitle: "始终拒绝")
            
            let response = alert.runModal()
            
            switch response {
            case .alertFirstButtonReturn:
                break
            case .alertSecondButtonReturn:
                self.permissionManager.setPermission(.allow, for: usage.bundleID, appName: usage.appName)
            case .alertThirdButtonReturn:
                self.terminateApp(pid: usage.processID)
            case .alertFourthButtonReturn:
                self.permissionManager.setPermission(.deny, for: usage.bundleID, appName: usage.appName)
                self.terminateApp(pid: usage.processID)
            default:
                break
            }
        }
    }
    
    private func terminateApp(pid: pid_t) {
        let runningApps = NSWorkspace.shared.runningApplications
        for app in runningApps {
            if app.processIdentifier == pid {
                app.terminate()
                break
            }
        }
    }
}

struct AppDeviceUsage: Identifiable, Equatable {
    let id = UUID()
    let bundleID: String
    let appName: String
    let processID: pid_t
    let isUsingCamera: Bool
    let isUsingMicrophone: Bool
    let startTime: Date
}
