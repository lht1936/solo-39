import Foundation
import Combine

enum DeviceType: String, Codable {
    case camera
    case microphone
}

struct UsageRecord: Identifiable, Codable, Equatable {
    let id: UUID
    let bundleID: String
    let appName: String
    let deviceType: DeviceType
    let timestamp: Date
    
    init(bundleID: String, appName: String, deviceType: DeviceType) {
        self.id = UUID()
        self.bundleID = bundleID
        self.appName = appName
        self.deviceType = deviceType
        self.timestamp = Date()
    }
}

struct AppUsageStats: Identifiable {
    let id = UUID()
    let bundleID: String
    let appName: String
    var cameraUsageCount: Int
    var microphoneUsageCount: Int
    var lastUsed: Date?
    
    var totalUsageCount: Int {
        cameraUsageCount + microphoneUsageCount
    }
}

class HistoryManager: ObservableObject {
    static let shared = HistoryManager()
    
    @Published var records: [UsageRecord] = []
    
    private let userDefaultsKey = "CamMicMonitor_History"
    private let maxRecords = 1000
    
    private init() {
        loadRecords()
    }
    
    func recordUsage(bundleID: String, appName: String, deviceType: DeviceType) {
        let record = UsageRecord(bundleID: bundleID, appName: appName, deviceType: deviceType)
        records.insert(record, at: 0)
        
        if records.count > maxRecords {
            records = Array(records.prefix(maxRecords))
        }
        
        saveRecords()
    }
    
    func getRecords(for bundleID: String? = nil, deviceType: DeviceType? = nil) -> [UsageRecord] {
        var filtered = records
        
        if let bundleID = bundleID {
            filtered = filtered.filter { $0.bundleID == bundleID }
        }
        
        if let deviceType = deviceType {
            filtered = filtered.filter { $0.deviceType == deviceType }
        }
        
        return filtered
    }
    
    func getUsageStats() -> [AppUsageStats] {
        var statsDict: [String: AppUsageStats] = [:]
        
        for record in records {
            if var stats = statsDict[record.bundleID] {
                switch record.deviceType {
                case .camera:
                    stats.cameraUsageCount += 1
                case .microphone:
                    stats.microphoneUsageCount += 1
                }
                if stats.lastUsed == nil || record.timestamp > stats.lastUsed! {
                    stats.lastUsed = record.timestamp
                }
                statsDict[record.bundleID] = stats
            } else {
                let stats = AppUsageStats(
                    bundleID: record.bundleID,
                    appName: record.appName,
                    cameraUsageCount: record.deviceType == .camera ? 1 : 0,
                    microphoneUsageCount: record.deviceType == .microphone ? 1 : 0,
                    lastUsed: record.timestamp
                )
                statsDict[record.bundleID] = stats
            }
        }
        
        return Array(statsDict.values).sorted { $0.totalUsageCount > $1.totalUsageCount }
    }
    
    func clearHistory() {
        records.removeAll()
        saveRecords()
    }
    
    private func loadRecords() {
        guard let data = UserDefaults.standard.data(forKey: userDefaultsKey),
              let decoded = try? JSONDecoder().decode([UsageRecord].self, from: data) else {
            return
        }
        records = decoded
    }
    
    private func saveRecords() {
        guard let data = try? JSONEncoder().encode(records) else { return }
        UserDefaults.standard.set(data, forKey: userDefaultsKey)
    }
}
