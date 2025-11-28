//
//  UsersDataApp.swift
//  UsersData
//
//  Updated for new hierarchy: Domain → Topic → Subject
//

import SwiftUI
import FirebaseCore
import Kuzu

@main
struct UsersDataApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var dataService = DataCollectionService.shared
    
    @AppStorage("isUserLoggedIn") private var isUserLoggedIn = false
    
    init() {
        _ = FileLogger.shared
        FirebaseApp.configure()
        print("✅ Firebase configured")
        
        BackgroundTaskHandler.shared.registerBackgroundTasks()
        DataCollectionService.shared.registerBackgroundTask()
        print("✅ Background tasks registered")
    }
    
    var body: some Scene {
        WindowGroup {
            NavigationStack {
                if isUserLoggedIn {
                    ChatView()
                        .environmentObject(dataService)
                } else {
                    WelcomeView()
                        .environmentObject(dataService)
                }
            }
        }
        .onChange(of: scenePhase) { oldPhase, newPhase in
            handleScenePhaseChange(newPhase)
        }
    }
    
    private func handleScenePhaseChange(_ newPhase: ScenePhase) {
        switch newPhase {
        case .active:
            print("🟢 App became active")
            
            if KuzuDatabaseManager.shared.isReady {
                let stats = getDatabaseStats()
                if stats.queries > 0 {
                    print("\n📊 Database Status:")
                    print("   - Domains: \(stats.domains)")
                    print("   - Topics: \(stats.topics)")
                    print("   - Subjects: \(stats.subjects)")  // ✅ CHANGED
                    print("   - Queries: \(stats.queries)")
                }
            }
            
        case .background:
            print("🌙 App moved to background")
            
            if dataService.isCollecting {
                BackgroundTaskHandler.shared.scheduleNextBackgroundTask()
                dataService.scheduleNextBackgroundTask()
                print("📅 Background tasks scheduled")
            }
            
        case .inactive:
            print("⏸️ App became inactive")
            
        @unknown default:
            break
        }
    }
    
    // ✅ UPDATED: Changed "concepts" to "subjects"
    private func getDatabaseStats() -> (domains: Int, topics: Int, subjects: Int, queries: Int) {
        guard let conn = KuzuDatabaseManager.shared.connection else {
            return (0, 0, 0, 0)
        }
        
        do {
            let domainResult = try conn.query("MATCH (d:Domain) RETURN count(d)")
            let domains = try domainResult.hasNext() ?
                ((try? domainResult.getNext()?.getValue(0) as? Int64).map { Int($0) } ?? 0) : 0
            
            let topicResult = try conn.query("MATCH (t:Topic) RETURN count(t)")
            let topics = try topicResult.hasNext() ?
                ((try? topicResult.getNext()?.getValue(0) as? Int64).map { Int($0) } ?? 0) : 0
            
            // ✅ CHANGED: Query for Subject instead of Concept
            let subjectResult = try conn.query("MATCH (s:Subject) RETURN count(s)")
            let subjects = try subjectResult.hasNext() ?
                ((try? subjectResult.getNext()?.getValue(0) as? Int64).map { Int($0) } ?? 0) : 0
            
            let queryResult = try conn.query("MATCH (q:Query) RETURN count(q)")
            let queries = try queryResult.hasNext() ?
                ((try? queryResult.getNext()?.getValue(0) as? Int64).map { Int($0) } ?? 0) : 0
            
            return (domains, topics, subjects, queries)
        } catch {
            print("❌ Error getting database stats: \(error)")
            return (0, 0, 0, 0)
        }
    }
}

// MARK: - App Delegate

class AppDelegate: NSObject, UIApplicationDelegate {
    
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        
        print("\n" + String(repeating: "=", count: 60))
        print("🚀 APP LAUNCH")
        print(String(repeating: "=", count: 60) + "\n")
        
        // ✅ FORCE DELETE - KEEP ACTIVE DURING SCHEMA MIGRATION
        forceDeleteDatabase()
        
        print("📊 Initializing Kuzu database...")
        KuzuDatabaseManager.shared.initialize()
        
        let maxWaitTime = 3.0
        let startTime = Date()
        
        while !KuzuDatabaseManager.shared.isReady {
            if Date().timeIntervalSince(startTime) > maxWaitTime {
                print("⚠️ Kuzu initialization timeout")
                return true
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
        
        print("✅ Kuzu database ready\n")
        
        if let dbPath = getDatabasePath() {
            print("📁 Database location:")
            print("   \(dbPath)\n")
        }
        
        print(String(repeating: "=", count: 60))
        print("✅ APP READY")
        print(String(repeating: "=", count: 60) + "\n")
        
        return true
    }
    
    private func verifySchema() {
        guard let conn = KuzuDatabaseManager.shared.connection else {
            print("❌ No connection to verify schema")
            return
        }
        
        print("\n🔍 VERIFYING SCHEMA:")
        
        do {
            // Check if Subject table exists (not Concept)
            let subjectCheck = try conn.query("MATCH (s:Subject) RETURN count(s)")
            print("   ✅ Subject table exists")
            
            // Check if Concept table exists (should NOT exist)
            do {
                let conceptCheck = try conn.query("MATCH (c:Concept) RETURN count(c)")
                print("   ⚠️ WARNING: Old Concept table still exists!")
            } catch {
                print("   ✅ Concept table does not exist (correct)")
            }
            
            // Check relationship
            let relCheck = try conn.query("MATCH ()-[r:SUBJECT_RELATES_TO]->() RETURN count(r)")
            print("   ✅ SUBJECT_RELATES_TO relationship exists")
            
        } catch {
            print("   ❌ Schema verification error: \(error)")
        }
    }
    
    // MARK: - Force Delete Database
    
    private func forceDeleteDatabase() {
        print("🔥 FORCE DELETE: Attempting to delete database...")
        
        guard let documentsPath = FileManager.default.urls(
            for: .documentDirectory,
            in: .userDomainMask
        ).first else {
            print("❌ Could not find documents directory")
            return
        }
        
        let dbPath = documentsPath.appendingPathComponent("usersdata_db")
        
        do {
            // Delete the entire directory recursively
            if FileManager.default.fileExists(atPath: dbPath.path) {
                try FileManager.default.removeItem(at: dbPath)
                print("✅ Database directory deleted successfully")
            } else {
                print("ℹ️ No existing database found")
            }
            
            // Also try to delete any .wal or .lock files
            let parentPath = documentsPath
            if let enumerator = FileManager.default.enumerator(at: parentPath, includingPropertiesForKeys: nil) {
                for case let fileURL as URL in enumerator {
                    if fileURL.lastPathComponent.hasPrefix("usersdata_db") {
                        try? FileManager.default.removeItem(at: fileURL)
                        print("✅ Deleted leftover file: \(fileURL.lastPathComponent)")
                    }
                }
            }
            
            // Wait longer to ensure file system updates
            Thread.sleep(forTimeInterval: 1.0)
            
            print("✅ Database cleanup complete")
            
        } catch {
            print("❌ Error deleting database: \(error)")
        }
    }
    
    private func getDatabasePath() -> String? {
        guard let documentsPath = FileManager.default.urls(
            for: .documentDirectory,
            in: .userDomainMask
        ).first else {
            return nil
        }
        
        return documentsPath.appendingPathComponent("usersdata_db").path
    }
}
