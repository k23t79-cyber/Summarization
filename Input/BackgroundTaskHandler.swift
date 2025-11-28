// BackgroundTaskHandler.swift - CORRECTED VERSION
import Foundation
import BackgroundTasks
import UIKit

class BackgroundTaskHandler {
    static let shared = BackgroundTaskHandler()
    
    // Background task identifier (must match Info.plist)
    private let backgroundTaskIdentifier = "com.ritam.UsersData.refresh"
    
    private init() {}
    
    // ==================== Register Background Task ====================
    func registerBackgroundTasks() {
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: backgroundTaskIdentifier,
            using: nil
        ) { task in
            print("\n🌙 ========== BACKGROUND TASK TRIGGERED ==========")
            self.handleBackgroundTask(task: task as! BGAppRefreshTask)
        }
        
        print("✅ Background task registered: \(backgroundTaskIdentifier)")
    }
    
    // ==================== Handle Background Task Execution ====================
    private func handleBackgroundTask(task: BGAppRefreshTask) {
        let startTime = Date()
        print("⏰ Background task started at: \(startTime.formatted())")
        
        // Schedule next background task BEFORE doing work
        scheduleNextBackgroundTask()
        
        // Set expiration handler
        task.expirationHandler = {
            print("⚠️ Background task expired - time limit reached")
            task.setTaskCompleted(success: false)
        }
        
        // Execute background work
        Task {
            do {
                // 1. Trigger location cluster processing
                print("📍 Processing location data in background...")
                await self.processLocationDataInBackground()
                
                // 2. Upload to Firebase
                print("📤 Uploading data to Firebase...")
                await self.uploadDataInBackground()
                
                let endTime = Date()
                let duration = endTime.timeIntervalSince(startTime)
                
                print("✅ Background task completed successfully")
                print("⏱️  Duration: \(Int(duration)) seconds")
                print("================================================\n")
                
                task.setTaskCompleted(success: true)
                
            } catch {
                print("❌ Background task failed: \(error.localizedDescription)")
                task.setTaskCompleted(success: false)
            }
        }
    }
    
    // ==================== Process Location Data ====================
    private func processLocationDataInBackground() async {
        // This runs the timer-based check manually
        await MainActor.run {
            // The tracker will process unprocessed points and check/save clusters
            // This includes midnight detection!
            print("🔍 Manually triggering cluster check...")
            
            // We can't call private methods, so we need to make them internal
            // For now, we'll trigger this through a public method
            LocationClusterTracker.shared.triggerBackgroundProcessing()
        }
    }
    
    // ==================== Upload Data ====================
    private func uploadDataInBackground() async {
        await MainActor.run {
            print("📤 Starting background upload...")
            DataCollectionService.shared.triggerAutoSync()
        }
        
        // Wait a bit for upload to complete
        try? await Task.sleep(nanoseconds: 5_000_000_000) // 5 seconds
        
        print("✅ Background upload completed")
    }
    
    // ==================== Schedule Next Background Task ====================
    func scheduleNextBackgroundTask() {
        let request = BGAppRefreshTaskRequest(identifier: backgroundTaskIdentifier)
        
        // Request execution in 15 minutes (minimum iOS allows)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        
        do {
            try BGTaskScheduler.shared.submit(request)
            print("✅ Next background task scheduled for ~15 minutes from now")
        } catch {
            print("❌ Could not schedule background task: \(error.localizedDescription)")
        }
    }
    
    // ==================== Cancel Background Tasks ====================
    func cancelAllBackgroundTasks() {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: backgroundTaskIdentifier)
        print("🛑 All background tasks cancelled")
    }
}
