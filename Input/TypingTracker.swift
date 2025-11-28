// TypingTracker.swift
// Enhanced typing speed tracking with proper WPM calculation
import Foundation
import Combine

class TypingTracker: ObservableObject {
    
    static let shared = TypingTracker()
    @Published var currentSpeed: Int = 0
    @Published var currentWPM: Int = 0
    @Published var wordsTyped: Int = 0
    @Published var isTyping: Bool = false
    
    private var sessionStartTime: Date?
    private var lastKeypressTime: Date?
    private var keyPressTimestamps: [Date] = []
    private var totalCharacters: Int = 0
    private var totalWords: Int = 0
    
    private let windowDuration: TimeInterval = 60.0 // 60 seconds rolling window
    private let typingStopThreshold: TimeInterval = 3.0 // 3 seconds of inactivity = stopped typing
    
    private var cleanupTimer: Timer?
    private var inactivityTimer: Timer?
    
    private init() {
        print("⌨️ TypingTracker initialized - WPM Mode")
        
        // Start cleanup timer (remove old timestamps every 5 seconds)
        cleanupTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
            self?.cleanup()
        }
    }
    
    deinit {
        cleanupTimer?.invalidate()
        inactivityTimer?.invalidate()
    }
    
    // MARK: - Record Key Press (Character typed)
    
    func recordKeyPress() {
        let now = Date()
        
        // Initialize session on first keypress (don't reset if already started)
        if sessionStartTime == nil {
            sessionStartTime = now
            totalCharacters = 0  // Reset on new session
            totalWords = 0
            print("⌨️ Typing session started!")
        }
        
        keyPressTimestamps.append(now)
        totalCharacters += 1
        lastKeypressTime = now
        isTyping = true
        
        // Calculate WPM
        calculateWPM()
        
        // Reset inactivity timer
        resetInactivityTimer()
        
        // Debug log every 10 keypresses
        if totalCharacters % 10 == 0 {
            printStats()
        }
    }
    
    // MARK: - Record Word Completion (Space/Enter pressed)
    
    func recordWordCompleted() {
        totalWords += 1
        recordKeyPress() // Also count as keypress
        print("⌨️ Word completed! Total words: \(totalWords)")
    }
    
    // MARK: - Calculate WPM (Words Per Minute)
    
    private func calculateWPM() {
        guard let startTime = sessionStartTime else {
            currentWPM = 0
            return
        }
        
        let now = Date()
        let elapsedSeconds = now.timeIntervalSince(startTime)
        
        // Method 1: Based on actual word count (if tracking words)
        if totalWords > 0 {
            let elapsedMinutes = elapsedSeconds / 60.0
            if elapsedMinutes > 0 {
                currentWPM = Int(Double(totalWords) / elapsedMinutes)
            }
        } else {
            // Method 2: Based on character count (standard: 5 chars = 1 word)
            let words = Double(totalCharacters) / 5.0
            let elapsedMinutes = elapsedSeconds / 60.0
            
            if elapsedMinutes > 0 {
                currentWPM = Int(words / elapsedMinutes)
            } else if elapsedSeconds > 0 {
                // For very short durations, extrapolate
                let wps = words / elapsedSeconds
                currentWPM = Int(wps * 60.0)
            }
        }
        
        // Alternative: Rolling 60-second window calculation
        let cutoffTime = now.addingTimeInterval(-windowDuration)
        let recentKeypresses = keyPressTimestamps.filter { $0 >= cutoffTime }
        
        if recentKeypresses.count > 0 {
            let windowWords = Double(recentKeypresses.count) / 5.0
            let rollingWPM = Int(windowWords) // Already per 60 seconds
            
            // Use rolling average if session is longer than 60 seconds
            if elapsedSeconds > windowDuration {
                currentWPM = rollingWPM
            }
        }
        
        wordsTyped = totalWords > 0 ? totalWords : Int(Double(totalCharacters) / 5.0)
    }
    
    // MARK: - Inactivity Detection
    
    private func resetInactivityTimer() {
        inactivityTimer?.invalidate()
        
        inactivityTimer = Timer.scheduledTimer(withTimeInterval: typingStopThreshold, repeats: false) { [weak self] _ in
            self?.handleTypingStopped()
        }
    }
    
    private func handleTypingStopped() {
        isTyping = false
        print("⌨️ User stopped typing")
        printFinalStats()
        
        // Don't reset completely - keep the session data for display
        // Only clear when explicitly reset() is called
    }
    
    // MARK: - Cleanup Old Timestamps
    
    private func cleanup() {
        let cutoffTime = Date().addingTimeInterval(-windowDuration)
        keyPressTimestamps = keyPressTimestamps.filter { $0 >= cutoffTime }
    }
    
    // MARK: - Reset Session
    
    func reset() {
        sessionStartTime = nil
        lastKeypressTime = nil
        keyPressTimestamps.removeAll()
        totalCharacters = 0
        totalWords = 0
        currentWPM = 0
        wordsTyped = 0
        isTyping = false
        
        inactivityTimer?.invalidate()
        
        print("⌨️ TypingTracker reset - Ready for new session")
    }
    
    // MARK: - Session Data Export
    
    func getSessionData() -> [String: Any] {
        guard let startTime = sessionStartTime else {
            return [:]
        }
        
        let duration = Date().timeIntervalSince(startTime)
        
        return [
            "wpm": currentWPM,
            "words_typed": wordsTyped,
            "total_characters": totalCharacters,
            "duration_seconds": Int(duration),
            "start_time": ISO8601DateFormatter().string(from: startTime),
            "is_typing": isTyping
        ]
    }
    
    // MARK: - Export to CSV Format
    
    func exportToCSV() -> String {
        let data = getSessionData()
        
        let headers = "Timestamp,WPM,Words,Characters,Duration (s)"
        let timestamp = ISO8601DateFormatter().string(from: Date())
        let row = "\(timestamp),\(data["wpm"] ?? 0),\(data["words_typed"] ?? 0),\(data["total_characters"] ?? 0),\(data["duration_seconds"] ?? 0)"
        
        return "\(headers)\n\(row)"
    }
    
    // MARK: - Debug Logging
    
    private func printStats() {
        print("⌨️ ===== TYPING STATUS =====")
        print("⌨️ WPM: \(currentWPM)")
        print("⌨️ Words: \(wordsTyped)")
        print("⌨️ Characters: \(totalCharacters)")
        print("⌨️ Keys in window: \(keyPressTimestamps.count)")
        print("⌨️ Is Typing: \(isTyping)")
        print("⌨️ ==========================")
    }
    
    private func printFinalStats() {
        guard let startTime = sessionStartTime else { return }
        
        let duration = Date().timeIntervalSince(startTime)
        
        print("⌨️ ===== SESSION COMPLETE =====")
        print("⌨️ Final WPM: \(currentWPM)")
        print("⌨️ Total Words: \(wordsTyped)")
        print("⌨️ Total Characters: \(totalCharacters)")
        print("⌨️ Duration: \(Int(duration)) seconds")
        print("⌨️ ==============================")
    }
}

// MARK: - Usage in TextField

extension TypingTracker {
    /// Call this from your TextField's onChange modifier
    func trackTyping(newValue: String, oldValue: String) {
        // Detect if characters were added
        if newValue.count > oldValue.count {
            let addedChars = newValue.count - oldValue.count
            
            // Record keypresses
            for _ in 0..<addedChars {
                recordKeyPress()
            }
            
            // Check if a word was completed (space or punctuation added)
            if let lastChar = newValue.last, lastChar.isWhitespace || lastChar.isPunctuation {
                recordWordCompleted()
            }
        } else if newValue.count < oldValue.count {
            // Character(s) deleted - still count as keypress activity
            recordKeyPress()
        }
    }
}
