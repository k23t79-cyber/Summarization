//
//  FileLogger.swift
//  UsersData
//
//  Logs to both Xcode console and a file for Terminal viewing
//

import Foundation

class FileLogger {
    static let shared = FileLogger()
    private var fileHandle: FileHandle?
    private let logFilePath: String
    
    private init() {
        // Create log file in Documents directory
        let documentsPath = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let logFile = documentsPath.appendingPathComponent("usersdata.log")
        logFilePath = logFile.path
        
        // Create file if it doesn't exist
        if !FileManager.default.fileExists(atPath: logFilePath) {
            FileManager.default.createFile(atPath: logFilePath, contents: nil)
        }
        
        // Open file handle
        fileHandle = FileHandle(forWritingAtPath: logFilePath)
        fileHandle?.seekToEndOfFile()
        
        // Print path so you can tail it
        let message = """
        
        ============================================================
        📝 FILE LOGGING ENABLED
        ============================================================
        📁 Log file location:
        \(logFilePath)
        
        📝 To view in Terminal, copy and run this command:
        
        tail -f '\(logFilePath)'
        
        ============================================================
        
        """
        print(message)
        
        // Write to file too
        if let data = message.data(using: .utf8) {
            fileHandle?.write(data)
        }
    }
    
    func log(_ message: String) {
        let timestamp = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        let logMessage = "[\(timestamp)] \(message)\n"
        
        // Print to Xcode console
        print(message)
        
        // Write to file
        if let data = logMessage.data(using: .utf8) {
            fileHandle?.write(data)
        }
    }
    
    func getLogPath() -> String {
        return logFilePath
    }
    
    deinit {
        fileHandle?.closeFile()
    }
}
