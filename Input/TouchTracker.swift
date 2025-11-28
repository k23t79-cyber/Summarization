// TouchTracker.swift
// Complete touch and zoom tracking for existing app
import SwiftUI
import Combine

class TouchTracker: ObservableObject {
    static let shared = TouchTracker()
    
    // Published properties for real-time tracking
    @Published var count: Int = 0
    @Published var position: CGPoint = .zero
    @Published var area: Double = 0
    @Published var direction: String = ""
    @Published var zoomAction: String = "None"
    
    // Internal tracking for current second's data
    private var currentSecondData = TouchData()
    private var lastResetTime = Date()
    
    // Zoom tracking
    private var initialScale: CGFloat = 1.0
    private var currentScale: CGFloat = 1.0
    private var isZooming = false
    
    struct TouchData {
        var count: Int = 0
        var position: CGPoint = .zero
        var area: Double = 0
        var direction: String = ""
        var zoom: String = ""
    }
    
    private init() {
        print("🔧 TouchTracker initialized")
    }
    
    // MARK: - Touch Recording
    
    func recordTouch(at location: CGPoint) {
        currentSecondData.count += 1
        currentSecondData.position = location
        
        // Update published properties for real-time UI
        count = currentSecondData.count
        position = currentSecondData.position
        
        // Estimate touch area (simple approximation)
        currentSecondData.area = 15.0
        area = currentSecondData.area
    }
    
    // MARK: - Swipe Direction Detection
    
    func determineSwipeDirection(start: CGPoint, end: CGPoint) -> String {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let distance = sqrt(dx * dx + dy * dy)
        
        // If movement is too small, consider it a tap
        if distance < 30 {
            return "Tap"
        }
        
        // Determine primary direction
        let angle = atan2(dy, dx) * 180 / .pi
        
        if angle >= -45 && angle < 45 {
            return "Swipe Right"
        } else if angle >= 45 && angle < 135 {
            return "Swipe Down"
        } else if angle >= -135 && angle < -45 {
            return "Swipe Up"
        } else {
            return "Swipe Left"
        }
    }
    
    func recordSwipe(direction: String) {
        currentSecondData.direction = direction
        self.direction = direction
        print("👆 Swipe detected: \(direction)")
    }
    
    // MARK: - Zoom/Magnification Tracking
    
    func recordMagnification(scale: CGFloat) {
        if !isZooming {
            // First time this gesture started
            isZooming = true
            initialScale = scale
            currentScale = scale
        } else {
            currentScale = scale
        }
        
        // Determine zoom action based on scale
        let zoomThreshold: CGFloat = 0.1
        
        if currentScale > initialScale + zoomThreshold {
            currentSecondData.zoom = "Zoom In"
            zoomAction = "Zoom In"
            print("🔍 ZOOM IN - scale: \(currentScale)")
        } else if currentScale < initialScale - zoomThreshold {
            currentSecondData.zoom = "Zoom Out"
            zoomAction = "Zoom Out"
            print("🔍 ZOOM OUT - scale: \(currentScale)")
        }
    }
    
    func endMagnification() {
        isZooming = false
        initialScale = 1.0
        currentScale = 1.0
        
        // Don't reset zoom action immediately - let snapshot capture it
        // It will be reset in resetForNextSecond()
        print("🔍 Zoom gesture ended - action: \(currentSecondData.zoom)")
    }
    
    // MARK: - Data Retrieval
    
    func getCurrentSecondData() -> TouchData {
        return currentSecondData
    }
    
    // MARK: - Reset for Next Second
    
    func resetForNextSecond() {
        // Clear all data for the next second's snapshot
        currentSecondData = TouchData()
        
        // Update published properties
        count = 0
        position = .zero
        area = 0
        direction = ""
        zoomAction = "None"
        
        lastResetTime = Date()
    }
}
