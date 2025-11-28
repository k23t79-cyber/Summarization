//
//  BaselineStats.swift
//  UsersData
//
//  Created by Ri on 03/11/25.
//


// BaselineStats.swift
import Foundation

class BaselineStats {
    
    // MARK: - Properties
    private let userDefaults = UserDefaults.standard
    private let calibrationKey = "ActivityRecognition_BaselineCalibration"
    
    var mean: Float = 0.0
    var std: Float = 0.0
    var median: Float = 0.0
    var p10: Float = 0.0      // 10th percentile
    var p25: Float = 0.0      // 25th percentile  
    var p50: Float = 0.0      // 50th percentile (median)
    var p75: Float = 0.0      // 75th percentile
    var p90: Float = 0.0      // 90th percentile
    var p95: Float = 0.0      // 95th percentile
    
    var isCalibrated: Bool {
        return mean > 0 && std > 0
    }
    
    // MARK: - Initialization
    init() {
        loadFromStorage()
    }
    
    // MARK: - Calibration
    /// Calibrate baseline from initial samples (user should be still/idle)
    func calibrate(samples: [AccelSample]) -> Bool {
        guard samples.count >= 100 else {
            print("⚠️ Calibration requires at least 100 samples. Got: \(samples.count)")
            return false
        }
        
        // Use first 100 samples
        let calibrationSamples = Array(samples.prefix(100))
        let magnitudes = calibrationSamples.map { $0.magnitude }
        
        // Calculate statistics
        mean = calculateMean(magnitudes)
        std = calculateStandardDeviation(magnitudes, mean: mean)
        
        // Calculate percentiles
        let sorted = magnitudes.sorted()
        p10 = percentile(sorted, percent: 0.10)
        p25 = percentile(sorted, percent: 0.25)
        p50 = percentile(sorted, percent: 0.50)
        median = p50
        p75 = percentile(sorted, percent: 0.75)
        p90 = percentile(sorted, percent: 0.90)
        p95 = percentile(sorted, percent: 0.95)
        
        // Save to storage
        saveToStorage()
        
        print("✅ Baseline Calibration Complete:")
        print("   Mean: \(String(format: "%.3f", mean))")
        print("   Std: \(String(format: "%.3f", std))")
        print("   Median: \(String(format: "%.3f", median))")
        print("   P10-P90: \(String(format: "%.3f", p10)) - \(String(format: "%.3f", p90))")
        
        return true
    }
    
    // MARK: - Storage
    private func saveToStorage() {
        let data: [String: Float] = [
            "mean": mean,
            "std": std,
            "median": median,
            "p10": p10,
            "p25": p25,
            "p50": p50,
            "p75": p75,
            "p90": p90,
            "p95": p95
        ]
        
        if let encoded = try? JSONEncoder().encode(data) {
            userDefaults.set(encoded, forKey: calibrationKey)
            print("💾 Baseline saved to UserDefaults")
        }
    }
    
    private func loadFromStorage() {
        guard let data = userDefaults.data(forKey: calibrationKey),
              let decoded = try? JSONDecoder().decode([String: Float].self, from: data) else {
            print("ℹ️ No previous calibration found")
            return
        }
        
        mean = decoded["mean"] ?? 0
        std = decoded["std"] ?? 0
        median = decoded["median"] ?? 0
        p10 = decoded["p10"] ?? 0
        p25 = decoded["p25"] ?? 0
        p50 = decoded["p50"] ?? 0
        p75 = decoded["p75"] ?? 0
        p90 = decoded["p90"] ?? 0
        p95 = decoded["p95"] ?? 0
        
        if isCalibrated {
            print("✅ Loaded existing calibration:")
            print("   Mean: \(String(format: "%.3f", mean)), Std: \(String(format: "%.3f", std))")
        }
    }
    
    /// Reset calibration (for recalibration)
    func reset() {
        userDefaults.removeObject(forKey: calibrationKey)
        mean = 0
        std = 0
        median = 0
        p10 = 0; p25 = 0; p50 = 0; p75 = 0; p90 = 0; p95 = 0
        print("🔄 Baseline reset - recalibration required")
    }
    
    // MARK: - Statistical Helpers
    private func calculateMean(_ values: [Float]) -> Float {
        guard !values.isEmpty else { return 0 }
        return values.reduce(0, +) / Float(values.count)
    }
    
    private func calculateStandardDeviation(_ values: [Float], mean: Float) -> Float {
        guard values.count > 1 else { return 0 }
        let variance = values.map { pow($0 - mean, 2) }.reduce(0, +) / Float(values.count - 1)
        return sqrt(variance)
    }
    
    private func percentile(_ sortedValues: [Float], percent: Float) -> Float {
        guard !sortedValues.isEmpty else { return 0 }
        let index = Int(percent * Float(sortedValues.count - 1))
        return sortedValues[index]
    }
    
    // MARK: - Debug Info
    func printDebugInfo() {
        print("📊 Baseline Stats:")
        print("   Calibrated: \(isCalibrated)")
        print("   Mean: \(String(format: "%.3f", mean))")
        print("   Std: \(String(format: "%.3f", std))")
        print("   Median: \(String(format: "%.3f", median))")
        print("   Range: P10=\(String(format: "%.3f", p10)), P90=\(String(format: "%.3f", p90))")
    }
}