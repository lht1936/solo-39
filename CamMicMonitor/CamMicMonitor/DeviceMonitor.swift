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
        if cameraActive || micActive {
            DispatchQueue.global(qos: .background).async { [weak self] in
                self?.checkRunningAppsForDeviceUsage(camera: cameraActive, mic: micActive)
            }
        } else {
            DispatchQueue.main.async {
                self.activeApps = []
            }
        }
        
        NotificationCenter.default.post(
            name: NSNotification.Name("DeviceStatusChanged"),
            object: nil
        )
    }
    
    private func checkRunningAppsForDeviceUsage(camera: Bool, mic: Bool) {
        var detectedPIDs: Set<pid_t> = []
        
        let task = Process()
        task.launchPath = "/bin/ps"
        task.arguments = ["-eo", "pid,command"]
        
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = Pipe()
        
        do {
            try task.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            task.waitUntilExit()
            
            if let output = String(data: data, encoding: .utf8) {
                let lines = output.components(separatedBy: .newlines)
                for line in lines {
                    let lowerLine = line.lowercased()
                    if (camera && (lowerLine.contains("camera") || 
                                   lowerLine.contains("video") ||
                                   lowerLine.contains("avcapture") ||
                                   lowerLine.contains("webcam"))) ||
                       (mic && (lowerLine.contains("audio") ||
                                lowerLine.contains("microphone") ||
                                lowerLine.contains("mic"))) {
                        let parts = line.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
                        if let pidStr = parts.first, let pid = pid_t(pidStr) {
                            detectedPIDs.insert(pid)
                        }
                    }
                }
            }
        } catch {}
        
        if let frontApp = NSWorkspace.shared.frontmostApplication,
           let pid = frontApp.processIdentifier as? pid_t {
            detectedPIDs.insert(pid)
        }
        
        DispatchQueue.main.async {
            self.processDetectedApps(detectedPIDs, camera: camera, mic: mic)
        }
    }
    
    private func processDetectedApps(_ pids: Set<pid_t>, camera: Bool, mic: Bool) {
        var newActiveApps: [AppDeviceUsage] = []
        let runningApps = NSWorkspace.shared.runningApplications
        
        for pid in pids {
            if let app = runningApps.first(where: { $0.processIdentifier == pid }),
               let bundleID = app.bundleIdentifier,
               let appName = app.localizedName,
               app.activationPolicy == .regular {
                
                let usage = AppDeviceUsage(
                    bundleID: bundleID,
                    appName: appName,
                    processID: pid,
                    isUsingCamera: camera,
                    isUsingMicrophone: mic,
                    startTime: Date()
                )
                
                if !activeApps.contains(where: { $0.bundleID == bundleID }) {
                    handleNewActiveApp(usage)
                }
                
                newActiveApps.append(usage)
                
                historyManager.recordUsage(
                    bundleID: bundleID,
                    appName: appName,
                    deviceType: camera ? .camera : .microphone
                )
            }
        }
        
        activeApps = newActiveApps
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
            
            switch response.rawValue {
            case 1000:
                break
            case 1001:
                self.permissionManager.setPermission(.allow, for: usage.bundleID, appName: usage.appName)
            case 1002:
                self.terminateApp(pid: usage.processID)
            case 1003:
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
