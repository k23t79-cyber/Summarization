// RealmModels.swift
import Foundation
import RealmSwift
import UIKit

class DataSnapshot: Object, Identifiable {
    // ✅ Auto-incrementing Int ID
    @Persisted(primaryKey: true) var id: Int = 0

    @Persisted var timestamp: Date = Date()
    
    // User info
    @Persisted var userName: String = ""
    @Persisted var deviceModel: String = UIDevice.current.model
    
    // Location
    @Persisted var latitude: Double = 0
    @Persisted var longitude: Double = 0
    @Persisted var accuracy: Double = 0
    @Persisted var locationString: String = ""
    
    // Motion sensors
    @Persisted var accelX: Double = 0
    @Persisted var accelY: Double = 0
    @Persisted var accelZ: Double = 0
    @Persisted var gyroscopeString: String = ""
    @Persisted var magnitude: Double = 0
    
    // Activity recognition
    @Persisted var activity: String = "Unknown"
    @Persisted var activityConfidence: Int = 0
    
    // Touch tracking
    @Persisted var touchCount: Int = 0
    @Persisted var direction: String = ""
    @Persisted var touchPositionX: Double = 0
    @Persisted var touchPositionY: Double = 0
    @Persisted var touchPositionString: String = ""
    @Persisted var touchArea: Double = 0
    @Persisted var zoomAction: String = ""
    
    // Typing
    @Persisted var typingSpeed: Double = 0
    
    // Network
    @Persisted var network: String = ""
    
    // Upload status
    @Persisted var uploaded: Bool = false
    
    // MARK: - Auto-Increment Helper
    
    /// Call this method when creating a new DataSnapshot to get the next available ID
    static func getNextId(realm: Realm) -> Int {
        let maxId = realm.objects(DataSnapshot.self).max(ofProperty: "id") as Int? ?? 0
        return maxId + 1
    }
    
    // MARK: - Helper Methods
    
    func updateLocationString() {
        if latitude != 0 && longitude != 0 {
            locationString = "\(latitude)|\(longitude)"
        } else {
            locationString = ""
        }
    }
    
    func updateGyroscopeString() {
        gyroscopeString = "\(accelX)|\(accelY)|\(accelZ)"
        magnitude = sqrt(accelX * accelX + accelY * accelY + accelZ * accelZ)
    }
    
    func updateTouchPositionString() {
        if touchPositionX != 0 || touchPositionY != 0 {
            touchPositionString = "\(touchPositionX)|\(touchPositionY)"
        } else {
            touchPositionString = ""
        }
    }
    
    // Timestamp formatting for export/logs
    var gtrformattedTimestamp: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmmss_SSS"
        return formatter.string(from: timestamp)
    }
}


