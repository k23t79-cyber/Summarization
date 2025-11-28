// CSVExportService.swift - COMPLETE NEW 12-COLUMN FORMAT
import Foundation
import RealmSwift

class CSVExportService {
    static let shared = CSVExportService()
    
    private let realmConfig: Realm.Configuration
    
    private init() {
        realmConfig = Realm.Configuration(
            schemaVersion: 9,
            deleteRealmIfMigrationNeeded: true
        )
    }
    
    // MARK: - Export All CSVs
    func exportAllCSVs(userName: String) -> [URL] {
        var exportedFiles: [URL] = []
        
        // 1. Behavioral CSV
        if let behavioralURL = exportBehavioralCSV(userName: userName) {
            exportedFiles.append(behavioralURL)
            print("✅ Behavioral CSV exported")
        }
        
        // 2. Location Clusters CSV (NEW 12-COLUMN FORMAT)
        if let clustersURL = exportLocationClustersCSV(userName: userName) {
            exportedFiles.append(clustersURL)
            print("✅ LocationClusters CSV exported (12 columns)")
        }
        
        // 3. Security CSV
        if let securityURL = exportSecurityCSV(userName: userName) {
            exportedFiles.append(securityURL)
            print("✅ Security CSV exported")
        }
        
        return exportedFiles
    }
    
    // MARK: - 1. Behavioral CSV
    private func exportBehavioralCSV(userName: String) -> URL? {
        guard let realm = try? Realm(configuration: realmConfig) else {
            print("❌ Cannot open Realm for behavioral export")
            return nil
        }
        
        let snapshots = realm.objects(DataSnapshot.self)
            .filter("userName == %@", userName)
            .sorted(byKeyPath: "timestamp", ascending: true)
        
        if snapshots.isEmpty {
            print("⚠️ No snapshots to export")
            return nil
        }
        
        var csvContent = "id,Name,model,timestamp,location,accuracy,gyroscope,magnitude,activity,activityConfidence,typingSpeed,touchCount,direction,position,area,zoomAction,network,uploaded\n"
        
        for snapshot in snapshots {
            let location: String
            if snapshot.latitude != 0 && snapshot.longitude != 0 {
                location = "\(snapshot.latitude),\(snapshot.longitude)"
            } else {
                location = ""
            }
            
            let accuracy = snapshot.accuracy > 0 ? String(Int(snapshot.accuracy)) : ""
            let gyroscope = "\(snapshot.accelX),\(snapshot.accelY),\(snapshot.accelZ)"
            let magnitude = snapshot.magnitude
            let position = "\(snapshot.touchPositionX),\(snapshot.touchPositionY)"
            let zoomAction = snapshot.zoomAction.isEmpty ? "None" : snapshot.zoomAction
            
            let row = """
            \(snapshot.id),"\(escapeCSV(snapshot.userName))","\(escapeCSV(snapshot.deviceModel))","\(DateFormatter.csvFormatter.string(from: snapshot.timestamp))","\(escapeCSV(location))",\(accuracy),"\(gyroscope)",\(magnitude),"\(escapeCSV(snapshot.activity))",\(snapshot.activityConfidence),\(snapshot.typingSpeed),\(snapshot.touchCount),"\(escapeCSV(snapshot.direction))","\(position)",\(snapshot.touchArea),"\(escapeCSV(zoomAction))","\(escapeCSV(snapshot.network))",\(snapshot.uploaded)
            """
            csvContent += row + "\n"
        }
        
        let fileName = "\(userName)_Behavioral_\(DateFormatter.fileFormatter.string(from: Date())).csv"
        return saveCSVToFile(content: csvContent, fileName: fileName)
    }
    
    // MARK: - 2. Location Clusters CSV (NEW 12-COLUMN FORMAT)
    private func exportLocationClustersCSV(userName: String) -> URL? {
        guard let realm = try? Realm(configuration: realmConfig) else {
            print("❌ Cannot open Realm for clusters export")
            return nil
        }
        
        // ✅ TESTING: Use 2 minutes (change to 45 for production)
        let sessions = realm.objects(ClusterSession.self)
            .filter("userId == %@ AND duration >= 2", userName)  // ✅ Changed from 45 to 2
            .sorted(byKeyPath: "startTime", ascending: true)
        
        if sessions.isEmpty {
            print("⚠️ No qualified cluster sessions (2+ min) to export")  // ✅ Updated message
            return nil
        }
        
        // ✅ 12-COLUMN CSV HEADER
        var csvContent = "id,clusterId,latitude,longitude,firstVisitTime,lastTime,duration,totalDuration,visitCount,priority,label,day\n"
        
        var rowId = 1
        for session in sessions {
            let priorityStr = session.priority != nil ? String(session.priority!) : "NULL"
            let labelStr = session.label ?? "NULL"
            
            let row = """
            \(rowId),"\(session.clusterId)",\(String(format: "%.10f", session.centerLatitude)),\(String(format: "%.10f", session.centerLongitude)),"\(session.firstVisit)","\(session.lastVisit)",\(session.duration),\(session.totalDuration),\(session.visitCount),\(priorityStr),\(labelStr),"\(session.dayLabel)"
            """
            csvContent += row + "\n"
            rowId += 1
        }
        
        print("📊 LocationClusters CSV: \(sessions.count) sessions exported")
        print("   Format: 12 columns with totalDuration and priority")
        
        let fileName = "\(userName)_LocationClusters_\(DateFormatter.fileFormatter.string(from: Date())).csv"
        return saveCSVToFile(content: csvContent, fileName: fileName)
    }
    // MARK: - 3. Security CSV
    private func exportSecurityCSV(userName: String) -> URL? {
        guard let realm = try? Realm(configuration: realmConfig) else {
            print("❌ Cannot open Realm for security export")
            return nil
        }
        
        let snapshots = realm.objects(DataSnapshot.self)
            .filter("userName == %@", userName)
            .sorted(byKeyPath: "timestamp", ascending: true)
        
        if snapshots.isEmpty {
            return nil
        }
        
        var csvContent = "id,timestamp,isRooted,isVpnActive\n"
        
        var securityRecordId = 1
        for (index, snapshot) in snapshots.enumerated() {
            if index % 10 == 0 {
                let isRooted = false
                let isVpnActive = false
                
                let row = """
                \(securityRecordId),"\(DateFormatter.csvFormatter.string(from: snapshot.timestamp))",\(isRooted),\(isVpnActive)
                """
                csvContent += row + "\n"
                securityRecordId += 1
            }
        }
        
        let fileName = "\(userName)_Security_\(DateFormatter.fileFormatter.string(from: Date())).csv"
        return saveCSVToFile(content: csvContent, fileName: fileName)
    }
    
    // MARK: - Helper Methods
    
    private func escapeCSV(_ value: String) -> String {
        return value.replacingOccurrences(of: "\"", with: "\"\"")
    }
    
    private func saveCSVToFile(content: String, fileName: String) -> URL? {
        let paths = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)
        let documentsDirectory = paths[0]
        let fileURL = documentsDirectory.appendingPathComponent(fileName)
        
        do {
            try content.write(to: fileURL, atomically: true, encoding: .utf8)
            print("📁 CSV saved: \(fileName)")
            return fileURL
        } catch {
            print("❌ Failed to save CSV: \(error.localizedDescription)")
            return nil
        }
    }
}

// MARK: - DateFormatter Extension
extension DateFormatter {
    static let fileFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmmss_SSS" 
        formatter.timeZone = TimeZone.current
        return formatter
    }()
}
