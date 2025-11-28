//
//  DataCollectionService.swift
//  UsersData
//
//  Final Full Version — Foreground + Background Sync (2min testing)
//  ✅ FIXED: Now uses Int ID for DataSnapshot
//

import Foundation
import CoreLocation
import RealmSwift
import Combine
import Network
import BackgroundTasks
import UIKit

class DataCollectionService: ObservableObject {
    static let shared = DataCollectionService()
    
    // MARK: - Published
    @Published var isCollecting = false
    @Published var snapshotCount = 0
    @Published var currentActivity: ActivityType = .calibrating
    @Published var activityConfidence: Int = 0
    @Published var calibrationProgress: Int = 0
    @Published var clusterCount = 0
    
    // MARK: - Managers
    private let locationManager = LocationManager.shared
    private let sensorManager = SensorManager.shared
    private let networkMonitor = NetworkMonitor.shared
    private let clusterTracker = LocationClusterTracker.shared
    private let activityRecognizer = ActivityRecognizer()
    
    private var realmConfig: Realm.Configuration
    private var networkSubscription: AnyCancellable?
    private var clusterSubscription: AnyCancellable?
    
    // MARK: - Timers
    private var collectionTimer: Timer?
    private var syncTimer: Timer?
    private var periodicGPSTimer: Timer?
    private var foregroundSyncTimer: Timer?
    
    // MARK: - GPS / Sync
    private let gpsTimeoutDuration: TimeInterval = 15.0
    private let syncInterval: TimeInterval = 4 * 60 * 60
    private let backgroundTaskIdentifier = "com.ritam.UsersData.upload"
    private var lastSyncTime: Date?
    
    // MARK: - GPS states
    private var gpsState: GPSRequestState = .idle
    private enum GPSRequestState: Equatable {
        case idle
        case requesting(startTime: Date)
        case received
        case timeout
    }
    
    private var initialLocationForSample1: (location: String?, accuracy: Int?)? = nil
    private var initialLocationReceived = false
    private var sample1Created = false
    private var waitingForGPS = false
    private var currentPeriodicInterval: TimeInterval = 0
    private var lastProcessedActivity: ActivityType?
    
    // MARK: - Pending GPS (✅ FIXED: Now uses Int for snapshotId)
    private struct PendingGPSData {
        let snapshotId: Int  // ✅ Changed from String to Int
        let timestamp: Date
        let userName: String
        let deviceModel: String
        let accelX: Double
        let accelY: Double
        let accelZ: Double
        let magnitude: Double
        let activity: String
        let confidence: Int
        let touchCount: Int
        let direction: String
        let touchPositionX: Double
        let touchPositionY: Double
        let touchArea: Double
        let zoomAction: String
        let typingSpeed: Double
        let network: String
    }
    private var pendingGPSData: PendingGPSData?
    
    // MARK: - Init
    private init() {
        realmConfig = Realm.Configuration(schemaVersion: 9, deleteRealmIfMigrationNeeded: true)
        setupRealm()
        setupNetworkObserver()
        setupClusterObserver()
    }
    
    // MARK: - Setup Realm
    private func setupRealm() {
        do {
            let realm = try Realm(configuration: realmConfig)
            print("✅ Realm initialized")
            print("   Path: \(realm.configuration.fileURL?.path ?? "Unknown")")
        } catch {
            print("❌ Realm initialization error: \(error)")
        }
    }
    
    // MARK: - Observers
    private func setupNetworkObserver() {
        networkSubscription = networkMonitor.networkStatusChanged
            .sink { [weak self] connected in
                guard let self = self else { return }
                if connected {
                    print("🚀 Network returned - Triggering immediate sync")
                    self.syncPendingDataImmediately()
                } else {
                    print("📦 Network lost - accumulating locally")
                }
            }
    }
    
    private func setupClusterObserver() {
        clusterSubscription = clusterTracker.$clusterCount
            .sink { [weak self] count in
                DispatchQueue.main.async { self?.clusterCount = count }
            }
    }
    
    
    
    
    func scheduleNextBackgroundTask() {
        let req = BGProcessingTaskRequest(identifier: backgroundTaskIdentifier)
        req.requiresNetworkConnectivity = true
        req.requiresExternalPower = false
        req.earliestBeginDate = Date(timeIntervalSinceNow: syncInterval)
        do {
            try BGTaskScheduler.shared.submit(req)
            print("✅ Background sync scheduled for \(Int(syncInterval/60)) min")
        } catch {
            print("❌ Failed to schedule background task: \(error.localizedDescription)")
        }
    }
    
    // ⭐ ADD THIS - Register method (called from UsersDataApp)
    func registerBackgroundTask() {
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: backgroundTaskIdentifier,
            using: nil
        ) { task in
            print("\n📤 ========== BACKGROUND UPLOAD TASK ==========")
            self.handleBackgroundUpload(task: task as! BGProcessingTask)
        }
        print("✅ Background upload task registered: \(backgroundTaskIdentifier)")
    }
    
    // ⭐ ADD THIS - Handle background upload
    private func handleBackgroundUpload(task: BGProcessingTask) {
        let startTime = Date()
        
        // Schedule next task before doing work
        scheduleNextBackgroundTask()
        
        // Set expiration handler
        task.expirationHandler = {
            print("⚠️ Upload task expired")
            task.setTaskCompleted(success: false)
        }
        
        // Perform upload
        Task {
            print("📤 Starting background upload...")
            self.triggerAutoSync()
            
            // Wait for upload to complete
            try? await Task.sleep(nanoseconds: 5_000_000_000) // 5 seconds
            
            let duration = Date().timeIntervalSince(startTime)
            print("✅ Background upload completed in \(Int(duration))s")
            print("==========================================\n")
            
            task.setTaskCompleted(success: true)
        }
    }
    
    // MARK: - 📜 Logging Helper
    private func logToFile(_ message: String) {
        let timestamp = DateFormatter.localizedString(from: Date(), dateStyle: .short, timeStyle: .medium)
        let logMessage = "\(timestamp): \(message)\n"
        
        guard let docsURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let logFileURL = docsURL.appendingPathComponent("app_debug.log")
        
        if let handle = try? FileHandle(forWritingTo: logFileURL) {
            handle.seekToEndOfFile()
            if let data = logMessage.data(using: .utf8) {
                handle.write(data)
            }
            handle.closeFile()
        } else {
            try? logMessage.write(to: logFileURL, atomically: true, encoding: .utf8)
        }
    }
    
    // MARK: - Start / Stop Collection
    func startContinuousCollection() {
        guard !isCollecting else {
            print("⚠️ Already collecting")
            return
        }
        print("\n🚀 ======= DATA COLLECTION STARTED =======")
        print("⏰ Started at: \(Date().formatted())")
        print("🌐 Network: \(networkMonitor.isConnected ? "ONLINE" : "OFFLINE")")
        print("📦 Sync every \(Int(syncInterval/60)) min (foreground + background)")
        print("=========================================\n")
        
        isCollecting = true
        lastSyncTime = Date()
        gpsState = .idle
        sample1Created = false
        
        // Start managers
        clusterTracker.startTracking()
        sensorManager.startTracking()
        networkMonitor.startMonitoring()
        
        // Request location permission
        locationManager.requestPermissionAndWait { [weak self] in
            guard let self = self else { return }
            if self.locationManager.hasPermission {
                self.requestInitialGPSForSample1()
            } else {
                print("⚠️ No GPS permission")
            }
        }
        
        collectionTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.collectSnapshot()
        }
        RunLoop.main.add(collectionTimer!, forMode: .common)
        
        foregroundSyncTimer = Timer.scheduledTimer(withTimeInterval: syncInterval, repeats: true) { [weak self] _ in
            self?.triggerAutoSync()
        }
        RunLoop.main.add(foregroundSyncTimer!, forMode: .common)
        
        scheduleNextBackgroundTask()
        print("✅ Timers active (snapshots + sync \(Int(syncInterval/60)) min)")
    }
    
    func stopCollection() {
        guard isCollecting else { return }
        print("🛑 Stopping collection…")
        isCollecting = false
        
        [collectionTimer, foregroundSyncTimer, periodicGPSTimer, syncTimer].forEach { $0?.invalidate() }
        collectionTimer = nil
        foregroundSyncTimer = nil
        periodicGPSTimer = nil
        syncTimer = nil
        
        clusterTracker.stopTracking()
        locationManager.stopTracking()
        sensorManager.stopTracking()
        networkMonitor.stopMonitoring()
        
        if networkMonitor.isNetworkAvailable() {
            triggerAutoSync()
        }
        print("✅ Collection stopped")
    }
    
    // MARK: - Initial GPS
    private func requestInitialGPSForSample1() {
        guard gpsState == .idle else { return }
        gpsState = .requesting(startTime: Date())
        print("📍 Requesting initial GPS…")
        
        locationManager.requestGPSOnce { [weak self] location, accuracy in
            guard let self = self else { return }
            self.gpsState = .received
            self.initialLocationReceived = true
            self.initialLocationForSample1 = (location, accuracy)
            if let l = location, let a = accuracy {
                print("✅ Initial GPS \(l) ±\(a)m")
            } else {
                print("⚠️ Initial GPS failed")
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.gpsState = .idle }
        }
        
        DispatchQueue.main.asyncAfter(deadline: .now() + gpsTimeoutDuration) { [weak self] in
            guard let self = self else { return }
            if case .requesting(let start) = self.gpsState,
               Date().timeIntervalSince(start) > self.gpsTimeoutDuration {
                self.gpsState = .timeout
                print("⏱️ GPS request timeout")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.gpsState = .idle }
            }
        }
    }
    
    // MARK: - Snapshot Loop
    @objc private func collectSnapshot() {
        guard isCollecting else { return }
        guard let realm = try? Realm(configuration: realmConfig) else { return }
        
        // ✅ FIXED: Create snapshot with auto-incrementing Int ID
        let snapshot = DataSnapshot()
        snapshot.id = DataSnapshot.getNextId(realm: realm)
        snapshot.timestamp = Date()
        snapshot.userName = UserDefaults.standard.string(forKey: "lastUserName") ?? "Unknown"
        snapshot.deviceModel = UIDevice.current.model
        
        let accel = sensorManager.getAccelerometerForSnapshot()
        snapshot.accelX = accel.x
        snapshot.accelY = accel.y
        snapshot.accelZ = accel.z
        snapshot.updateGyroscopeString()
        
        let accelSample = AccelSample(
            timestamp: Int64(Date().timeIntervalSince1970 * 1000),
            x: Float(accel.x), y: Float(accel.y), z: Float(accel.z))
        let activityResult = activityRecognizer.processSample(accelSample)
        snapshot.activity = activityResult.activity.rawValue
        snapshot.activityConfidence = activityResult.confidence
        currentActivity = activityResult.activity
        activityConfidence = activityResult.confidence
        
        if activityResult.activityChanged &&
            activityResult.activity != .calibrating &&
            activityResult.activity != .ready &&
            lastProcessedActivity != activityResult.activity {
            
            lastProcessedActivity = activityResult.activity
            stopPeriodicGPS()
            preparePendingGPS(snapshot: snapshot, actResult: activityResult)
            requestGPSForActivityChange(realm: realm)
            startPeriodicGPS(for: activityResult.activity)
            return
        }
        processAndSaveSample(snapshot: snapshot, activityResult: activityResult, realm: realm)
    }
    
    private func preparePendingGPS(snapshot: DataSnapshot, actResult: ActivityResult) {
        let touch = TouchTracker.shared.getCurrentSecondData()
        let typingSpeed = Double(TypingTracker.shared.currentSpeed)
        let netType = networkMonitor.connectionType.map(getNetworkTypeString) ?? "No Connection"
        pendingGPSData = PendingGPSData(
            snapshotId: snapshot.id,  // ✅ Now correctly Int
            timestamp: snapshot.timestamp,
            userName: snapshot.userName,
            deviceModel: snapshot.deviceModel,
            accelX: snapshot.accelX, accelY: snapshot.accelY, accelZ: snapshot.accelZ,
            magnitude: snapshot.magnitude,
            activity: actResult.activity.rawValue,
            confidence: actResult.confidence,
            touchCount: touch.count,
            direction: touch.direction,
            touchPositionX: Double(touch.position.x),
            touchPositionY: Double(touch.position.y),
            touchArea: touch.area,
            zoomAction: touch.zoom.isEmpty ? "None" : touch.zoom,
            typingSpeed: typingSpeed,
            network: netType
        )
        waitingForGPS = true
    }
    
    // MARK: - GPS for Activity Change
    private func requestGPSForActivityChange(realm: Realm) {
        guard gpsState == .idle else {
            print("⚠️ GPS request already active")
            return
        }
        gpsState = .requesting(startTime: Date())
        print("📍 Requesting GPS for activity change…")
        
        locationManager.requestGPSOnce { [weak self] location, accuracy in
            guard let self = self, let pending = self.pendingGPSData else { return }
            self.gpsState = .received
            self.waitingForGPS = false
            self.pendingGPSData = nil
            
            let gpsSnapshot = DataSnapshot()
            gpsSnapshot.id = pending.snapshotId  // ✅ Now correctly Int
            gpsSnapshot.timestamp = pending.timestamp
            gpsSnapshot.userName = pending.userName
            gpsSnapshot.deviceModel = pending.deviceModel
            gpsSnapshot.accelX = pending.accelX
            gpsSnapshot.accelY = pending.accelY
            gpsSnapshot.accelZ = pending.accelZ
            gpsSnapshot.magnitude = pending.magnitude
            gpsSnapshot.activity = pending.activity
            gpsSnapshot.activityConfidence = pending.confidence
            gpsSnapshot.touchCount = pending.touchCount
            gpsSnapshot.direction = pending.direction
            gpsSnapshot.touchPositionX = pending.touchPositionX
            gpsSnapshot.touchPositionY = pending.touchPositionY
            gpsSnapshot.touchArea = pending.touchArea
            gpsSnapshot.zoomAction = pending.zoomAction
            gpsSnapshot.typingSpeed = pending.typingSpeed
            gpsSnapshot.network = pending.network
            gpsSnapshot.uploaded = false
            
            if let loc = location, let acc = accuracy {
                let coords = loc.split(separator: ",")
                if coords.count == 2 {
                    gpsSnapshot.latitude = Double(coords[0]) ?? 0
                    gpsSnapshot.longitude = Double(coords[1]) ?? 0
                    gpsSnapshot.accuracy = Double(acc)
                    gpsSnapshot.updateLocationString()
                }
            }
            do {
                try realm.write { realm.add(gpsSnapshot, update: .modified) }
                print("💾 GPS snapshot saved #\(gpsSnapshot.id) (\(gpsSnapshot.activity))")
            } catch {
                print("❌ Realm write error: \(error.localizedDescription)")
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.gpsState = .idle }
        }
        
        DispatchQueue.main.asyncAfter(deadline: .now() + gpsTimeoutDuration) { [weak self] in
            guard let self = self else { return }
            if case .requesting(let start) = self.gpsState,
               Date().timeIntervalSince(start) > self.gpsTimeoutDuration {
                self.gpsState = .timeout
                print("⏱️ GPS timeout (activity change)")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.gpsState = .idle }
            }
        }
    }
    
    // MARK: - Periodic GPS
    private func startPeriodicGPS(for activity: ActivityType) {
        stopPeriodicGPS()
        guard activity != .calibrating && activity != .ready else { return }
        let interval = getIntervalForActivity(activity)
        currentPeriodicInterval = interval
        print("⏰ Periodic GPS every \(Int(interval/60)) min for \(activity.rawValue)")
        
        periodicGPSTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.requestPeriodicGPS()
        }
        RunLoop.main.add(periodicGPSTimer!, forMode: .common)
    }
    
    private func stopPeriodicGPS() {
        periodicGPSTimer?.invalidate()
        periodicGPSTimer = nil
        currentPeriodicInterval = 0
        print("🛑 Periodic GPS stopped")
    }
    
    private func getIntervalForActivity(_ activity: ActivityType) -> TimeInterval {
        switch activity {
        case .still: return 600
        case .walking, .running, .inVehicle, .active: return 300
        default: return 600
        }
    }
    
    private func requestPeriodicGPS() {
        guard gpsState == .idle else {
            print("⚠️ GPS busy, skipping periodic request")
            return
        }
        gpsState = .requesting(startTime: Date())
        print("📍 Periodic GPS request…")
        
        guard let realm = try? Realm(configuration: realmConfig) else {
            gpsState = .idle
            return
        }
        
        // ✅ FIXED: Create snapshot with auto-incrementing Int ID
        let snapshot = DataSnapshot()
        snapshot.id = DataSnapshot.getNextId(realm: realm)
        snapshot.timestamp = Date()
        snapshot.userName = UserDefaults.standard.string(forKey: "lastUserName") ?? "Unknown"
        snapshot.deviceModel = UIDevice.current.model
        let accel = sensorManager.getAccelerometerForSnapshot()
        snapshot.accelX = accel.x; snapshot.accelY = accel.y; snapshot.accelZ = accel.z
        snapshot.updateGyroscopeString()
        snapshot.activity = currentActivity.rawValue
        snapshot.activityConfidence = activityConfidence
        
        locationManager.requestGPSOnce { [weak self] location, accuracy in
            guard let self = self else { return }
            self.gpsState = .received
            if let loc = location, let acc = accuracy {
                let coords = loc.split(separator: ",")
                if coords.count == 2 {
                    snapshot.latitude = Double(coords[0]) ?? 0
                    snapshot.longitude = Double(coords[1]) ?? 0
                    snapshot.accuracy = Double(acc)
                    snapshot.updateLocationString()
                }
            }
            let touch = TouchTracker.shared.getCurrentSecondData()
            snapshot.touchCount = touch.count
            snapshot.direction = touch.direction
            snapshot.touchPositionX = Double(touch.position.x)
            snapshot.touchPositionY = Double(touch.position.y)
            snapshot.touchArea = touch.area
            snapshot.updateTouchPositionString()
            snapshot.zoomAction = touch.zoom.isEmpty ? "None" : touch.zoom
            snapshot.typingSpeed = Double(TypingTracker.shared.currentSpeed)
            snapshot.network = networkMonitor.connectionType.map(getNetworkTypeString) ?? "No Connection"
            snapshot.uploaded = false
            do { try realm.write { realm.add(snapshot) } } catch {
                print("❌ Realm write error: \(error.localizedDescription)")
            }
            TouchTracker.shared.resetForNextSecond()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.gpsState = .idle }
        }
        
        DispatchQueue.main.asyncAfter(deadline: .now() + gpsTimeoutDuration) { [weak self] in
            guard let self = self else { return }
            if case .requesting(let s) = self.gpsState,
               Date().timeIntervalSince(s) > self.gpsTimeoutDuration {
                self.gpsState = .timeout
                print("⏱️ GPS timeout (periodic)")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.gpsState = .idle }
            }
        }
    }
    
    // MARK: - Process & Save
    private func processAndSaveSample(snapshot: DataSnapshot, activityResult: ActivityResult, realm: Realm) {
        let sampleNumber = activityResult.sampleCount
        if sampleNumber == 1 {
            sample1Created = true
            if let loc = initialLocationForSample1?.location, let acc = initialLocationForSample1?.accuracy {
                let coords = loc.split(separator: ",")
                if coords.count == 2 {
                    snapshot.latitude = Double(coords[0]) ?? 0
                    snapshot.longitude = Double(coords[1]) ?? 0
                    snapshot.accuracy = Double(acc)
                    snapshot.updateLocationString()
                }
            }
        } else if (2...10).contains(sampleNumber),
                  let loc = initialLocationForSample1?.location, let acc = initialLocationForSample1?.accuracy {
            let coords = loc.split(separator: ",")
            if coords.count == 2 {
                snapshot.latitude = Double(coords[0]) ?? 0
                snapshot.longitude = Double(coords[1]) ?? 0
                snapshot.accuracy = Double(acc)
                snapshot.updateLocationString()
            }
            if sampleNumber == 10 { initialLocationForSample1 = nil }
        }
        
        let touch = TouchTracker.shared.getCurrentSecondData()
        snapshot.touchCount = touch.count
        snapshot.direction = touch.direction
        snapshot.touchPositionX = Double(touch.position.x)
        snapshot.touchPositionY = Double(touch.position.y)
        snapshot.touchArea = touch.area
        snapshot.updateTouchPositionString()
        snapshot.zoomAction = touch.zoom.isEmpty ? "None" : touch.zoom
        snapshot.typingSpeed = Double(TypingTracker.shared.currentSpeed)
        snapshot.network = networkMonitor.connectionType.map(getNetworkTypeString) ?? "No Connection"
        snapshot.uploaded = false
        
        do {
            try realm.write { realm.add(snapshot) }
            if sampleNumber % 10 == 0 {
                print("💾 Snapshot #\(snapshot.id) activity=\(snapshot.activity) pending=\(realm.objects(DataSnapshot.self).filter("uploaded==false").count)")
            }
        } catch {
            print("❌ Realm write error: \(error.localizedDescription)")
        }
        TouchTracker.shared.resetForNextSecond()
    }
    
    // MARK: - 🔄 Sync (Foreground + Background)
    private func syncPendingDataImmediately() {
        print("\n🚀 IMMEDIATE SYNC TRIGGERED")
        guard let realm = try? Realm(configuration: realmConfig) else {
            print("❌ Realm unavailable")
            return
        }
        
        let pending = realm.objects(DataSnapshot.self).filter("uploaded == false").count
        if pending == 0 {
            print("✅ No pending data to sync\n")
            return
        }
        
        print("📦 \(pending) pending snapshot(s) — starting upload…")
        triggerAutoSync()
    }
    
    func triggerAutoSync() {
        guard networkMonitor.isNetworkAvailable() else {
            print("⚠️ Sync skipped — no network")
            logToFile("⚠️ Sync skipped (offline)")
            return
        }
        
        guard let realm = try? Realm(configuration: realmConfig) else {
            print("❌ Realm error")
            return
        }
        
        let pendingCount = realm.objects(DataSnapshot.self).filter("uploaded == false").count
        guard pendingCount > 0 else {
            print("✅ No pending snapshots — skipping sync")
            return
        }
        
        print("\n📤 AUTO-SYNC STARTED @ \(Date().formatted())")
        let userName = UserDefaults.standard.string(forKey: "lastUserName") ?? "Unknown"
        
        FirebaseUploadService.shared.uploadAllCSVTypes(userName: userName) { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success(let uploadResult):
                print("✅ Upload success → marking \(uploadResult.uploadedIds.count) snapshots")
                self.markSnapshotsAsUploaded(uploadResult.uploadedIds)  // ✅ Now correctly [Int]
                self.deleteOldUploadedSnapshots()
                self.lastSyncTime = Date()
                self.logToFile("✅ Auto-Sync completed (\(uploadResult.uploadedFiles.count) files)")
                
            case .failure(let error):
                print("❌ Upload failed: \(error.localizedDescription)")
                self.logToFile("❌ Sync failed: \(error.localizedDescription)")
            }
        }
    }
    
    func triggerManualSync() {
        print("📱 Manual Sync requested")
        logToFile("📱 Manual sync requested")
        triggerAutoSync()
    }
    
    // ✅ FIXED: Now accepts [Int] instead of [String]
    private func markSnapshotsAsUploaded(_ ids: [Int]) {
        guard !ids.isEmpty else { return }
        do {
            let realm = try Realm(configuration: realmConfig)
            try realm.write {
                let results = realm.objects(DataSnapshot.self).filter("id IN %@", ids)
                for r in results { r.uploaded = true }
            }
            print("✅ \(ids.count) snapshots marked uploaded")
        } catch {
            print("❌ Mark error: \(error.localizedDescription)")
        }
    }
    
    private func deleteOldUploadedSnapshots() {
        do {
            let realm = try Realm(configuration: realmConfig)
            let cutoff = Date().addingTimeInterval(-24 * 60 * 60)
            try realm.write {
                let old = realm.objects(DataSnapshot.self)
                    .filter("uploaded == true AND timestamp < %@", cutoff)
                let count = old.count
                realm.delete(old)
                print(count > 0
                      ? "🗑️ Deleted \(count) old (>24 h) uploaded snapshots"
                      : "ℹ️ No old snapshots to delete")
            }
        } catch {
            print("❌ Cleanup error: \(error.localizedDescription)")
        }
    }
    
    func resetActivityCalibration() {
        activityRecognizer.resetCalibration()
        print("🔄 Activity calibration reset")
    }
    
    func getActivityDebugInfo() {
        activityRecognizer.printDebugInfo()
    }
    
    private func getNetworkTypeString(_ type: NWInterface.InterfaceType) -> String {
        switch type {
        case .wifi: return "Wi-Fi"
        case .cellular: return "Cellular"
        case .wiredEthernet: return "Ethernet"
        default: return "Other"
        }
    }
    
    func getStats() -> (total: Int, uploaded: Int, pending: Int) {
        guard let realm = try? Realm(configuration: realmConfig) else { return (0, 0, 0) }
        let total = realm.objects(DataSnapshot.self).count
        let uploaded = realm.objects(DataSnapshot.self).filter("uploaded == true").count
        let pending = total - uploaded
        return (total, uploaded, pending)
    }
    
    func getClusterStats() -> (count: Int, duration: TimeInterval?, activeId: String?) {
        (clusterTracker.clusterCount,
         clusterTracker.currentSessionDuration,
         clusterTracker.activeClusterId)
    }
    
    func getGPSMetrics() -> (state: String, lastTimeout: Date?) {
        let s: String
        switch gpsState {
        case .idle: s = "Idle"
        case .received: s = "Received"
        case .timeout: s = "Timeout"
        case .requesting(let d): s = "Requesting since \(d.formatted())"
        }
        return (s, nil)
    }
    
    func getDebugLogURL() -> URL? {
        guard let docs = FileManager.default.urls(for: .documentDirectory,
                                                  in: .userDomainMask).first else { return nil }
        let url = docs.appendingPathComponent("app_debug.log")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
    
}
