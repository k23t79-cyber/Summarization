//
//  SensorManager.swift
//  UsersData
//
//  Gyroscope and Accelerometer with Max Value Tracking
//

import Foundation
import CoreMotion
import Combine

class SensorManager: ObservableObject {
    static let shared = SensorManager()
    
    private let motionManager = CMMotionManager()
    
    // Current sensor data
    @Published var currentGyroscope: (x: Double, y: Double, z: Double) = (0, 0, 0)
    @Published var currentAccelerometer: (x: Double, y: Double, z: Double) = (0, 0, 0)
    
    // Max absolute values for accelerometer (reset every second)
    private var maxAccelX: Double = 0.0
    private var maxAccelY: Double = 0.0
    private var maxAccelZ: Double = 0.0
    
    // Timer for resetting max values every second
    private var resetTimer: Timer?
    
    private init() {
        setupMotionManager()
    }
    
    private func setupMotionManager() {
        motionManager.gyroUpdateInterval = 0.1      // 10 Hz for gyroscope
        motionManager.accelerometerUpdateInterval = 0.01  // 100 Hz for accelerometer (to catch max values)
    }
    
    func startTracking() {
        // Start Gyroscope
        if motionManager.isGyroAvailable {
            motionManager.startGyroUpdates(to: .main) { [weak self] data, error in
                guard let data = data, error == nil else { return }
                self?.currentGyroscope = (
                    data.rotationRate.x,
                    data.rotationRate.y,
                    data.rotationRate.z
                )
            }
            print("✅ Gyroscope tracking started")
        }
        
        // Start Accelerometer with max value tracking
        if motionManager.isAccelerometerAvailable {
            motionManager.startAccelerometerUpdates(to: .main) { [weak self] data, error in
                guard let self = self, let data = data, error == nil else { return }
                
                // Get absolute values (remove negative sign)
                let absX = abs(data.acceleration.x)
                let absY = abs(data.acceleration.y)
                let absZ = abs(data.acceleration.z)
                
                // Update max values
                self.maxAccelX = max(self.maxAccelX, absX)
                self.maxAccelY = max(self.maxAccelY, absY)
                self.maxAccelZ = max(self.maxAccelZ, absZ)
                
                // Update current values (with max)
                self.currentAccelerometer = (self.maxAccelX, self.maxAccelY, self.maxAccelZ)
            }
            print("✅ Accelerometer tracking started (max absolute values per second)")
        }
        
        // Start timer to reset max values every second
        resetTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.resetMaxAccelerometerValues()
        }
    }
    
    func stopTracking() {
        motionManager.stopGyroUpdates()
        motionManager.stopAccelerometerUpdates()
        resetTimer?.invalidate()
        resetTimer = nil
        print("✅ Sensor tracking stopped")
    }
    
    // Reset max accelerometer values every second
    private func resetMaxAccelerometerValues() {
        // Store current max values before reset (for data collection)
        let previousMax = (x: maxAccelX, y: maxAccelY, z: maxAccelZ)
        
        // Reset for next second
        maxAccelX = 0.0
        maxAccelY = 0.0
        maxAccelZ = 0.0
        
        // Log if needed
        if previousMax.x > 0 || previousMax.y > 0 || previousMax.z > 0 {
            print("📊 Accel max values (1s): X:\(String(format: "%.3f", previousMax.x)), Y:\(String(format: "%.3f", previousMax.y)), Z:\(String(format: "%.3f", previousMax.z))")
        }
    }
    
    // Get current gyroscope data for snapshot
    func getGyroscopeForSnapshot() -> (x: Double, y: Double, z: Double, formatted: String) {
        let formatted = String(format: "%.3f,%.3f,%.3f",
                              currentGyroscope.x,
                              currentGyroscope.y,
                              currentGyroscope.z)
        return (currentGyroscope.x, currentGyroscope.y, currentGyroscope.z, formatted)
    }
    
    // Get current accelerometer max values for snapshot
    func getAccelerometerForSnapshot() -> (x: Double, y: Double, z: Double) {
        return currentAccelerometer
    }
}
