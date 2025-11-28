//
//  KeywordUsageTracker.swift
//  UsersData
//
//  Created by Ri on 18/11/25.
//


//
//  KeywordUsageTracker.swift
//  UsersData
//
//  Tracks keyword usage frequency across queries
//

import Foundation

class KeywordUsageTracker {
    static let shared = KeywordUsageTracker()
    
    private var keywordCounts: [String: Int] = [:]
    private let userDefaults = UserDefaults.standard
    private let storageKey = "keyword_usage_counts"
    
    private init() {
        loadFromStorage()
    }
    
    // MARK: - Load/Save
    
    private func loadFromStorage() {
        if let data = userDefaults.dictionary(forKey: storageKey) as? [String: Int] {
            keywordCounts = data
        }
    }
    
    private func saveToStorage() {
        userDefaults.set(keywordCounts, forKey: storageKey)
    }
    
    // MARK: - Increment Count
    
    func incrementKeyword(_ keyword: String) {
        let normalizedKeyword = keyword.lowercased()
        keywordCounts[normalizedKeyword, default: 0] += 1
        saveToStorage()
        
        print("   📊 Keyword Usage: '\(keyword)' used \(keywordCounts[normalizedKeyword]!) times")
    }
    
    func incrementKeywords(_ keywords: [String]) {
        for keyword in keywords {
            incrementKeyword(keyword)
        }
    }
    
    // MARK: - Get Count
    
    func getCount(for keyword: String) -> Int {
        let normalizedKeyword = keyword.lowercased()
        return keywordCounts[normalizedKeyword, default: 0]
    }
    
    // MARK: - Get All Counts
    
    func getAllCounts() -> [String: Int] {
        return keywordCounts
    }
    
    // MARK: - Reset
    
    func reset() {
        keywordCounts.removeAll()
        saveToStorage()
    }
}