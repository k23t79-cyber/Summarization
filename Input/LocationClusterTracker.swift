// LocationClusterTracker.swift - COMPLETE WITH MIDNIGHT DETECTION
import Foundation
import RealmSwift
import Combine
import CoreLocation

class LocationClusterTracker: ObservableObject {
    static let shared = LocationClusterTracker()
    
    @Published var clusterCount = 0
    @Published var activeClusterId: String? = nil
    @Published var currentSessionDuration: TimeInterval = 0
    
    // ============ CONFIGURATION ============
    private let MIN_DURATION = 45
    private let CHECK_INTERVAL: TimeInterval = 10
    private let SAVE_INTERVAL: TimeInterval = 60
    
    private let BASE_RADIUS: Float = 50
    private let MAX_RADIUS: Float = 75
    private let RADIUS_INCREMENT: Float = 5
    private let RADIUS_MILESTONE_INTERVAL = 10
    
    private let MAX_VISIT_COUNT = 7
    private let realmConfig: Realm.Configuration
    private var checkTimer: Timer?
    private var currentClusterSession: ActiveSession?
    private var lastProcessedTimestamp: Date?
    private var lastSaveTime: Date?
    
    // ✅ Thread safety
    private let saveQueue = DispatchQueue(label: "com.usersdata.clustersave", qos: .userInitiated)
    private var isSaving = false
    
    // MARK: - Data Models
    struct ActiveSession {
        var centerLat: Double
        var centerLon: Double
        let startTime: Date
        let startTimestamp: String
        var lastUpdateTime: Date
        var lastTimestamp: String
        var locationPoints: [LocationPoint] = []
        var inheritedRadius: Float = 0
        var clusterId: String = ""
        var fixedCenterLat: Double = 0.0
        var fixedCenterLon: Double = 0.0
        var hasPriority: Bool = false
    }
    
    struct LocationPoint {
        let latitude: Double
        let longitude: Double
        let timestamp: Date
        let timestampStr: String
        let accuracy: Float
    }
    
    init() {
        self.realmConfig = Realm.Configuration(
            schemaVersion: 9,
            deleteRealmIfMigrationNeeded: true
        )
        
        do {
            let realm = try Realm(configuration: realmConfig)
            self.clusterCount = realm.objects(LocationCluster.self).count
        } catch {
            print("❌ Failed to initialize Realm: \(error)")
            self.clusterCount = 0
        }
    }
    
    // ⭐ NEW: Process continuous location updates from LocationManager
    func processLocationUpdate(_ location: CLLocation) {
        // Convert CLLocation to LocationPoint format
        let point = LocationPoint(
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            timestamp: location.timestamp,
            timestampStr: DateFormatter.csvFormatter.string(from: location.timestamp),
            accuracy: Float(location.horizontalAccuracy)
        )
        
        // Process the location point using existing logic
        processLocationPoint(point)
    }
    
    // MARK: - Start/Stop Tracking
    func startTracking() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in
                self?.startTracking()
            }
            return
        }
        
        if checkTimer != nil {
            print("⚠️ Tracker already active")
            return
        }
        
        print("\n🏘️ ========== CLUSTER TRACKING STARTED ==========")
        print("⏳ Min duration: \(MIN_DURATION) min")
        print("📏 Radius: \(Int(BASE_RADIUS))m → \(Int(MAX_RADIUS))m")
        print("================================================\n")
        
        lastProcessedTimestamp = nil
        currentClusterSession = nil
        lastSaveTime = nil
        
        print("🔍 Running immediate first poll...")
        processAllUnprocessedDataPoints()
        
        checkTimer = Timer.scheduledTimer(withTimeInterval: CHECK_INTERVAL, repeats: true) { [weak self] _ in
            print("⏰ Timer fired!")
            self?.processAllUnprocessedDataPoints()
            self?.checkAndSaveCluster()
        }
        
        if let timer = checkTimer {
            RunLoop.main.add(timer, forMode: .common)
            print("✅ Timer started successfully on main thread")
        }
    }
    
    func stopTracking() {
        print("\n🛑 Stopping cluster tracker")
        checkTimer?.invalidate()
        checkTimer = nil
        
        if let session = currentClusterSession {
            let durationMinutes = Date().timeIntervalSince(session.startTime) / 60
            
            // ✅ Priority mode: save any duration
            if session.hasPriority {
                print("🎯 Saving priority cluster on stop (any duration)")
                saveCluster(session, endSession: true)
            } else if durationMinutes >= Double(MIN_DURATION) {
                // Normal mode: check MIN_DURATION
                saveCluster(session, endSession: true)
            }
        }
        
        currentClusterSession = nil
        lastProcessedTimestamp = nil
        lastSaveTime = nil
    }
    
    // MARK: - Background Processing (Public)
    func triggerBackgroundProcessing() {
        print("🌙 Background processing triggered")
        
        // Process any unprocessed data points
        processAllUnprocessedDataPoints()
        
        // Check and save clusters (includes midnight detection!)
        checkAndSaveCluster()
        
        print("✅ Background processing complete")
    }
    
    // MARK: - ⭐ MIDNIGHT DETECTION & AUTO-SAVE CHECK
    private func checkAndSaveCluster() {
        guard !isSaving else {
            print("⚠️ Save already in progress, skipping...")
            return
        }
        
        guard let session = currentClusterSession else { return }
        
        let calendar = Calendar.current
        let now = Date()
        
        // Get the day (midnight to midnight) for session start and current time
        let sessionStartDay = calendar.startOfDay(for: session.startTime)
        let nowDay = calendar.startOfDay(for: now)
        
        // ⭐ CRITICAL: MIDNIGHT DETECTION
        if sessionStartDay != nowDay {
            // 🌙 WE CROSSED MIDNIGHT!
            print("\n🌙 ========== MIDNIGHT CROSSED! ==========")
            print("📅 Session started: \(sessionStartDay.formatted(date: .abbreviated, time: .omitted))")
            print("📅 Current day: \(nowDay.formatted(date: .abbreviated, time: .omitted))")
            print("🕐 Session start time: \(session.startTime.formatted(date: .omitted, time: .shortened))")
            print("🕐 Current time: \(now.formatted(date: .omitted, time: .shortened))")
            
            // Calculate duration for yesterday's session (from start until midnight)
            let midnight = calendar.startOfDay(for: now) // This is 12:00:00 AM today
            let yesterdayDuration = midnight.timeIntervalSince(session.startTime) / 60
            
            print("⏱️  Yesterday's session duration: \(Int(yesterdayDuration)) minutes")
            
            // Save yesterday's session (if it meets requirements)
            if session.hasPriority {
                print("🎯 Priority cluster - saving yesterday's session (any duration)")
                saveCluster(session, endSession: true)
            } else if yesterdayDuration >= Double(MIN_DURATION) {
                print("💾 Saving yesterday's session (duration: \(Int(yesterdayDuration)) min)")
                saveCluster(session, endSession: true)
            } else {
                print("⏭️  Yesterday's session too short (\(Int(yesterdayDuration)) min < \(MIN_DURATION) min) - discarding")
            }
            
            // 🆕 START FRESH SESSION FOR NEW DAY
            print("\n🆕 Starting fresh session for NEW DAY...")
            print("📍 Location: (\(session.fixedCenterLat), \(session.fixedCenterLon))")
            print("🏘️  Cluster ID: \(session.clusterId)")
            
            // Create first point for today's session
            let todayFirstPoint = LocationPoint(
                latitude: session.fixedCenterLat,
                longitude: session.fixedCenterLon,
                timestamp: now,
                timestampStr: DateFormatter.csvFormatter.string(from: now),
                accuracy: 0
            )
            
            // Start new session (this will create a NEW record with incremented visitCount)
            startNewClusterSession(todayFirstPoint)
            
            print("✅ New session started for \(nowDay.formatted(date: .abbreviated, time: .omitted))")
            print("========================================\n")
            return
        }
        
        // 📊 NO MIDNIGHT CROSSING - Continue with normal save logic
        let durationMinutes = now.timeIntervalSince(session.startTime) / 60
        
        // ✅ PRIORITY MODE: Save any duration, no minimum check
        if session.hasPriority {
            let timeSinceLastSave: TimeInterval
            if let lastSave = lastSaveTime {
                timeSinceLastSave = now.timeIntervalSince(lastSave)
            } else {
                timeSinceLastSave = SAVE_INTERVAL + 1
            }
            
            if lastSaveTime == nil || timeSinceLastSave >= SAVE_INTERVAL {
                print("🎯 Auto-saving PRIORITY cluster (no duration check)")
                saveCluster(session, endSession: false)
            }
            return
        }
        
        // ✅ NORMAL MODE: Check MIN_DURATION minimum
        if durationMinutes >= Double(MIN_DURATION) {
            let timeSinceLastSave: TimeInterval
            if let lastSave = lastSaveTime {
                timeSinceLastSave = now.timeIntervalSince(lastSave)
            } else {
                timeSinceLastSave = SAVE_INTERVAL + 1
            }
            
            if lastSaveTime == nil || timeSinceLastSave >= SAVE_INTERVAL {
                print("💾 Auto-saving cluster (duration: \(Int(durationMinutes)) min)")
                saveCluster(session, endSession: false)
            }
        }
    }
    
    // MARK: - Process Data Points
    private func processAllUnprocessedDataPoints() {
        guard let realm = try? Realm(configuration: realmConfig) else {
            print("❌ Cannot open Realm")
            return
        }
        
        let userName = UserDefaults.standard.string(forKey: "lastUserName") ?? "Unknown"
        
        let allSnapshots = realm.objects(DataSnapshot.self)
            .filter("userName == %@ AND latitude != 0 AND longitude != 0", userName)
            .sorted(byKeyPath: "timestamp", ascending: true)
        
        let totalInRealm = realm.objects(DataSnapshot.self).filter("userName == %@", userName).count
        let withGPS = allSnapshots.count
        
        if withGPS > 0 {
            print("🔍 Found \(withGPS) GPS snapshots (total=\(totalInRealm))")
        }
        
        for snapshot in allSnapshots {
            if let lastProcessed = lastProcessedTimestamp,
               snapshot.timestamp <= lastProcessed {
                continue
            }
            
            let point = LocationPoint(
                latitude: snapshot.latitude,
                longitude: snapshot.longitude,
                timestamp: snapshot.timestamp,
                timestampStr: DateFormatter.csvFormatter.string(from: snapshot.timestamp),
                accuracy: Float(snapshot.accuracy)
            )
            
            processLocationPoint(point)
            lastProcessedTimestamp = snapshot.timestamp
        }
    }
    
    // MARK: - Process Single Location Point
    private func processLocationPoint(_ point: LocationPoint) {
        if currentClusterSession == nil {
            startNewClusterSession(point)
            return
        }
        
        guard let session = currentClusterSession else { return }
        
        let durationMinutes = point.timestamp.timeIntervalSince(session.startTime) / 60
        let currentRadius = calculateRollingRadius(
            durationMinutes: durationMinutes,
            inheritedRadius: session.inheritedRadius
        )
        
        let distance = calculateDistance(
            lat1: session.fixedCenterLat,
            lon1: session.fixedCenterLon,
            lat2: point.latitude,
            lon2: point.longitude
        )
        
        if distance <= Double(currentRadius) {
            currentClusterSession?.locationPoints.append(point)
            currentClusterSession?.lastUpdateTime = point.timestamp
            currentClusterSession?.lastTimestamp = point.timestampStr
            print("📍 Point added to cluster \(session.clusterId) (distance: \(Int(distance))m, radius: \(Int(currentRadius))m)")
        } else {
            let finalDuration = Date().timeIntervalSince(session.startTime) / 60
            
            if session.hasPriority {
                print("🎯 Point outside radius - saving priority cluster (any duration)")
                saveCluster(session, endSession: true)
            } else if finalDuration >= Double(MIN_DURATION) {
                saveCluster(session, endSession: true)
            } else {
                print("❌ Session DISCARDED: \(Int(finalDuration)) min < \(MIN_DURATION) min")
            }
            
            startNewClusterSession(point)
        }
    }
    
    // MARK: - Calculate Rolling Radius
    private func calculateRollingRadius(durationMinutes: TimeInterval, inheritedRadius: Float) -> Float {
        let startRadius = max(inheritedRadius, BASE_RADIUS)
        let firstMilestone = MIN_DURATION + RADIUS_MILESTONE_INTERVAL
        
        if durationMinutes < Double(firstMilestone) {
            return startRadius
        }
        
        let minutesPastMilestone = durationMinutes - Double(firstMilestone)
        let incrementsCount = Int(minutesPastMilestone / Double(RADIUS_MILESTONE_INTERVAL)) + 1
        let calculatedRadius = startRadius + (Float(incrementsCount) * RADIUS_INCREMENT)
        
        return min(calculatedRadius, MAX_RADIUS)
    }
    
    // MARK: - Start New Cluster Session
    private func startNewClusterSession(_ point: LocationPoint) {
        guard let realm = try? Realm(configuration: realmConfig) else { return }
        
        let userName = UserDefaults.standard.string(forKey: "lastUserName") ?? "Unknown"
        let allClusters = realm.objects(LocationCluster.self).filter("userId == %@", userName)
        
        var matchingCluster: LocationCluster?
        for cluster in allClusters {
            let dist = calculateDistance(
                lat1: cluster.centerLatitude,
                lon1: cluster.centerLongitude,
                lat2: point.latitude,
                lon2: point.longitude
            )
            if dist <= Double(BASE_RADIUS) {
                matchingCluster = cluster
                break
            }
        }
        
        if let existing = matchingCluster {
            print("📍 Returning to existing cluster \(existing.clusterId)")
            
            let hasPriority = existing.priority != nil
            if hasPriority {
                print("🎯 This is a PRIORITY cluster (priority=\(existing.priority!))")
            }
            
            currentClusterSession = ActiveSession(
                centerLat: existing.centerLatitude,
                centerLon: existing.centerLongitude,
                startTime: point.timestamp,
                startTimestamp: point.timestampStr,
                lastUpdateTime: point.timestamp,
                lastTimestamp: point.timestampStr,
                locationPoints: [point],
                inheritedRadius: existing.radius,
                clusterId: existing.clusterId,
                fixedCenterLat: existing.centerLatitude,
                fixedCenterLon: existing.centerLongitude,
                hasPriority: hasPriority
            )
            
            print("🆕 New session started - will check database for today's record")
        } else {
            let newClusterId = getNextClusterId()
            print("🆕 Creating NEW cluster with ID: \(newClusterId)")
            
            currentClusterSession = ActiveSession(
                centerLat: point.latitude,
                centerLon: point.longitude,
                startTime: point.timestamp,
                startTimestamp: point.timestampStr,
                lastUpdateTime: point.timestamp,
                lastTimestamp: point.timestampStr,
                locationPoints: [point],
                inheritedRadius: 0,
                clusterId: newClusterId,
                fixedCenterLat: point.latitude,
                fixedCenterLon: point.longitude,
                hasPriority: false
            )
        }
        
        lastSaveTime = nil
    }
    
    // MARK: - Get Next Cluster ID
    private func getNextClusterId() -> String {
        guard let realm = try? Realm(configuration: realmConfig) else { return "1" }
        
        let userName = UserDefaults.standard.string(forKey: "lastUserName") ?? "Unknown"
        let clusters = realm.objects(LocationCluster.self).filter("userId == %@", userName)
        
        if clusters.isEmpty {
            return "1"
        }
        
        let ids = Set(clusters.map { $0.clusterId })
        let intIds = ids.compactMap { Int($0) }
        let maxId = intIds.max() ?? 0
        
        return String(maxId + 1)
    }
    
    // MARK: - Calculate Day Label
    private func calculateDayLabel(from timestamp: Date) -> String {
        let calendar = Calendar.current
        let hour = calendar.component(.hour, from: timestamp)
        
        switch hour {
        case 4..<12:
            return "Morning"
        case 12..<17:
            return "Afternoon"
        case 17..<21:
            return "Evening"
        default:
            return "Night"
        }
    }
    
    // MARK: - ⭐ SAVE CLUSTER (THREAD-SAFE WITH NEW DAY DETECTION)
    private func saveCluster(_ session: ActiveSession, endSession: Bool) {
        guard !isSaving else {
            print("⚠️ Save already in progress, skipping...")
            return
        }
        
        isSaving = true
        
        saveQueue.async { [weak self] in
            guard let self = self else { return }
            
            guard let realm = try? Realm(configuration: self.realmConfig) else {
                print("❌ Cannot open Realm")
                self.isSaving = false
                return
            }
            
            let now = Date()
            let durationMinutes = now.timeIntervalSince(session.startTime) / 60
            
            guard durationMinutes >= Double(self.MIN_DURATION) || session.hasPriority else {
                print("⏱️ Duration \(Int(durationMinutes)) min < \(self.MIN_DURATION) min - not saving")
                self.isSaving = false
                return
            }
            
            let userName = UserDefaults.standard.string(forKey: "lastUserName") ?? "Unknown"
            let calendar = Calendar.current
            
            print("\n💾 ========== SAVING CLUSTER ==========")
            print("📍 ClusterId: \(session.clusterId)")
            print("⏱️  Duration: \(Int(durationMinutes)) minutes")
            print("🔚 End session: \(endSession)")
            
            let centerLat = session.locationPoints.map { $0.latitude }.median()
            let centerLon = session.locationPoints.map { $0.longitude }.median()
            
            // Get ALL existing records for this cluster
            let existingRecords = realm.objects(ClusterSession.self)
                .filter("userId == %@ AND clusterId == %@", userName, session.clusterId)
                .sorted(byKeyPath: "startTime", ascending: false)
            
            // ⭐ KEY: Check which DAY this session belongs to
            let sessionDay = calendar.startOfDay(for: session.startTime)
            
            // Find records from the SAME DAY as this session
            let todayRecords = existingRecords.filter { record in
                let recordDay = calendar.startOfDay(for: record.startTime)
                return recordDay == sessionDay
            }
            
            print("🗓️  Session day: \(sessionDay.formatted(date: .abbreviated, time: .omitted))")
            print("🔍 Database check: Found \(todayRecords.count) record(s) from this day")
            
            do {
                try realm.write {
                    // ========== SCENARIO 1: UPDATE EXISTING RECORD ==========
                    if let existingRecord = todayRecords.first {
                        print("🔄 UPDATING existing record from \(sessionDay.formatted(date: .abbreviated, time: .omitted)):")
                        print("   Record ID: \(existingRecord.id)")
                        
                        let oldDuration = existingRecord.duration
                        let newDuration = Int(now.timeIntervalSince(existingRecord.startTime) / 60)
                        let durationDiff = newDuration - oldDuration
                        
                        existingRecord.endTime = now
                        existingRecord.duration = newDuration
                        existingRecord.totalDuration += durationDiff
                        existingRecord.centerLatitude = centerLat
                        existingRecord.centerLongitude = centerLon
                        existingRecord.radius = Float(session.locationPoints.map { point in
                            self.calculateDistance(lat1: centerLat, lon1: centerLon, lat2: point.latitude, lon2: point.longitude)
                        }.max() ?? 0)
                        
                        if let metadata = realm.objects(LocationCluster.self)
                            .filter("userId == %@ AND clusterId == %@", userName, session.clusterId).first {
                            metadata.totalDuration += durationDiff
                            metadata.lastVisitDate = now
                        }
                        
                        print("✅ UPDATED:")
                        print("   duration: \(existingRecord.duration) min")
                        print("   totalDuration: \(existingRecord.totalDuration) min")
                        print("========================================\n")
                        
                        self.isSaving = false
                        DispatchQueue.main.async {
                            self.lastSaveTime = Date()
                        }
                        return
                    }
                    
                    // ========== SCENARIO 2: CREATE NEW RECORD (NEW DAY!) ==========
                    let newVisitCount: Int
                    let newTotalDuration: Int
                    
                    if let latestRecord = existingRecords.first {
                        let lastVisitDay = calendar.startOfDay(for: latestRecord.startTime)
                        let isNewDay = sessionDay != lastVisitDay
                        
                        print("📅 Last visit: \(lastVisitDay.formatted(date: .abbreviated, time: .omitted))")
                        print("📅 Current: \(sessionDay.formatted(date: .abbreviated, time: .omitted))")
                        print("📅 New day: \(isNewDay)")
                        
                        if isNewDay {
                            // ⭐ INCREMENT VISIT COUNT FOR NEW DAY
                            newVisitCount = latestRecord.visitCount < self.MAX_VISIT_COUNT ? latestRecord.visitCount + 1 : self.MAX_VISIT_COUNT
                            newTotalDuration = latestRecord.totalDuration + Int(durationMinutes)
                            print("📅 NEW DAY DETECTED - incrementing visitCount: \(latestRecord.visitCount) → \(newVisitCount) ⬆️")
                        } else {
                            newVisitCount = latestRecord.visitCount
                            newTotalDuration = latestRecord.totalDuration + Int(durationMinutes)
                            print("🔄 Same day, new session - keeping visitCount=\(newVisitCount)")
                        }
                    } else {
                        // First ever visit to this cluster
                        newVisitCount = 1
                        newTotalDuration = Int(durationMinutes)
                        print("🆕 First visit to cluster \(session.clusterId)")
                    }
                    
                    // Create the new session record
                    let newSession = ClusterSession()
                    newSession.userId = userName
                    newSession.clusterId = session.clusterId
                    newSession.centerLatitude = centerLat
                    newSession.centerLongitude = centerLon
                    newSession.radius = Float(session.locationPoints.map { point in
                        self.calculateDistance(lat1: centerLat, lon1: centerLon, lat2: point.latitude, lon2: point.longitude)
                    }.max() ?? 0)
                    newSession.startTime = session.startTime
                    newSession.endTime = now
                    newSession.duration = Int(durationMinutes)
                    newSession.totalDuration = newTotalDuration
                    newSession.visitCount = newVisitCount
                    newSession.dayLabel = self.calculateDayLabel(from: session.startTime)
                    newSession.averageAccuracy = Float(session.locationPoints.filter { $0.accuracy > 0 }
                        .map { $0.accuracy }.reduce(0, +)) / Float(max(session.locationPoints.filter { $0.accuracy > 0 }.count, 1))
                    newSession.referenceStartTime = session.startTime
                    newSession.creationDate = existingRecords.first?.creationDate ?? session.startTime
                    
                    realm.add(newSession)
                    
                    print("🆕 CREATED new record:")
                    print("   ID: \(newSession.id)")
                    print("   visitCount: \(newVisitCount)")
                    print("   duration: \(newSession.duration) min")
                    print("   totalDuration: \(newSession.totalDuration) min")
                    print("   startTime: \(newSession.startTime.formatted())")
                    
                    // Update metadata
                    if let metadata = realm.objects(LocationCluster.self)
                        .filter("userId == %@ AND clusterId == %@", userName, session.clusterId).first {
                        metadata.totalDuration = newTotalDuration
                        metadata.lastVisitDate = now
                        metadata.currentVisitCount = newVisitCount
                    } else {
                        let newCluster = LocationCluster()
                        newCluster.userId = userName
                        newCluster.clusterId = session.clusterId
                        newCluster.centerLatitude = centerLat
                        newCluster.centerLongitude = centerLon
                        newCluster.radius = newSession.radius
                        newCluster.creationDate = session.startTime
                        newCluster.currentVisitCount = newVisitCount
                        newCluster.totalDuration = newTotalDuration
                        newCluster.lastVisitDate = session.startTime
                        realm.add(newCluster)
                    }
                    
                    // ⭐ Check if reached MAX_VISIT_COUNT (trigger priority)
                    if newVisitCount == self.MAX_VISIT_COUNT {
                        print("🏆 Cluster reached visitCount = 7! Triggering priority calculation")
                        self.recalculatePriorities(userName: userName, realm: realm)
                    }
                }
            } catch {
                print("❌ Failed to save: \(error.localizedDescription)")
            }
            
            print("========================================\n")
            
            let totalClusters = realm.objects(LocationCluster.self)
                .filter("userId == %@", userName)
                .count
            
            DispatchQueue.main.async {
                self.clusterCount = totalClusters
                self.lastSaveTime = Date()
            }
            
            self.isSaving = false
        }
    }
    
    // MARK: - Priority Calculation
    private func recalculatePriorities(userName: String, realm: Realm) {
        let qualifiedClusters = realm.objects(LocationCluster.self)
            .filter("userId == %@ AND currentVisitCount == %d", userName, MAX_VISIT_COUNT)
            .sorted(byKeyPath: "totalDuration", ascending: false)
        
        print("🏆 Re-ranking \(qualifiedClusters.count) clusters with visitCount = 7")
        
        for (index, cluster) in qualifiedClusters.enumerated() {
            let newPriority = index + 1
            cluster.priority = newPriority
            
            let sessions = realm.objects(ClusterSession.self)
                .filter("clusterId == %@ AND userId == %@", cluster.clusterId, userName)
            
            for session in sessions {
                session.priority = newPriority
            }
            
            print("   Cluster \(cluster.clusterId): \(cluster.totalDuration) min → priority=\(newPriority)")
        }
    }
    
    // MARK: - Distance Calculation
    private func calculateDistance(lat1: Double, lon1: Double, lat2: Double, lon2: Double) -> Double {
        let earthRadius = 6371000.0
        
        let dLat = (lat2 - lat1) * .pi / 180.0
        let dLon = (lon2 - lon1) * .pi / 180.0
        
        let a = sin(dLat / 2) * sin(dLat / 2) +
                cos(lat1 * .pi / 180.0) * cos(lat2 * .pi / 180.0) *
                sin(dLon / 2) * sin(dLon / 2)
        
        let c = 2 * atan2(sqrt(a), sqrt(1 - a))
        
        return earthRadius * c
    }
    
    // MARK: - Cleanup Duplicates
    func cleanupDuplicateRecordsForToday() {
        guard let realm = try? Realm(configuration: realmConfig) else { return }
        
        let userName = UserDefaults.standard.string(forKey: "lastUserName") ?? "Unknown"
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        
        let clusters = realm.objects(LocationCluster.self).filter("userId == %@", userName)
        
        for cluster in clusters {
            let allRecordsForCluster = realm.objects(ClusterSession.self)
                .filter("userId == %@ AND clusterId == %@", userName, cluster.clusterId)
            
            let todayRecords = allRecordsForCluster.filter { record in
                calendar.startOfDay(for: record.startTime) == today
            }
            
            if todayRecords.count > 1 {
                print("🗑️ Found \(todayRecords.count) duplicates for cluster \(cluster.clusterId)")
                
                let sortedRecords = todayRecords.sorted { $0.duration > $1.duration }
                
                try? realm.write {
                    for i in 1..<sortedRecords.count {
                        print("   Deleting duplicate: duration=\(sortedRecords[i].duration) min")
                        realm.delete(sortedRecords[i])
                    }
                }
            }
        }
        
        print("✅ Cleanup complete!")
    }
}

// MARK: - Array Extension for Median
extension Array where Element == Double {
    func median() -> Double {
        if isEmpty { return 0.0 }
        let sorted = self.sorted()
        if count % 2 == 0 {
            return (sorted[count / 2 - 1] + sorted[count / 2]) / 2.0
        } else {
            return sorted[count / 2]
        }
    }
}
