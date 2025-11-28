//
//  ActivityRecognizer.swift
//  UsersData
//
//  Created by Ri on 03/11/25.
//


// ActivityRecognizer.swift
import Foundation

class ActivityRecognizer {
    
    // MARK: - Properties
    private let baseline = BaselineStats()
    
    // Three sliding windows
    private var shortWindow: [AccelSample] = []      // 5 samples - change detection
    private var mediumWindow: [AccelSample] = []     // 20 samples - main classification
    private var longWindow: [AccelSample] = []       // 60 samples - context analysis
    
    // Window sizes
    private let shortWindowSize = 5
    private let mediumWindowSize = 20
    private let longWindowSize = 60
    
    // Calibration
    private var calibrationSamples: [AccelSample] = []
    private let calibrationRequired = 100
    
    // Activity tracking
    private var currentActivity: ActivityType = .calibrating
    private var currentConfidence: Int = 0
    private var activityHistory: [ActivityType] = []
    private var previousShortFeatures: ActivityFeatures?
    
    // Confirmation tracking (require 2-3 consecutive detections before changing)
    private var pendingActivity: ActivityType?
    private var pendingActivityCount: Int = 0
    private let confirmationThreshold = 2
    
    // MARK: - Initialization
    init() {
        // Check if already calibrated
        if baseline.isCalibrated {
            currentActivity = .ready
            print("✅ ActivityRecognizer initialized with existing calibration")
            baseline.printDebugInfo()
        } else {
            currentActivity = .calibrating
            print("⏳ ActivityRecognizer requires calibration (100 samples)")
        }
    }
    
    // MARK: - Main Processing Function
    /// Process a new accelerometer sample and return activity result
    func processSample(_ sample: AccelSample) -> ActivityResult {
        
        // --- CALIBRATION PHASE ---
        if !baseline.isCalibrated {
            calibrationSamples.append(sample)
            
            if calibrationSamples.count >= calibrationRequired {
                let success = baseline.calibrate(samples: calibrationSamples)
                if success {
                    currentActivity = .ready
                    print("✅ Calibration complete! Ready to recognize activities.")
                }
            }
            
            let progress = min(100, (calibrationSamples.count * 100) / calibrationRequired)
            return ActivityResult(
                activity: .calibrating,
                confidence: 0,
                activityChanged: false,
                sampleCount: calibrationSamples.count,
                calibrationProgress: progress
            )
        }
        
        // --- ADD SAMPLE TO WINDOWS ---
        shortWindow.append(sample)
        mediumWindow.append(sample)
        longWindow.append(sample)
        
        // Maintain window sizes
        if shortWindow.count > shortWindowSize {
            shortWindow.removeFirst()
        }
        if mediumWindow.count > mediumWindowSize {
            mediumWindow.removeFirst()
        }
        if longWindow.count > longWindowSize {
            longWindow.removeFirst()
        }
        
        // --- WAIT UNTIL WINDOWS ARE FULL ---
        guard mediumWindow.count == mediumWindowSize else {
            return ActivityResult(
                activity: .ready,
                confidence: 0,
                activityChanged: false,
                sampleCount: mediumWindow.count,
                calibrationProgress: 100
            )
        }
        
        // --- EXTRACT FEATURES FROM ALL WINDOWS ---
        let shortFeatures = FeatureExtractor.extractFeatures(from: shortWindow, windowType: .short)
        let mediumFeatures = FeatureExtractor.extractFeatures(from: mediumWindow, windowType: .medium)
        let longFeatures = FeatureExtractor.extractFeatures(from: longWindow, windowType: .long)
        
        // --- SHORT WINDOW: CHANGE DETECTION ---
        let changeDetected = detectChange(current: shortFeatures, previous: previousShortFeatures)
        previousShortFeatures = shortFeatures
        
        // --- MEDIUM WINDOW: PRIMARY CLASSIFICATION ---
        let classification = classifyActivity(features: mediumFeatures)
        
        // --- LONG WINDOW: CONTEXT ANALYSIS ---
        let contextAnalysis = analyzeLongWindowContext()
        
        // --- DECISION FUSION ---
        var finalActivity = classification.activity
        var finalConfidence = classification.confidence
        
        // Apply short-window adjustment
        if changeDetected {
            finalConfidence = Int(Float(finalConfidence) * 0.85)
            print("⚡ Change detected - reduced confidence")
        }
        
        // Apply long-window context adjustment
        if let dominant = contextAnalysis.dominantActivity {
            if finalActivity == dominant {
                finalConfidence = min(100, finalConfidence + 10)
            } else {
                finalConfidence = Int(Float(finalConfidence) * 0.9)
            }
        }
        
        // --- CONFIRMATION LOGIC ---
        // Require multiple consecutive detections before changing activity
        let activityChanged: Bool
        
        if finalActivity == currentActivity {
            // Same activity - reset pending
            pendingActivity = nil
            pendingActivityCount = 0
            activityChanged = false
        } else {
            // Different activity detected
            if pendingActivity == finalActivity {
                pendingActivityCount += 1
            } else {
                pendingActivity = finalActivity
                pendingActivityCount = 1
            }
            
            // Confirm activity change if threshold met
            if pendingActivityCount >= confirmationThreshold {
                print("🔄 Activity changed: \(currentActivity.rawValue) → \(finalActivity.rawValue)")
                currentActivity = finalActivity
                currentConfidence = finalConfidence
                activityChanged = true
                pendingActivity = nil
                pendingActivityCount = 0
            } else {
                // Still pending confirmation
                activityChanged = false
                finalActivity = currentActivity  // Keep current activity
                finalConfidence = currentConfidence
            }
        }
        
        // Update history
        activityHistory.append(currentActivity)
        if activityHistory.count > longWindowSize {
            activityHistory.removeFirst()
        }
        
        return ActivityResult(
            activity: currentActivity,
            confidence: currentConfidence,
            activityChanged: activityChanged,
            sampleCount: mediumWindow.count,
            calibrationProgress: 100
        )
    }
    
    // MARK: - Change Detection (Short Window)
    private func detectChange(current: ActivityFeatures, previous: ActivityFeatures?) -> Bool {
        guard let prev = previous else { return false }
        
        let stdChange = abs(current.std - prev.std)
        let meanChange = abs(current.mean - prev.mean)
        let madChange = abs(current.mad - prev.mad)
        
        // Thresholds based on baseline
        let stdThreshold = baseline.std * 0.5
        let meanThreshold = baseline.mean * 0.1
        let madThreshold = baseline.std * 0.3
        
        return stdChange > stdThreshold || meanChange > meanThreshold || madChange > madThreshold
    }
    
    // MARK: - Activity Classification (Medium Window)
    private func classifyActivity(features: ActivityFeatures) -> ClassificationResult {
        
        // Calculate ratios relative to baseline
        let stdRatio = baseline.std > 0 ? features.std / baseline.std : 0
        let meanRatio = baseline.mean > 0 ? features.mean / baseline.mean : 0
        
        var detectedActivity: ActivityType = .unknown
        var confidence: Int = 50
        
        // --- RULE 1: STILL ---
        if features.mean < baseline.mean * 1.5 &&
           features.std < baseline.std * 2.0 &&
           features.mad < baseline.mean * 0.5 {
            detectedActivity = .still
            confidence = 80
            
            // Boost confidence if very stable
            if features.std < baseline.std * 1.2 {
                confidence = 95
            }
        }
        
        // --- RULE 2: RUNNING ---
        else if stdRatio > 8.0 &&
                features.peakRegularity > 0.45 &&
                features.peaks > 10 &&
                features.mean > baseline.mean * 3.0 {
            detectedActivity = .running
            confidence = 85
            
            // Boost if very strong pattern
            if features.peakRegularity > 0.6 && stdRatio > 12.0 {
                confidence = 95
            }
        }
        
        // --- RULE 3: WALKING ---
        else if stdRatio >= 1.8 && stdRatio <= 15.0 {
            
            let hasGoodRegularity = features.peakRegularity > 0.35 && features.peaks >= 3
            let hasRhythm = features.autocorr > 0.15
            let hasStrongPattern = features.peakRegularity > 0.5
            let hasMovement = features.zeroCrossings >= 6
            
            if hasGoodRegularity || hasRhythm || hasStrongPattern || hasMovement {
                detectedActivity = .walking
                confidence = 75
                
                // Boost confidence with multiple indicators
                var indicators = 0
                if hasGoodRegularity { indicators += 1 }
                if hasRhythm { indicators += 1 }
                if hasStrongPattern { indicators += 1 }
                if hasMovement { indicators += 1 }
                
                confidence += (indicators * 5)
                confidence = min(95, confidence)
            }
        }
        
        // --- RULE 4: IN_VEHICLE ---
        else if stdRatio >= 2.5 && stdRatio <= 20.0 &&
                features.entropy > 2.5 &&
                features.autocorr < 0.25 &&
                features.peakRegularity < 0.25 {
            detectedActivity = .inVehicle
            confidence = 80
            
            // Boost if entropy is very high
            if features.entropy > 3.0 {
                confidence = 90
            }
        }
        
        // --- RULE 5: ACTIVE (general movement) ---
        else if stdRatio > 2.0 {
            detectedActivity = .active
            confidence = 60
        }
        
        // --- FALLBACK: UNKNOWN ---
        else {
            detectedActivity = .unknown
            confidence = 40
        }
        
        return ClassificationResult(activity: detectedActivity, confidence: confidence)
    }
    
    // MARK: - Long Window Context Analysis
    private struct ContextAnalysis {
        let dominantActivity: ActivityType?
        let dominantPercentage: Float
        let stability: Float
    }
    
    private func analyzeLongWindowContext() -> ContextAnalysis {
        guard activityHistory.count >= 10 else {
            return ContextAnalysis(dominantActivity: nil, dominantPercentage: 0, stability: 0)
        }
        
        // Count activity occurrences
        var activityCounts: [ActivityType: Int] = [:]
        for activity in activityHistory {
            activityCounts[activity, default: 0] += 1
        }
        
        // Find dominant activity
        let dominant = activityCounts.max(by: { $0.value < $1.value })
        let dominantActivity = dominant?.key
        let dominantCount = dominant?.value ?? 0
        let dominantPercentage = Float(dominantCount) / Float(activityHistory.count)
        
        // Calculate stability (how often activity changes)
        var changes = 0
        for i in 1..<activityHistory.count {
            if activityHistory[i] != activityHistory[i - 1] {
                changes += 1
            }
        }
        let stability = 1.0 - (Float(changes) / Float(activityHistory.count))
        
        return ContextAnalysis(
            dominantActivity: dominantActivity,
            dominantPercentage: dominantPercentage,
            stability: stability
        )
    }
    
    // MARK: - Public Utilities
    
    /// Get current state
    func getCurrentState() -> (activity: ActivityType, confidence: Int, isCalibrated: Bool) {
        return (currentActivity, currentConfidence, baseline.isCalibrated)
    }
    
    /// Reset calibration
    func resetCalibration() {
        baseline.reset()
        calibrationSamples.removeAll()
        currentActivity = .calibrating
        currentConfidence = 0
        print("🔄 Calibration reset")
    }
    
    /// Debug info
    func printDebugInfo() {
        print("📊 ActivityRecognizer State:")
        print("   Current Activity: \(currentActivity.rawValue)")
        print("   Confidence: \(currentConfidence)%")
        print("   Windows: Short=\(shortWindow.count), Medium=\(mediumWindow.count), Long=\(longWindow.count)")
        print("   Calibrated: \(baseline.isCalibrated)")
        if let pending = pendingActivity {
            print("   Pending: \(pending.rawValue) (\(pendingActivityCount)/\(confirmationThreshold))")
        }
    }
}