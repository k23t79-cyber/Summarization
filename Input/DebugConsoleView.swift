//
//  DebugConsoleView.swift
//  UsersData
//
//  Created by Ri on 11/11/25.
//


// DebugConsoleView.swift - Console Output for Verification
import SwiftUI
import RealmSwift

struct DebugConsoleView: View {
    @State private var consoleOutput: String = "Ready to debug..."
    @State private var autoRefresh: Bool = true
    
    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                // Action Buttons
                actionButtons
                
                Divider()
                
                // Console Output
                ScrollView {
                    Text(consoleOutput)
                        .font(.system(.caption, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
                .background(Color.black)
                .foregroundColor(.green)
            }
            .navigationTitle("Debug Console")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if autoRefresh {
                    startAutoRefresh()
                }
            }
        }
    }
    
    private var actionButtons: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Button("📊 Show Stats") {
                    showStats()
                }
                .buttonStyle(.bordered)
                
                Button("🗺️ Show Clusters") {
                    showClusters()
                }
                .buttonStyle(.bordered)
                
                Button("📄 Export CSV") {
                    exportAndShowCSV()
                }
                .buttonStyle(.bordered)
            }
            
            HStack(spacing: 12) {
                Button("📦 Show Last 10") {
                    showLast10Snapshots()
                }
                .buttonStyle(.bordered)
                
                Button("🔄 Refresh") {
                    refreshAll()
                }
                .buttonStyle(.bordered)
                
                Button("🗑️ Clear") {
                    consoleOutput = ""
                }
                .buttonStyle(.bordered)
            }
            
            Toggle("Auto-refresh (5s)", isOn: $autoRefresh)
                .padding(.horizontal)
        }
        .padding()
        .background(Color(.systemGroupedBackground))
    }
    
    // MARK: - Debug Functions
    
    private func showStats() {
        guard let realm = try? Realm() else {
            consoleOutput = "❌ Cannot open Realm\n"
            return
        }
        
        let userName = UserDefaults.standard.string(forKey: "lastUserName") ?? "Unknown"
        let totalSnapshots = realm.objects(DataSnapshot.self).filter("userName == %@", userName).count
        let uploadedSnapshots = realm.objects(DataSnapshot.self).filter("userName == %@ AND uploaded == true", userName).count
        let pendingSnapshots = totalSnapshots - uploadedSnapshots
        
        let withGPS = realm.objects(DataSnapshot.self).filter("userName == %@ AND latitude != 0", userName).count
        let withoutGPS = totalSnapshots - withGPS
        
        let clusters = realm.objects(LocationCluster.self).filter("userId == %@", userName)
        let sessions = realm.objects(ClusterSession.self).filter("userId == %@", userName)
        
        var output = """
        ═══════════════════════════════════════
        📊 DATABASE STATISTICS
        ═══════════════════════════════════════
        User: \(userName)
        Time: \(Date().formatted())
        
        📦 SNAPSHOTS:
           Total: \(totalSnapshots)
           Uploaded: \(uploadedSnapshots)
           Pending: \(pendingSnapshots)
           
        📍 GPS DATA:
           With GPS: \(withGPS)
           Without GPS: \(withoutGPS)
           GPS Rate: \(totalSnapshots > 0 ? String(format: "%.1f%%", Double(withGPS)/Double(totalSnapshots)*100) : "0%")
        
        🗺️ CLUSTERS:
           Total Clusters: \(clusters.count)
           Total Sessions: \(sessions.count)
        
        """
        
        if clusters.count > 0 {
            output += "\n   CLUSTER DETAILS:\n"
            for cluster in clusters.sorted(byKeyPath: "totalDuration", ascending: false) {
                output += """
                   • ID: \(cluster.clusterId)
                     Duration: \(cluster.totalDuration) min
                     Visits: \(cluster.currentVisitCount)/7
                     Priority: \(cluster.priority?.description ?? "NULL")
                     Location: \(String(format: "%.6f,%.6f", cluster.centerLatitude, cluster.centerLongitude))
                
                """
            }
        }
        
        output += "═══════════════════════════════════════\n"
        
        consoleOutput = output
        print(output) // Also print to Xcode console
    }
    
    private func showClusters() {
        guard let realm = try? Realm() else {
            consoleOutput = "❌ Cannot open Realm\n"
            return
        }
        
        let userName = UserDefaults.standard.string(forKey: "lastUserName") ?? "Unknown"
        let sessions = realm.objects(ClusterSession.self)
            .filter("userId == %@", userName)
            .sorted(byKeyPath: "startTime", ascending: false)
        
        var output = """
        ═══════════════════════════════════════
        🗺️ CLUSTER SESSIONS (\(sessions.count) total)
        ═══════════════════════════════════════
        
        """
        
        if sessions.isEmpty {
            output += "No cluster sessions yet.\n"
        } else {
            for (index, session) in sessions.prefix(20).enumerated() {
                output += """
                \(index + 1). Cluster #\(session.clusterId)
                   Start: \(session.startTime.formatted())
                   Duration: \(session.duration) min
                   Total: \(session.totalDuration) min
                   Visit: \(session.visitCount)/7
                   Priority: \(session.priority?.description ?? "NULL")
                   Day: \(session.dayLabel)
                   Location: \(String(format: "%.6f,%.6f", session.centerLatitude, session.centerLongitude))
                
                """
            }
            
            if sessions.count > 20 {
                output += "... and \(sessions.count - 20) more sessions\n"
            }
        }
        
        output += "═══════════════════════════════════════\n"
        
        consoleOutput = output
        print(output)
    }
    
    private func showLast10Snapshots() {
        guard let realm = try? Realm() else {
            consoleOutput = "❌ Cannot open Realm\n"
            return
        }
        
        let userName = UserDefaults.standard.string(forKey: "lastUserName") ?? "Unknown"
        let snapshots = realm.objects(DataSnapshot.self)
            .filter("userName == %@", userName)
            .sorted(byKeyPath: "timestamp", ascending: false)
        
        var output = """
        ═══════════════════════════════════════
        📦 LAST 10 SNAPSHOTS
        ═══════════════════════════════════════
        
        """
        
        if snapshots.isEmpty {
            output += "No snapshots yet.\n"
        } else {
            for (index, snapshot) in snapshots.prefix(10).enumerated() {
                let gpsStatus = snapshot.latitude != 0 ? "📍" : "❌"
                output += """
                \(index + 1). #\(snapshot.id) [\(snapshot.uploaded ? "✅" : "⏳")]
                   Time: \(snapshot.timestamp.formatted())
                   Activity: \(snapshot.activity) (\(snapshot.activityConfidence)%)
                   GPS: \(gpsStatus) \(snapshot.latitude != 0 ? String(format: "%.6f,%.6f", snapshot.latitude, snapshot.longitude) : "No GPS")
                   Accel: X:\(String(format: "%.2f", snapshot.accelX)) Y:\(String(format: "%.2f", snapshot.accelY)) Z:\(String(format: "%.2f", snapshot.accelZ))
                   Magnitude: \(String(format: "%.2f", snapshot.magnitude))
                
                """
            }
        }
        
        output += "═══════════════════════════════════════\n"
        
        consoleOutput = output
        print(output)
    }
    
    private func exportAndShowCSV() {
        let userName = UserDefaults.standard.string(forKey: "lastUserName") ?? "Unknown"
        let urls = CSVExportService.shared.exportAllCSVs(userName: userName)
        
        var output = """
        ═══════════════════════════════════════
        📄 CSV EXPORT PREVIEW
        ═══════════════════════════════════════
        
        """
        
        if urls.isEmpty {
            output += "No CSV files generated (no data to export).\n"
        } else {
            for url in urls {
                let fileName = url.lastPathComponent
                output += "\n📁 \(fileName)\n"
                output += "─────────────────────────────────────\n"
                
                if let content = try? String(contentsOf: url, encoding: .utf8) {
                    let lines = content.split(separator: "\n")
                    
                    // Show header
                    if let header = lines.first {
                        output += "HEADER:\n\(header)\n\n"
                    }
                    
                    // Show first 5 data rows
                    output += "FIRST 5 ROWS:\n"
                    for (index, line) in lines.dropFirst().prefix(5).enumerated() {
                        output += "\(index + 1). \(line)\n"
                    }
                    
                    // Show stats
                    let rowCount = lines.count - 1 // Exclude header
                    let fileSize = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
                    output += """
                    
                    STATS:
                    • Rows: \(rowCount)
                    • Size: \(fileSize) bytes (\(String(format: "%.2f", Double(fileSize) / 1024.0)) KB)
                    • Location: \(url.path)
                    
                    """
                } else {
                    output += "❌ Could not read file contents\n"
                }
                
                output += "─────────────────────────────────────\n"
            }
        }
        
        output += "═══════════════════════════════════════\n"
        
        consoleOutput = output
        print(output)
    }
    
    private func refreshAll() {
        showStats()
    }
    
    private func startAutoRefresh() {
        Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { _ in
            if autoRefresh {
                showStats()
            }
        }
    }
}

struct DebugConsoleView_Previews: PreviewProvider {
    static var previews: some View {
        DebugConsoleView()
    }
}