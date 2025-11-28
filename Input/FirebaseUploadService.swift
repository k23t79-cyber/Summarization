// FirebaseUploadService.swift - CORRECTED VERSION
import Foundation
import FirebaseStorage
import RealmSwift
import Combine
import UIKit

class FirebaseUploadService {
    static let shared = FirebaseUploadService()
    
    private let storage = Storage.storage()
    
    // ✅ Prevent concurrent uploads
    private var isUploading = false
    private let uploadQueue = DispatchQueue(label: "com.usersdata.upload", qos: .userInitiated)
    
    struct UploadResult {
        let uploadedFiles: [String]
        let uploadedIds: [Int]
    }
    
    init() {
        print("✅ FirebaseUploadService initialized (NO AUTH)")
        
        // ✅ Verify Storage configuration
        let storageRef = storage.reference()
        print("📦 Storage bucket: \(storageRef.bucket)")
    }
    
    // MARK: - Upload All CSV Types
    
    func uploadAllCSVTypes(userName: String, completion: @escaping (Result<UploadResult, Error>) -> Void) {
        // ✅ Prevent concurrent uploads
        guard !isUploading else {
            print("⚠️ Upload already in progress - skipping")
            let error = NSError(domain: "FirebaseUpload", code: -2,
                              userInfo: [NSLocalizedDescriptionKey: "Upload already in progress"])
            completion(.failure(error))
            return
        }
        
        isUploading = true
        
        print("\n📤 ========== UPLOADING ALL CSV TYPES ==========")
        print("👤 User: \(userName)")
        print("⏰ Time: \(Date().formatted())")
        print("🔓 Auth: DISABLED (public upload)")
        
        // Check if we're in a background task
        let hasBackgroundTask = UIApplication.shared.backgroundTimeRemaining > 1
        print("🔋 Background task: \(hasBackgroundTask ? "Active ✅" : "Not active ⚠️")")
        
        var uploadedFiles: [String] = []
        var allUploadedIds: [Int] = []
        
        // ✅ Use CSVExportService to export all CSVs
        let exportedURLs = CSVExportService.shared.exportAllCSVs(userName: userName)
        
        guard !exportedURLs.isEmpty else {
            let error = NSError(domain: "FirebaseUpload", code: -1,
                              userInfo: [NSLocalizedDescriptionKey: "No CSV files to upload"])
            print("❌ No CSV files exported")
            isUploading = false  // ✅ Reset flag
            completion(.failure(error))
            return
        }
        
        print("✅ Exported \(exportedURLs.count) CSV file(s) locally")
        if exportedURLs.count < 3 {
            print("ℹ️ Note: Some CSV types may be empty (no qualified data)")
        }
        
        // Get all snapshot IDs for marking as uploaded
        let realmConfig = Realm.Configuration(
            schemaVersion: 9,
            deleteRealmIfMigrationNeeded: true
        )
        if let realm = try? Realm(configuration: realmConfig) {
            let snapshots = realm.objects(DataSnapshot.self)
                .filter("userName == %@ AND uploaded == false", userName)
            allUploadedIds = Array(snapshots.map { $0.id })
        }
        
        // Prepare upload tasks
        var csvFilesToUpload: [(fileURL: URL, storageRef: StorageReference)] = []
        
        for fileURL in exportedURLs {
            let fileName = fileURL.lastPathComponent
            
            // Determine CSV type from filename
            let csvType: String
            if fileName.contains("_Behavioral_") {
                csvType = "behavior"
            } else if fileName.contains("_LocationClusters_") {
                csvType = "clusters"
            } else if fileName.contains("_Security_") {
                csvType = "security"
            } else {
                csvType = "other"
            }
            
            let storageRef = storage.reference().child("ios/\(userName)/\(csvType)/\(fileName)")
            csvFilesToUpload.append((fileURL, storageRef))
            print("📁 CSV saved: \(fileName)")
        }
        
        // Upload all CSVs
        let dispatchGroup = DispatchGroup()
        var uploadErrors: [Error] = []
        
        for (fileURL, storageRef) in csvFilesToUpload {
            dispatchGroup.enter()
            
            let fileName = fileURL.lastPathComponent
            print("\n📤 Starting upload: \(storageRef.fullPath)...")
            
            uploadCSV(
                fileURL: fileURL,
                storageRef: storageRef,
                fileName: fileName
            ) { result in
                switch result {
                case .success(let uploadedFileName):
                    uploadedFiles.append(uploadedFileName)
                case .failure(let error):
                    uploadErrors.append(error)
                }
                dispatchGroup.leave()
            }
        }
        
        dispatchGroup.notify(queue: .main) {
            // ✅ Reset upload flag
            self.isUploading = false
            
            if uploadErrors.isEmpty {
                print("\n✅ ========== CSV UPLOAD COMPLETED ==========")
                print("📁 Files uploaded: \(csvFilesToUpload.count)")
                for (_, ref) in csvFilesToUpload {
                    print("   ✅ \(ref.fullPath)")
                }
                if csvFilesToUpload.count < 3 {
                    print("   ℹ️ \(3 - csvFilesToUpload.count) CSV type(s) not uploaded (no data)")
                }
                print("============================================\n")
                
                let result = UploadResult(uploadedFiles: uploadedFiles, uploadedIds: allUploadedIds)
                completion(.success(result))
            } else {
                print("\n❌ Upload failed with errors:")
                uploadErrors.forEach { print("   - \($0.localizedDescription)") }
                completion(.failure(uploadErrors.first!))
            }
        }
    }
    
    // MARK: - Upload Single CSV
    
    private func uploadCSV(
        fileURL: URL,
        storageRef: StorageReference,
        fileName: String,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            let error = NSError(domain: "FirebaseUpload", code: -1,
                              userInfo: [NSLocalizedDescriptionKey: "File not found: \(fileName)"])
            completion(.failure(error))
            return
        }
        
        // ✅ CRITICAL FIX: Delete any existing file first to avoid "upload already finalized" error
        storageRef.delete { error in
            if let error = error {
                // File doesn't exist or other error - that's OK, proceed with upload
                print("🗑️ No existing file to delete (this is normal): \(error.localizedDescription)")
            } else {
                print("🗑️ Deleted existing file before upload")
            }
            
            // Proceed with upload
            self.performUpload(fileURL: fileURL, storageRef: storageRef, fileName: fileName, completion: completion)
        }
    }
    
    // ✅ SEPARATED upload logic
    private func performUpload(
        fileURL: URL,
        storageRef: StorageReference,
        fileName: String,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        do {
            let fileSize = try FileManager.default.attributesOfItem(atPath: fileURL.path)[.size] as? Int ?? 0
            print("☁️ Uploading → \(storageRef.fullPath)")
            print("📦 Size: \(fileSize) bytes (\(String(format: "%.2f", Double(fileSize) / 1024.0)) KB)")
        } catch {
            print("⚠️ Could not get file size: \(error.localizedDescription)")
        }
        
        let metadata = StorageMetadata()
        metadata.contentType = "text/csv"
        metadata.cacheControl = "no-cache, no-store, must-revalidate"  // ✅ Prevent caching issues
        
        let uploadTask = storageRef.putFile(from: fileURL, metadata: metadata)
        
        // Observe upload progress
        uploadTask.observe(.progress) { snapshot in
            guard let progress = snapshot.progress else { return }
            let percentComplete = Double(progress.completedUnitCount) / Double(progress.totalUnitCount) * 100
            let completed = progress.completedUnitCount
            let total = progress.totalUnitCount
            
            // Log progress every 25%
            if Int(percentComplete) % 25 == 0 || percentComplete > 99 {
                print("📊 \(fileName.split(separator: "_").first ?? "file"): \(Int(percentComplete))% (\(completed)/\(total) bytes)")
            }
        }
        
        // Observe success
        uploadTask.observe(.success) { snapshot in
            print("✅ Upload SUCCESS observer triggered for \(fileName.split(separator: "_").first ?? "file")")
            
            let path = snapshot.reference.fullPath
            print("✅ Upload completed: \(path)")
            
            // Get actual uploaded size
            if let uploadedSize = snapshot.metadata?.size {
                print("📊 Uploaded \(uploadedSize) bytes")
            }
            
            // Get CSV type from filename
            let csvType: String
            if fileName.contains("_Behavioral_") {
                csvType = "Behavioral"
            } else if fileName.contains("_LocationClusters_") {
                csvType = "LocationClusters"
            } else if fileName.contains("_Security_") {
                csvType = "Security"
            } else {
                csvType = "Unknown"
            }
            
            print("✅ \(csvType) CSV uploaded successfully!")
            
            // Clean up local file
            try? FileManager.default.removeItem(at: fileURL)
            
            completion(.success(fileName))
        }
        
        // Observe failure
        uploadTask.observe(.failure) { snapshot in
            if let error = snapshot.error {
                print("❌ Upload FAILED for \(fileName)")
                print("   Error: \(error.localizedDescription)")
                
                if let storageError = error as NSError? {
                    print("   Code: \(storageError.code)")
                    print("   Domain: \(storageError.domain)")
                    print("   UserInfo: \(storageError.userInfo)")
                    
                    // ✅ Check for "upload already finalized" error
                    if let errorData = storageError.userInfo["data"] as? Data,
                       let errorString = String(data: errorData, encoding: .utf8),
                       errorString.contains("already") && errorString.contains("finalized") {
                        print("   💡 DETECTED: Upload session conflict")
                        print("   💡 This happens when the same file is uploaded multiple times")
                        print("   💡 Solution: Wait 5 minutes before trying again, or use unique filenames")
                    }
                    
                    // Provide helpful error messages
                    switch storageError.code {
                    case StorageErrorCode.unauthorized.rawValue:
                        print("   ⚠️ Authorization error - check Firebase Storage rules")
                    case StorageErrorCode.cancelled.rawValue:
                        print("   ⚠️ Upload was cancelled")
                    case StorageErrorCode.unknown.rawValue:
                        print("   ⚠️ Unknown error - check network connection")
                        print("   💡 Possible causes:")
                        print("      - Wrong storage bucket configuration")
                        print("      - CORS issues")
                        print("      - Backend temporarily unavailable")
                        print("      - Upload session conflict (try again in 5 minutes)")
                    case StorageErrorCode.quotaExceeded.rawValue:
                        print("   ⚠️ Storage quota exceeded")
                    case StorageErrorCode.invalidArgument.rawValue:
                        print("   ⚠️ Invalid argument - check file path/name")
                    default:
                        print("   ⚠️ Error code \(storageError.code)")
                    }
                    
                    // Check for specific 400 errors
                    if let underlyingError = storageError.userInfo[NSUnderlyingErrorKey] as? NSError {
                        print("   🔍 Underlying error:")
                        print("      Code: \(underlyingError.code)")
                        print("      Domain: \(underlyingError.domain)")
                        print("      Description: \(underlyingError.localizedDescription)")
                    }
                }
                
                completion(.failure(error))
            }
        }
    }
}

// MARK: - Date Formatter Extension

extension DateFormatter {
    static let filenameFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        return formatter
    }()
    
}
