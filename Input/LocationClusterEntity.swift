// LocationClusterEntity.swift - COMPLETE NEW SCHEMA
import Foundation
import RealmSwift

// MARK: - ClusterSession (Main table for CSV export)
class ClusterSession: Object {
    @Persisted(primaryKey: true) var id: ObjectId
    @Persisted var userId: String = ""              // User identifier (userName)
    @Persisted var clusterId: String = ""           // "1", "2", "3"...
    @Persisted var centerLatitude: Double = 0.0     // FIXED median center
    @Persisted var centerLongitude: Double = 0.0    // FIXED median center
    @Persisted var radius: Float = 0.0
    @Persisted var startTime: Date = Date()         // firstVisitTime
    @Persisted var endTime: Date = Date()           // lastTime
    @Persisted var duration: Int = 0                // ✅ Current session minutes
    @Persisted var totalDuration: Int = 0           // ✅ NEW: Cumulative minutes
    @Persisted var visitCount: Int = 1              // ✅ 1-7, stops at 7
    @Persisted var priority: Int? = nil             // ✅ NEW: NULL until visitCount=7
    @Persisted var averageAccuracy: Float = 0.0
    @Persisted var label: String? = nil             // NULL (Home/Work later)
    @Persisted var dayLabel: String = ""            // Morning/Afternoon/Evening/Night
    @Persisted var referenceStartTime: Date = Date()
    @Persisted var creationDate: Date = Date()
    @Persisted var uploaded: Bool = false
    
    // Computed properties for CSV formatting
    var firstVisit: String {
        DateFormatter.csvFormatter.string(from: startTime)
    }
    
    var lastVisit: String {
        DateFormatter.csvFormatter.string(from: endTime)
    }
}

// MARK: - LocationCluster (Metadata for tracking)
class LocationCluster: Object {
    @Persisted(primaryKey: true) var id: ObjectId
    @Persisted var userId: String = ""
    @Persisted var clusterId: String = ""
    @Persisted var centerLatitude: Double = 0.0     // FIXED median center
    @Persisted var centerLongitude: Double = 0.0    // FIXED median center
    @Persisted var radius: Float = 50.0
    @Persisted var creationDate: Date = Date()      // For 7-day tracking
    @Persisted var currentVisitCount: Int = 1       // ✅ 1-7, stops at 7
    @Persisted var totalDuration: Int = 0           // ✅ NEW: Cumulative minutes
    @Persisted var priority: Int? = nil             // ✅ NEW: Current priority rank
    @Persisted var lastVisitDate: Date = Date()
    @Persisted var label: String? = nil
}

// MARK: - DateFormatter Extension
extension DateFormatter {
    static let csvFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmmss_SSS" 
        formatter.timeZone = TimeZone.current
        return formatter
    }()
}
