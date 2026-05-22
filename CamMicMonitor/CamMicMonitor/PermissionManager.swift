import Foundation
import Combine

enum PermissionStatus: String, Codable {
    case allow
    case deny
    case ask
}

struct AppPermission: Identifiable, Codable, Equatable {
    let id: UUID
    let bundleID: String
    let appName: String
    var status: PermissionStatus
    var lastModified: Date
    
    init(bundleID: String, appName: String, status: PermissionStatus) {
        self.id = UUID()
        self.bundleID = bundleID
        self.appName = appName
        self.status = status
        self.lastModified = Date()
    }
}

class PermissionManager: ObservableObject {
    static let shared = PermissionManager()
    
    @Published var permissions: [AppPermission] = []
    
    private let userDefaultsKey = "CamMicMonitor_Permissions"
    
    private init() {
        loadPermissions()
    }
    
    func checkPermission(for bundleID: String) -> PermissionStatus {
        if let permission = permissions.first(where: { $0.bundleID == bundleID }) {
            return permission.status
        }
        return .ask
    }
    
    func setPermission(_ status: PermissionStatus, for bundleID: String, appName: String) {
        if let index = permissions.firstIndex(where: { $0.bundleID == bundleID }) {
            permissions[index].status = status
            permissions[index].lastModified = Date()
        } else {
            let permission = AppPermission(bundleID: bundleID, appName: appName, status: status)
            permissions.append(permission)
        }
        savePermissions()
    }
    
    func removePermission(for bundleID: String) {
        permissions.removeAll { $0.bundleID == bundleID }
        savePermissions()
    }
    
    private func loadPermissions() {
        guard let data = UserDefaults.standard.data(forKey: userDefaultsKey),
              let decoded = try? JSONDecoder().decode([AppPermission].self, from: data) else {
            return
        }
        permissions = decoded
    }
    
    private func savePermissions() {
        guard let data = try? JSONEncoder().encode(permissions) else { return }
        UserDefaults.standard.set(data, forKey: userDefaultsKey)
    }
    
    var whitelist: [AppPermission] {
        permissions.filter { $0.status == .allow }
    }
    
    var blacklist: [AppPermission] {
        permissions.filter { $0.status == .deny }
    }
}
