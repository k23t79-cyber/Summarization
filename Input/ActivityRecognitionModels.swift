//
//  ActivityType.swift
//  UsersData
//
//  Created by Ri on 03/11/25.
//


// ActivityRecognitionModels.swift
import Foundation

// MARK: - Activity Types
enum ActivityType: String, Codable {
    case calibrating = "CALIBRATING"
    case ready = "READY"
    case still = "STILL"
    case walking = "WALKING"
    case running = "RUNNING"
    case inVehicle = "IN_VEHICLE"
    case active = "ACTIVE"
    case unknown = "UNKNOWN"
    
    var displayName: String {
        switch self {
        case .calibrating: return "Calibrating..."
        case .ready: return "Ready"
        case .still: return "Still"
        case .walking: return "Walking"
        case .running: return "Running"
        case .inVehicle: return "In Vehicle"
        case .active: return "Active"
        case .unknown: return "Unknown"
        }
    }
    
    var emoji: String {
        switch self {
        case .calibrating: return "⏳"
        case .ready: return "✅"
        case .still: return "🧍"
        case .walking: return "🚶"
        case .running: return "🏃"
        case .inVehicle: return "🚗"
        case .active: return "💪"
        case .unknown: return "❓"
        }
    }
}

// MARK: - Sample Model
struct AccelSample {
    let timestamp: Int64
    let x: Float
    let y: Float
    let z: Float
    let magnitude: Float
    
    init(timestamp: Int64, x: Float, y: Float, z: Float) {
        self.timestamp = timestamp
        self.x = x
        self.y = y
        self.z = z
        // Calculate magnitude: sqrt(x² + y² + z²)
        self.magnitude = sqrt(x * x + y * y + z * z)
    }
}

// MARK: - Features Model (19 features)
struct ActivityFeatures {
    // Basic statistics
    let mean: Float
    let std: Float
    let median: Float
    let min: Float
    let max: Float
    
    // Variation measures
    let cv: Float              // Coefficient of variation
    let range: Float
    let mad: Float             // Mean absolute difference
    
    // Pattern detection
    let peaks: Int
    let frequency: Float
    let peakRegularity: Float
    let iqr: Float             // Interquartile range
    let zeroCrossings: Int
    
    // Advanced features (medium/long windows)
    let entropy: Float
    let autocorr: Float
    let trend: Float
    let variance: Float
    
    // Short-window specific
    let roc: Float             // Rate of change
    let acceleration: Float     // Second derivative
    
    static func empty() -> ActivityFeatures {
        return ActivityFeatures(
            mean: 0, std: 0, median: 0, min: 0, max: 0,
            cv: 0, range: 0, mad: 0,
            peaks: 0, frequency: 0, peakRegularity: 0,
            iqr: 0, zeroCrossings: 0,
            entropy: 0, autocorr: 0, trend: 0,
            variance: 0, roc: 0, acceleration: 0
        )
    }
}

// MARK: - Classification Result
struct ClassificationResult {
    let activity: ActivityType
    let confidence: Int
}

// MARK: - Activity Result (returned to caller)
struct ActivityResult {
    let activity: ActivityType
    let confidence: Int
    let activityChanged: Bool
    let sampleCount: Int
    let calibrationProgress: Int  // 0-100
}