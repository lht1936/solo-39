import SwiftUI
import AppKit

struct MainView: View {
    @EnvironmentObject var monitor: DeviceMonitor
    @EnvironmentObject var permissionManager: PermissionManager
    @StateObject private var historyManager = HistoryManager.shared
    @State private var selectedTab = 0
    
    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $selectedTab) {
                Text("活动").tag(0)
                Text("权限").tag(1)
                Text("历史").tag(2)
                Text("统计").tag(3)
            }
            .pickerStyle(.segmented)
            .padding()
            
            TabView(selection: $selectedTab) {
                ActiveAppsView()
                    .tag(0)
                    .environmentObject(monitor)
                    .environmentObject(permissionManager)
                
                PermissionsView()
                    .tag(1)
                    .environmentObject(permissionManager)
                
                HistoryView()
                    .tag(2)
                    .environmentObject(historyManager)
                
                StatisticsView()
                    .tag(3)
                    .environmentObject(historyManager)
            }
            .frame(maxHeight: .infinity)
            
            Divider()
            
            HStack {
                Button("退出") {
                    NSApplication.shared.terminate(nil)
                }
                Spacer()
                Text("CamMic Monitor")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding()
        }
        .frame(width: 400, height: 500)
    }
}

struct ActiveAppsView: View {
    @EnvironmentObject var monitor: DeviceMonitor
    @EnvironmentObject var permissionManager: PermissionManager
    @State private var runningApps: [NSRunningApplication] = []
    @State private var timer: Timer?
    
    var body: some View {
        VStack {
            HStack {
                StatusIndicatorView(
                    title: "摄像头",
                    isActive: monitor.isCameraActive,
                    activeColor: .green
                )
                StatusIndicatorView(
                    title: "麦克风",
                    isActive: monitor.isMicrophoneActive,
                    activeColor: .orange
                )
            }
            .padding()
            
            if monitor.isCameraActive || monitor.isMicrophoneActive {
                Text("⚠️ 设备正在使用中")
                    .font(.caption)
                    .foregroundColor(.orange)
                    .padding(.bottom, 4)
            }
            
            if !monitor.activeApps.isEmpty {
                Text("检测到的应用:")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                
                List(monitor.activeApps) { usage in
                    ActiveAppRowView(usage: usage)
                        .environmentObject(permissionManager)
                }
                .frame(maxHeight: 150)
            }
            
            Text("运行中的应用 (快速管理):")
                .font(.caption)
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal)
                .padding(.top, 8)
            
            List(runningApps, id: \.processIdentifier) { app in
                if let bundleID = app.bundleIdentifier,
                   let appName = app.localizedName,
                   app.activationPolicy == .regular {
                    RunningAppRowView(
                        bundleID: bundleID,
                        appName: appName,
                        pid: app.processIdentifier
                    )
                    .environmentObject(permissionManager)
                }
            }
        }
        .onAppear {
            refreshRunningApps()
            timer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { _ in
                refreshRunningApps()
            }
        }
        .onDisappear {
            timer?.invalidate()
            timer = nil
        }
    }
    
    private func refreshRunningApps() {
        runningApps = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .prefix(10)
            .map { $0 }
    }
}

struct RunningAppRowView: View {
    let bundleID: String
    let appName: String
    let pid: pid_t
    @EnvironmentObject var permissionManager: PermissionManager
    
    private var currentStatus: PermissionStatus {
        permissionManager.checkPermission(for: bundleID)
    }
    
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(appName)
                    .font(.subheadline)
                Text(bundleID)
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            
            Spacer()
            
            Menu {
                switch currentStatus {
                case .allow:
                    Button("从白名单移除") {
                        permissionManager.removePermission(for: bundleID)
                    }
                case .deny:
                    Button("从黑名单移除") {
                        permissionManager.removePermission(for: bundleID)
                    }
                case .ask:
                    Button("添加到白名单") {
                        permissionManager.setPermission(.allow, for: bundleID, appName: appName)
                    }
                    Button("添加到黑名单") {
                        permissionManager.setPermission(.deny, for: bundleID, appName: appName)
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 8, height: 8)
                    Image(systemName: "ellipsis.circle")
                }
            }
            .menuStyle(.borderlessButton)
        }
    }
    
    private var statusColor: Color {
        switch currentStatus {
        case .allow: return .green
        case .deny: return .red
        case .ask: return .gray
        }
    }
}

struct StatusIndicatorView: View {
    let title: String
    let isActive: Bool
    let activeColor: Color
    
    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(isActive ? activeColor : .gray)
                .frame(width: 8, height: 8)
            Text(title)
                .font(.caption)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Color.secondary.opacity(0.1))
        .cornerRadius(8)
    }
}

struct ActiveAppRowView: View {
    let usage: AppDeviceUsage
    @EnvironmentObject var permissionManager: PermissionManager
    
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(usage.appName)
                    .font(.headline)
                HStack {
                    if usage.isUsingCamera {
                        Label("摄像头", systemImage: "video")
                            .font(.caption)
                            .foregroundColor(.green)
                    }
                    if usage.isUsingMicrophone {
                        Label("麦克风", systemImage: "mic")
                            .font(.caption)
                            .foregroundColor(.orange)
                    }
                }
            }
            
            Spacer()
            
            Menu {
                Button("添加到白名单") {
                    permissionManager.setPermission(.allow, for: usage.bundleID, appName: usage.appName)
                }
                Button("添加到黑名单") {
                    permissionManager.setPermission(.deny, for: usage.bundleID, appName: usage.appName)
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .frame(width: 30)
        }
        .padding(.vertical, 4)
    }
}

struct PermissionsView: View {
    @EnvironmentObject var permissionManager: PermissionManager
    @State private var showingAddApp = false
    @State private var newAppBundleID = ""
    @State private var newAppName = ""
    @State private var newPermission: PermissionStatus = .allow
    
    var body: some View {
        VStack {
            List {
                Section("白名单") {
                    if permissionManager.whitelist.isEmpty {
                        Text("暂无白名单应用")
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(permissionManager.whitelist) { permission in
                            PermissionRowView(permission: permission)
                                .environmentObject(permissionManager)
                        }
                    }
                }
                
                Section("黑名单") {
                    if permissionManager.blacklist.isEmpty {
                        Text("暂无黑名单应用")
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(permissionManager.blacklist) { permission in
                            PermissionRowView(permission: permission)
                                .environmentObject(permissionManager)
                        }
                    }
                }
            }
            
            Button("添加应用") {
                showingAddApp = true
            }
            .padding()
        }
        .sheet(isPresented: $showingAddApp) {
            AddPermissionView(
                isPresented: $showingAddApp,
                bundleID: $newAppBundleID,
                appName: $newAppName,
                permission: $newPermission
            )
            .environmentObject(permissionManager)
        }
    }
}

struct PermissionRowView: View {
    let permission: AppPermission
    @EnvironmentObject var permissionManager: PermissionManager
    
    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                Text(permission.appName)
                    .font(.headline)
                Text(permission.bundleID)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            
            Spacer()
            
            Menu {
                Button("移至白名单") {
                    permissionManager.setPermission(.allow, for: permission.bundleID, appName: permission.appName)
                }
                Button("移至黑名单") {
                    permissionManager.setPermission(.deny, for: permission.bundleID, appName: permission.appName)
                }
                Button("删除", role: .destructive) {
                    permissionManager.removePermission(for: permission.bundleID)
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
        }
    }
}

struct AddPermissionView: View {
    @Binding var isPresented: Bool
    @Binding var bundleID: String
    @Binding var appName: String
    @Binding var permission: PermissionStatus
    @EnvironmentObject var permissionManager: PermissionManager
    
    var body: some View {
        VStack(spacing: 16) {
            Text("添加应用权限")
                .font(.headline)
            
            TextField("应用名称", text: $appName)
                .textFieldStyle(.roundedBorder)
            
            TextField("Bundle ID", text: $bundleID)
                .textFieldStyle(.roundedBorder)
            
            Picker("权限", selection: $permission) {
                Text("允许").tag(PermissionStatus.allow)
                Text("拒绝").tag(PermissionStatus.deny)
            }
            .pickerStyle(.segmented)
            
            HStack {
                Button("取消") {
                    isPresented = false
                }
                .keyboardShortcut(.cancelAction)
                
                Button("添加") {
                    if !bundleID.isEmpty && !appName.isEmpty {
                        permissionManager.setPermission(permission, for: bundleID, appName: appName)
                        isPresented = false
                        bundleID = ""
                        appName = ""
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(bundleID.isEmpty || appName.isEmpty)
            }
        }
        .padding()
        .frame(width: 350)
    }
}

struct HistoryView: View {
    @EnvironmentObject var historyManager: HistoryManager
    @State private var selectedDevice: DeviceType? = nil
    
    var filteredRecords: [UsageRecord] {
        historyManager.getRecords(deviceType: selectedDevice)
    }
    
    var body: some View {
        VStack {
            Picker("筛选", selection: $selectedDevice) {
                Text("全部").tag(DeviceType?.none)
                Text("摄像头").tag(DeviceType?.some(.camera))
                Text("麦克风").tag(DeviceType?.some(.microphone))
            }
            .pickerStyle(.segmented)
            .padding()
            
            if filteredRecords.isEmpty {
                VStack {
                    Image(systemName: "clock")
                        .font(.largeTitle)
                        .foregroundColor(.secondary)
                    Text("暂无访问记录")
                        .foregroundColor(.secondary)
                }
                .frame(maxHeight: .infinity)
            } else {
                List(filteredRecords) { record in
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(record.appName)
                                .font(.headline)
                            Text(record.timestamp.formatted())
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        
                        Spacer()
                        
                        Image(systemName: record.deviceType == .camera ? "video" : "mic")
                            .foregroundColor(record.deviceType == .camera ? .green : .orange)
                    }
                    .padding(.vertical, 2)
                }
            }
            
            Button("清除历史") {
                historyManager.clearHistory()
            }
            .padding()
        }
    }
}

struct StatisticsView: View {
    @EnvironmentObject var historyManager: HistoryManager
    
    var body: some View {
        VStack {
            if historyManager.getUsageStats().isEmpty {
                VStack {
                    Image(systemName: "chart.bar")
                        .font(.largeTitle)
                        .foregroundColor(.secondary)
                    Text("暂无统计数据")
                        .foregroundColor(.secondary)
                }
                .frame(maxHeight: .infinity)
            } else {
                List(historyManager.getUsageStats()) { stats in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(stats.appName)
                            .font(.headline)
                        
                        HStack(spacing: 16) {
                            Label("\(stats.cameraUsageCount)", systemImage: "video")
                                .foregroundColor(.green)
                            Label("\(stats.microphoneUsageCount)", systemImage: "mic")
                                .foregroundColor(.orange)
                        }
                        .font(.caption)
                        
                        if let lastUsed = stats.lastUsed {
                            Text("最后使用: \(lastUsed.formatted())")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }
}
