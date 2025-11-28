// LocationManager.swift - Complete Background Tracking with "Always Allow"
import Foundation
import CoreLocation
import Combine

class LocationManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = LocationManager()
    
    @Published var currentLocation: CLLocation?
    @Published var authorizationStatus: CLAuthorizationStatus
    @Published var hasAlwaysPermission: Bool = false
    
    private let locationManager = CLLocationManager()
    
    // GPS accuracy threshold (same as Android: 50 meters)
    private let ACCURACY_THRESHOLD: CLLocationAccuracy = 50.0
    
    // Completion handlers for one-time GPS requests
    private var gpsCompletionHandlers: [(CLLocation?) -> Void] = []
    
    // Timeout timer for GPS requests
    private var gpsTimeoutTimer: Timer?
    private let GPS_TIMEOUT: TimeInterval = 5.0
    
    // ✅ Permission ready callback
    private var permissionReadyCallback: (() -> Void)?
    
    // ✅ Continuous tracking flag
    private var isContinuousTrackingActive = false
    
    private override init() {
        self.authorizationStatus = CLLocationManager.authorizationStatus()
        self.hasAlwaysPermission = (CLLocationManager.authorizationStatus() == .authorizedAlways)
        super.init()
        
        setupLocationManager()
        print("📍 LocationManager initialized for continuous background tracking")
    }
    
    // MARK: - Setup
    
    private func setupLocationManager() {
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        locationManager.distanceFilter = 10 // Update every 10 meters
        
        // ⭐ CRITICAL FOR BACKGROUND TRACKING ⭐
        locationManager.pausesLocationUpdatesAutomatically = false
        locationManager.allowsBackgroundLocationUpdates = true
        locationManager.showsBackgroundLocationIndicator = true  // Show blue bar
        
        print("✅ LocationManager configured for background tracking")
    }
    
    // MARK: - Permission Properties
    
    var hasPermission: Bool {
        return authorizationStatus == .authorizedAlways || authorizationStatus == .authorizedWhenInUse
    }
    
    var needsAlwaysPermission: Bool {
        return authorizationStatus == .authorizedWhenInUse
    }
    
    // MARK: - Permission Request (Two-Step Process)
    
    /// Request permission and wait for it (two-step: WhenInUse → Always)
    func requestPermissionAndWait(completion: @escaping () -> Void) {
        let status = CLLocationManager.authorizationStatus()
        
        print("📍 Current permission status: \(statusString(status))")
        
        switch status {
        case .notDetermined:
            print("⏳ Permission not determined, requesting 'When In Use' first...")
            
            // Store callback
            permissionReadyCallback = completion
            
            // Step 1: Request "When In Use" first
            locationManager.requestWhenInUseAuthorization()
            
            // Fallback timeout (if user doesn't respond)
            DispatchQueue.main.asyncAfter(deadline: .now() + 10.0) { [weak self] in
                if let callback = self?.permissionReadyCallback {
                    print("⏱️ Permission request timeout - proceeding anyway")
                    callback()
                    self?.permissionReadyCallback = nil
                }
            }
            
        case .authorizedWhenInUse:
            print("⚠️ Only 'When In Use' permission - requesting upgrade to 'Always'...")
            
            // Store callback
            permissionReadyCallback = completion
            
            // Step 2: Upgrade to "Always"
            locationManager.requestAlwaysAuthorization()
            
            // Fallback timeout
            DispatchQueue.main.asyncAfter(deadline: .now() + 10.0) { [weak self] in
                if let callback = self?.permissionReadyCallback {
                    print("⏱️ Permission upgrade timeout - proceeding with 'When In Use'")
                    callback()
                    self?.permissionReadyCallback = nil
                }
            }
            
        case .authorizedAlways:
            print("✅ Already have 'Always' permission - perfect!")
            completion()
            
        case .restricted, .denied:
            print("❌ Location permission denied or restricted")
            completion()
            
        @unknown default:
            print("⚠️ Unknown authorization status")
            completion()
        }
    }
    
    /// Simple permission request (without callback)
    func requestPermission() {
        let status = CLLocationManager.authorizationStatus()
        
        switch status {
        case .notDetermined:
            print("📍 Requesting 'When In Use' location permission...")
            locationManager.requestWhenInUseAuthorization()
            
        case .authorizedWhenInUse:
            print("⚠️ Requesting upgrade to 'Always' permission...")
            locationManager.requestAlwaysAuthorization()
            
        case .restricted, .denied:
            print("❌ Location permission denied or restricted")
            
        case .authorizedAlways:
            print("✅ Already have 'Always' permission")
            
        @unknown default:
            print("⚠️ Unknown authorization status")
        }
    }
    
    // MARK: - Continuous Background Tracking
    
    /// Start continuous location tracking (works in background)
    func startContinuousTracking() {
        guard hasPermission else {
            print("⚠️ Cannot start continuous tracking - no location permission")
            return
        }
        
        guard !isContinuousTrackingActive else {
            print("⚠️ Continuous tracking already active")
            return
        }
        
        print("\n🚀 Starting CONTINUOUS background location tracking...")
        print("   - Desired accuracy: Best")
        print("   - Distance filter: 10 meters")
        print("   - Background updates: \(locationManager.allowsBackgroundLocationUpdates ? "ON ✅" : "OFF ❌")")
        print("   - Auto-pause: \(locationManager.pausesLocationUpdatesAutomatically ? "ON ❌" : "OFF ✅")")
        print("   - Background indicator: \(locationManager.showsBackgroundLocationIndicator ? "ON ✅" : "OFF ❌")")
        
        // Start standard location updates (works in background)
        locationManager.startUpdatingLocation()
        
        // Start significant location changes (keeps app alive longer)
        locationManager.startMonitoringSignificantLocationChanges()
        
        isContinuousTrackingActive = true
        
        print("✅ Continuous tracking started:")
        print("   - Standard updates: ON")
        print("   - Significant changes: ON")
        print("   - Background updates: \(locationManager.allowsBackgroundLocationUpdates ? "ON ✅" : "OFF ❌")")
        print("   - Auto-pause: \(locationManager.pausesLocationUpdatesAutomatically ? "ON ❌" : "OFF ✅")")
        print("   - Background indicator: \(locationManager.showsBackgroundLocationIndicator ? "ON ✅" : "OFF ❌")")
        
        if authorizationStatus == .authorizedWhenInUse {
            print("\n⚠️ WARNING: Only 'When In Use' permission!")
            print("   Background tracking will STOP when app is backgrounded!")
            print("   Please upgrade to 'Always' permission for continuous tracking.")
        } else if authorizationStatus == .authorizedAlways {
            print("\n✅ 'Always' permission granted - background tracking will work!")
        }
    }
    
    /// Stop continuous tracking
    func stopContinuousTracking() {
        guard isContinuousTrackingActive else {
            print("⚠️ Continuous tracking not active")
            return
        }
        
        locationManager.stopUpdatingLocation()
        locationManager.stopMonitoringSignificantLocationChanges()
        isContinuousTrackingActive = false
        
        print("🛑 Continuous location tracking stopped")
    }
    
    // MARK: - On-Demand GPS Request
    
    /// Request GPS once (for periodic snapshots)
    func requestGPSOnce(completion: @escaping (String?, Int?) -> Void) {
        guard hasPermission else {
            print("⚠️ Location permission not granted - cannot request GPS")
            completion(nil, nil)
            return
        }
        
        print("📍 Requesting one-time GPS location...")
        
        gpsCompletionHandlers.append { location in
            if let location = location {
                let accuracy = Int(location.horizontalAccuracy)
                
                if location.horizontalAccuracy <= self.ACCURACY_THRESHOLD {
                    let locationString = "\(location.coordinate.latitude),\(location.coordinate.longitude)"
                    print("✅ GPS received: \(locationString) (accuracy: \(accuracy)m)")
                    completion(locationString, accuracy)
                } else {
                    print("⚠️ GPS accuracy too low: \(accuracy)m (threshold: \(Int(self.ACCURACY_THRESHOLD))m)")
                    completion("0", 0)
                }
            } else {
                print("❌ GPS request failed or timeout")
                completion(nil, nil)
            }
        }
        
        // Only start if not already running continuous tracking
        if !isContinuousTrackingActive {
            locationManager.startUpdatingLocation()
        }
        
        gpsTimeoutTimer?.invalidate()
        gpsTimeoutTimer = Timer.scheduledTimer(withTimeInterval: GPS_TIMEOUT, repeats: false) { [weak self] _ in
            guard let self = self else { return }
            
            print("⏱️ GPS request timeout (5s)")
            
            // Only stop if not running continuous tracking
            if !self.isContinuousTrackingActive {
                self.locationManager.stopUpdatingLocation()
            }
            
            let handlers = self.gpsCompletionHandlers
            self.gpsCompletionHandlers.removeAll()
            
            for handler in handlers {
                handler(nil)
            }
        }
    }
    
    // MARK: - Legacy Methods (for compatibility)
    
    func startTracking() {
        // Legacy method - just start continuous tracking
        startContinuousTracking()
    }
    
    func stopTracking() {
        stopContinuousTracking()
        gpsTimeoutTimer?.invalidate()
        gpsCompletionHandlers.removeAll()
        print("🛑 Location tracking stopped")
    }
    
    // MARK: - Helper Methods
    
    private func statusString(_ status: CLAuthorizationStatus) -> String {
        switch status {
        case .notDetermined: return "Not Determined"
        case .restricted: return "Restricted"
        case .denied: return "Denied"
        case .authorizedWhenInUse: return "When In Use"
        case .authorizedAlways: return "Always"
        @unknown default: return "Unknown"
        }
    }
    
    // MARK: - CLLocationManagerDelegate
    
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let newStatus = manager.authorizationStatus
        let oldStatus = authorizationStatus
        authorizationStatus = newStatus
        hasAlwaysPermission = (newStatus == .authorizedAlways)
        
        print("\n📍 ========== LOCATION AUTH CHANGED ==========")
        print("Previous: \(statusString(oldStatus))")
        print("Current: \(statusString(newStatus))")
        
        switch newStatus {
        case .notDetermined:
            print("⏳ Location not determined yet")
            
        case .restricted:
            print("❌ Location restricted")
            
        case .denied:
            print("❌ Location denied")
            print("💡 User must enable location in Settings")
            
        case .authorizedWhenInUse:
            print("✅ Location authorized: WHEN IN USE")
            print("⚠️ Background tracking will NOT work!")
            print("💡 Need 'Always' permission for background tracking")
            
            // Call permission callback if waiting
            if let callback = permissionReadyCallback {
                print("✅ Permission granted - triggering callback")
                callback()
                permissionReadyCallback = nil
            }
            
            // Auto-request upgrade to "Always"
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.locationManager.requestAlwaysAuthorization()
                print("📍 Auto-requesting upgrade to 'Always' permission...")
            }
            
        case .authorizedAlways:
            print("✅ Location authorized: ALWAYS")
            print("✅ Background tracking enabled! 🎉")
            
            // Call permission callback if waiting
            if let callback = permissionReadyCallback {
                print("✅ Permission granted - triggering callback")
                callback()
                permissionReadyCallback = nil
            }
            
            // If continuous tracking was attempted before, restart it
            if isContinuousTrackingActive {
                print("♻️ Restarting continuous tracking with 'Always' permission...")
                locationManager.stopUpdatingLocation()
                locationManager.stopMonitoringSignificantLocationChanges()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                    self?.locationManager.startUpdatingLocation()
                    self?.locationManager.startMonitoringSignificantLocationChanges()
                }
            }
            
        @unknown default:
            print("⚠️ Unknown status")
        }
        print("=============================================\n")
    }
    
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        
        currentLocation = location
        
        // Handle continuous tracking updates
        if isContinuousTrackingActive {
            // Send to LocationClusterTracker
            DispatchQueue.main.async {
                LocationClusterTracker.shared.processLocationUpdate(location)
            }
        }
        
        // Handle one-time GPS requests
        if !gpsCompletionHandlers.isEmpty {
            print("📍 GPS location received for pending request")
            
            // Only stop if not running continuous tracking
            if !isContinuousTrackingActive {
                locationManager.stopUpdatingLocation()
            }
            
            gpsTimeoutTimer?.invalidate()
            
            let handlers = gpsCompletionHandlers
            gpsCompletionHandlers.removeAll()
            
            for handler in handlers {
                handler(location)
            }
        }
    }
    
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        print("❌ Location error: \(error.localizedDescription)")
        
        if !gpsCompletionHandlers.isEmpty {
            if !isContinuousTrackingActive {
                locationManager.stopUpdatingLocation()
            }
            gpsTimeoutTimer?.invalidate()
            
            let handlers = gpsCompletionHandlers
            gpsCompletionHandlers.removeAll()
            
            for handler in handlers {
                handler(nil)
            }
        }
    }
    
    func locationManagerDidPauseLocationUpdates(_ manager: CLLocationManager) {
        print("⚠️ iOS paused location updates (trying to resume...)")
        
        // Try to resume immediately
        if isContinuousTrackingActive {
            manager.startUpdatingLocation()
        }
    }
    
    func locationManagerDidResumeLocationUpdates(_ manager: CLLocationManager) {
        print("✅ Location updates resumed")
    }
}
