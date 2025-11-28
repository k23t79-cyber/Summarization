//// SyncService.swift - NO AUTHENTICATION VERSION
//import Foundation
//import RealmSwift
//import Combine
//import SwiftUI
//import FirebaseStorage
//
//class SyncService: ObservableObject {
//    static let shared = SyncService()
//    
//    @Published var isSyncing = false
//    @Published var lastSyncDate: Date?
//    @Published var syncMessage: String = "Ready to sync"
//    @Published var pendingCount: Int = 0
//    @Published var uploadedCount: Int = 0
//    
//    private init() {
//        updatePendingCount()
//        print("✅ SyncService initialized (NO AUTH MODE)")
//    }
//    
//    // MARK: - 📤 Manual Sync (NO AUTH)
//    
//    func syncNow(userName: String, completion: ((Bool) -> Void)? = nil) {
//        guard !isSyncing else {
//            print("⚠️ Sync already in progress")
//            syncMessage = "Sync already in progress"
//            completion?(false)
//            return
//        }
//        
//        // Check pending count first
//        updatePendingCount()
//        
//        guard pendingCount > 0 else {
//            print("ℹ️ No pending data to sync")
//            syncMessage = "Nothing to sync"
//            completion?(true)
//            return
//        }
//        
//        isSyncing = true
//        syncMessage = "Uploading \(pendingCount) records..."
//        
//        print("\n🔄 ========== MANUAL SYNC STARTED ==========")
//        print("👤 User: \(userName)")
//        print("📊 Pending records: \(pendingCount)")
//        print("🔓 Auth: DISABLED - Direct upload to Firebase Storage")
//        
//        // Upload to Firebase
//        FirebaseUploadService.shared.uploadAllCSVTypes(userName: userName) { [weak self] result in
//            guard let self = self else { return }
//            
//            DispatchQueue.main.async {
//                self.isSyncing = false
//                
//                switch result {
//                case .success(let uploadResult):
//                    print("\n✅ ========== SYNC COMPLETED ==========")
//                    print("📁 Files uploaded: \(uploadResult.uploadedFiles.count)")
//                    for file in uploadResult.uploadedFiles {
//                        if file.contains("Behavioral") {
//                            print("   ✅ behavior/\(file)")
//                        } else if file.contains("LocationClusters") {
//                            print("   ✅ clusters/\(file)")
//                        } else if file.contains("Security") {
//                            print("   ✅ security/\(file)")
//                        }
//                    }
//                    print("📊 Records synced: \(uploadResult.uploadedIds.count)")
//                    print("=====================================\n")
//                    
//                    self.lastSyncDate = Date()
//                    self.syncMessage = "Synced \(uploadResult.uploadedFiles.count) files"
//                    
//                    // Mark as uploaded in Realm
//                    self.markRecordsAsUploaded(uploadResult.uploadedIds)
//                    
//                    // Update counts
//                    self.updatePendingCount()
//                    
//                    completion?(true)
//                    
//                case .failure(let error):
//                    print("\n❌ ========== SYNC FAILED ==========")
//                    print("Error: \(error.localizedDescription)")
//                    
//                    if error.localizedDescription.contains("permission") ||
//                       error.localizedDescription.contains("unauthorized") {
//                        self.syncMessage = "Permission error - check Firebase Storage Rules"
//                        print("\n🔒 STORAGE PERMISSION ERROR!")
//                        print("📋 Check Firebase Console → Storage → Rules")
//                        print("   Make sure this rule exists:")
//                        print("   match /ios/{userName}/{folder}/{fileName} {")
//                        print("     allow read, write: if true;")
//                        print("   }")
//                    } else if error.localizedDescription.contains("network") {
//                        self.syncMessage = "Network error - check connection"
//                        print("📡 Network error - check your internet connection")
//                    } else {
//                        self.syncMessage = "Sync failed: \(error.localizedDescription)"
//                    }
//                    print("=====================================\n")
//                    
//                    completion?(false)
//                }
//            }
//        }
//    }
//    
//    // MARK: - Mark Records as Uploaded
//    
//    private func markRecordsAsUploaded(_ uploadedIds: [Int]) {
//        guard let realm = try? Realm() else {
//            print("❌ Failed to open Realm for marking uploaded")
//            return
//        }
//        
//        do {
//            try realm.write {
//                for id in uploadedIds {
//                    if let snapshot = realm.object(ofType: DataSnapshot.self, forPrimaryKey: id) {
//                        snapshot.uploaded = true
//                    }
//                }
//            }
//            print("✅ Marked \(uploadedIds.count) records as uploaded in Realm")
//        } catch {
//            print("❌ Failed to mark records as uploaded: \(error)")
//        }
//    }
//    
//    // MARK: - Update Pending Count
//    
//    func updatePendingCount() {
//        guard let realm = try? Realm() else {
//            pendingCount = 0
//            uploadedCount = 0
//            return
//        }
//        
//        let pending = realm.objects(DataSnapshot.self).filter("uploaded == false").count
//        let uploaded = realm.objects(DataSnapshot.self).filter("uploaded == true").count
//        
//        DispatchQueue.main.async {
//            self.pendingCount = pending
//            self.uploadedCount = uploaded
//            
//            if pending == 0 {
//                self.syncMessage = "All data synced ✓"
//            } else {
//                self.syncMessage = "\(pending) records pending"
//            }
//        }
//    }
//    
//    // MARK: - Get Sync Stats
//    
//    func getSyncStats() -> (uploaded: Int, pending: Int, lastSync: Date?) {
//        guard let realm = try? Realm() else {
//            return (0, 0, nil)
//        }
//        
//        let uploaded = realm.objects(DataSnapshot.self).filter("uploaded == true").count
//        let pending = realm.objects(DataSnapshot.self).filter("uploaded == false").count
//        
//        return (uploaded, pending, lastSyncDate)
//    }
//    
//    // MARK: - Clear Uploaded Records (Optional)
//    // MARK: - Clear Old Uploaded Records (Keep Recent for Clustering)
//
//    func clearUploadedRecords() {
//        guard let realm = try? Realm() else {
//            print("❌ Failed to open Realm")
//            return
//        }
//        
//        // ✅ Only delete snapshots older than 24 hours AND already uploaded
//        let cutoffDate = Date().addingTimeInterval(-24 * 60 * 60) // 24 hours ago
//        
//        do {
//            try realm.write {
//                let oldUploadedRecords = realm.objects(DataSnapshot.self)
//                    .filter("uploaded == true AND timestamp < %@", cutoffDate)
//                
//                let count = oldUploadedRecords.count
//                if count > 0 {
//                    realm.delete(oldUploadedRecords)
//                    print("🗑️ Cleared \(count) old uploaded records (>24h)")
//                } else {
//                    print("ℹ️ No old records to delete (keeping recent data for clustering)")
//                }
//            }
//            updatePendingCount()
//        } catch {
//            print("❌ Failed to clear uploaded records: \(error)")
//        }
//    }
//    // MARK: - Test Firebase Connection
//    
//    func testFirebaseConnection(completion: @escaping (Bool, String) -> Void) {
//        print("\n🧪 Testing Firebase Storage connection (NO AUTH)...")
//        
//        let testRef = Storage.storage().reference().child("ios/test/behavior/connection_test.txt")
//        let testData = "Firebase Storage Test - \(Date())".data(using: .utf8)!
//        
//        testRef.putData(testData) { metadata, error in
//            if let error = error {
//                let message = "❌ Connection test failed: \(error.localizedDescription)"
//                print(message)
//                completion(false, message)
//            } else {
//                let message = "✅ Firebase Storage connected successfully!"
//                print(message)
//                completion(true, message)
//            }
//        }
//    }
//}
