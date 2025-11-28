//
//  FeatureExtractor.swift
//  UsersData
//
//  Created by Ri on 03/11/25.
//


// FeatureExtractor.swift
import Foundation
import Accelerate

class FeatureExtractor {
    
    // MARK: - Extract Features from Sample Window
    /// Extracts 19 statistical features from a window of accelerometer samples
    static func extractFeatures(from samples: [AccelSample], windowType: WindowType) -> ActivityFeatures {
        guard !samples.isEmpty else {
            return ActivityFeatures.empty()
        }
        
        // Extract magnitudes
        let magnitudes = samples.map { $0.magnitude }
        
        // Basic statistics
        let mean = calculateMean(magnitudes)
        let std = calculateStandardDeviation(magnitudes, mean: mean)
        let median = calculateMedian(magnitudes)
        let min = magnitudes.min() ?? 0
        let max = magnitudes.max() ?? 0
        
        // Variation measures
        let cv = mean > 0 ? std / mean : 0  // Coefficient of variation
        let range = max - min
        let mad = calculateMAD(magnitudes, mean: mean)
        
        // Pattern detection
        let peaks = countPeaks(magnitudes)
        let frequency = Float(peaks) / Float(samples.count)
        let peakRegularity = calculatePeakRegularity(magnitudes)
        let iqr = calculateIQR(magnitudes)
        let zeroCrossings = countZeroCrossings(magnitudes, mean: mean)
        
        // Advanced features (only for medium/long windows)
        var entropy: Float = 0
        var autocorr: Float = 0
        var trend: Float = 0
        var variance: Float = 0
        
        if windowType == .medium || windowType == .long {
            entropy = calculateEntropy(magnitudes)
            autocorr = calculateAutocorrelation(magnitudes, lag: 1)
            trend = calculateTrend(magnitudes)
            variance = std * std
        }
        
        // Short-window specific features
        var roc: Float = 0
        var acceleration: Float = 0
        
        if windowType == .short {
            roc = calculateRateOfChange(magnitudes)
            acceleration = calculateAcceleration(magnitudes)
        }
        
        return ActivityFeatures(
            mean: mean,
            std: std,
            median: median,
            min: min,
            max: max,
            cv: cv,
            range: range,
            mad: mad,
            peaks: peaks,
            frequency: frequency,
            peakRegularity: peakRegularity,
            iqr: iqr,
            zeroCrossings: zeroCrossings,
            entropy: entropy,
            autocorr: autocorr,
            trend: trend,
            variance: variance,
            roc: roc,
            acceleration: acceleration
        )
    }
    
    // MARK: - Basic Statistics
    
    private static func calculateMean(_ values: [Float]) -> Float {
        guard !values.isEmpty else { return 0 }
        return values.reduce(0, +) / Float(values.count)
    }
    
    private static func calculateStandardDeviation(_ values: [Float], mean: Float) -> Float {
        guard values.count > 1 else { return 0 }
        let variance = values.map { pow($0 - mean, 2) }.reduce(0, +) / Float(values.count - 1)
        return sqrt(variance)
    }
    
    private static func calculateMedian(_ values: [Float]) -> Float {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let count = sorted.count
        
        if count % 2 == 0 {
            return (sorted[count / 2 - 1] + sorted[count / 2]) / 2
        } else {
            return sorted[count / 2]
        }
    }
    
    // MARK: - Variation Measures
    
    /// Mean Absolute Difference - measures smoothness vs jitter
    private static func calculateMAD(_ values: [Float], mean: Float) -> Float {
        guard !values.isEmpty else { return 0 }
        let absoluteDifferences = values.map { abs($0 - mean) }
        return absoluteDifferences.reduce(0, +) / Float(values.count)
    }
    
    /// Interquartile Range - spread of middle 50%
    private static func calculateIQR(_ values: [Float]) -> Float {
        guard values.count >= 4 else { return 0 }
        let sorted = values.sorted()
        let q1Index = sorted.count / 4
        let q3Index = (sorted.count * 3) / 4
        return sorted[q3Index] - sorted[q1Index]
    }
    
    // MARK: - Pattern Detection
    
    /// Count local maxima (peaks) - indicates steps or repetitive motion
    private static func countPeaks(_ values: [Float]) -> Int {
        guard values.count >= 3 else { return 0 }
        
        var peakCount = 0
        for i in 1..<(values.count - 1) {
            if values[i] > values[i - 1] && values[i] > values[i + 1] {
                peakCount += 1
            }
        }
        return peakCount
    }
    
    /// Peak regularity - how evenly spaced peaks are (0 = random, 1 = perfectly regular)
    private static func calculatePeakRegularity(_ values: [Float]) -> Float {
        guard values.count >= 3 else { return 0 }
        
        // Find peak positions
        var peakPositions: [Int] = []
        for i in 1..<(values.count - 1) {
            if values[i] > values[i - 1] && values[i] > values[i + 1] {
                peakPositions.append(i)
            }
        }
        
        guard peakPositions.count >= 2 else { return 0 }
        
        // Calculate intervals between peaks
        var intervals: [Int] = []
        for i in 1..<peakPositions.count {
            intervals.append(peakPositions[i] - peakPositions[i - 1])
        }
        
        // Regularity = 1 - (std of intervals / mean of intervals)
        let meanInterval = Float(intervals.reduce(0, +)) / Float(intervals.count)
        guard meanInterval > 0 else { return 0 }
        
        let variance = intervals.map { Float($0) }.map { pow($0 - meanInterval, 2) }.reduce(0, +) / Float(intervals.count)
        let stdInterval = sqrt(variance)
        
        let regularity = max(0, 1 - (stdInterval / meanInterval))
        return regularity
    }
    
    /// Zero crossings - how often signal crosses the mean
    private static func countZeroCrossings(_ values: [Float], mean: Float) -> Int {
        guard values.count >= 2 else { return 0 }
        
        var crossings = 0
        for i in 1..<values.count {
            let prev = values[i - 1] - mean
            let curr = values[i] - mean
            if (prev > 0 && curr < 0) || (prev < 0 && curr > 0) {
                crossings += 1
            }
        }
        return crossings
    }
    
    // MARK: - Advanced Features
    
    /// Entropy - measures randomness/chaos in the signal
    private static func calculateEntropy(_ values: [Float]) -> Float {
        guard values.count > 1 else { return 0 }
        
        // Create histogram with 10 bins
        let binCount = 10
        let minVal = values.min() ?? 0
        let maxVal = values.max() ?? 0
        let range = maxVal - minVal
        
        guard range > 0 else { return 0 }
        
        var bins = Array(repeating: 0, count: binCount)
        
        for value in values {
            let binIndex = min(Int((value - minVal) / range * Float(binCount - 1)), binCount - 1)
            bins[binIndex] += 1
        }
        
        // Calculate entropy: -Σ(p * log2(p))
        var entropy: Float = 0
        let total = Float(values.count)
        
        for count in bins {
            if count > 0 {
                let p = Float(count) / total
                entropy -= p * log2(p)
            }
        }
        
        return entropy
    }
    
    /// Autocorrelation - measures rhythmic/periodic patterns
    private static func calculateAutocorrelation(_ values: [Float], lag: Int) -> Float {
        guard values.count > lag else { return 0 }
        
        let mean = calculateMean(values)
        
        var numerator: Float = 0
        var denominator: Float = 0
        
        for i in 0..<(values.count - lag) {
            numerator += (values[i] - mean) * (values[i + lag] - mean)
        }
        
        for i in 0..<values.count {
            denominator += pow(values[i] - mean, 2)
        }
        
        guard denominator > 0 else { return 0 }
        return numerator / denominator
    }
    
    /// Trend - linear slope (positive = accelerating, negative = decelerating)
    private static func calculateTrend(_ values: [Float]) -> Float {
        guard values.count >= 2 else { return 0 }
        
        let n = Float(values.count)
        let xMean = (n - 1) / 2  // Mean of indices (0, 1, 2, ...)
        let yMean = calculateMean(values)
        
        var numerator: Float = 0
        var denominator: Float = 0
        
        for i in 0..<values.count {
            let x = Float(i)
            numerator += (x - xMean) * (values[i] - yMean)
            denominator += pow(x - xMean, 2)
        }
        
        guard denominator > 0 else { return 0 }
        return numerator / denominator  // Slope
    }
    
    // MARK: - Short Window Features
    
    /// Rate of change - first derivative
    private static func calculateRateOfChange(_ values: [Float]) -> Float {
        guard values.count >= 2 else { return 0 }
        
        var changes: [Float] = []
        for i in 1..<values.count {
            changes.append(values[i] - values[i - 1])
        }
        
        return calculateMean(changes.map { abs($0) })
    }
    
    /// Acceleration - second derivative (change of change)
    private static func calculateAcceleration(_ values: [Float]) -> Float {
        guard values.count >= 3 else { return 0 }
        
        var accelerations: [Float] = []
        for i in 2..<values.count {
            let firstDiff1 = values[i] - values[i - 1]
            let firstDiff2 = values[i - 1] - values[i - 2]
            accelerations.append(firstDiff1 - firstDiff2)
        }
        
        return calculateMean(accelerations.map { abs($0) })
    }
}

// MARK: - Window Type Enum
enum WindowType {
    case short   // 5 samples
    case medium  // 20 samples
    case long    // 60 samples
}