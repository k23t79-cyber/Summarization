//
//  UserClassifier.swift
//  UsersData
//
//  CLEAN VERSION - Includes UserClassification enum and UserProfile struct
//

import Foundation

// MARK: - User Classification Enum

enum UserClassification: String, Codable {
    case expert_specialist = "expert_specialist"
    case expert_multidomain = "expert_multidomain"
    case novice_specialist = "novice_specialist"
    case novice_generalist = "novice_generalist"
}

// MARK: - User Profile Summary (renamed to avoid conflicts)

struct UserProfileSummary {
    let classification: UserClassification
    let domainQueryCount: Int
    let freqTopics: Bool
    let isNewUser: Bool
    let keywordCount: Int
    
    // Explicit initializer
    init(classification: UserClassification, domainQueryCount: Int, freqTopics: Bool, isNewUser: Bool, keywordCount: Int) {
        self.classification = classification
        self.domainQueryCount = domainQueryCount
        self.freqTopics = freqTopics
        self.isNewUser = isNewUser
        self.keywordCount = keywordCount
    }
}

// MARK: - User Classifier

class UserClassifier {
    static let shared = UserClassifier()
    private let userDefaults = UserDefaults.standard
    
    private init() {}
    
    // MARK: - Get User Profile with Classification
    
    func getUserProfile(
        domain: String,
        topicName: String,
        keywords: [String]
    ) -> UserProfileSummary {
        
        let domainQueryCount = getDomainQueryCount(domain: domain)
        let keywordCount = getKeywordCount(for: domain)
        let freqTopics = checkFrequentTopics(domain: domain, topicName: topicName)
        let isNewUser = (domainQueryCount == 0)
        
        // CORRECT CLASSIFICATION RULES
        let classification = classifyUser(freqTopics: freqTopics, keywordCount: keywordCount)
        
        return UserProfileSummary(
            classification: classification,
            domainQueryCount: domainQueryCount,
            freqTopics: freqTopics,
            isNewUser: isNewUser,
            keywordCount: keywordCount
        )
    }
    
    // MARK: - Classification Logic (CORRECT RULES)
    
    private func classifyUser(freqTopics: Bool, keywordCount: Int) -> UserClassification {
        
        // Rule 1: freq_topics = YES, keywordCount >= 10 → expert_specialist
        if freqTopics && keywordCount >= 10 {
            return .expert_specialist
        }
        
        // Rule 2: freq_topics = YES, keywordCount < 10 → expert_multidomain
        if freqTopics && keywordCount < 10 {
            return .expert_multidomain
        }
        
        // Rule 3: freq_topics = NO, keywordCount >= 10 → novice_specialist
        if !freqTopics && keywordCount >= 10 {
            return .novice_specialist
        }
        
        // Rule 4: freq_topics = NO, keywordCount < 10 → novice_generalist
        return .novice_generalist
    }
    
    // MARK: - Get Domain Query Count
    
    private func getDomainQueryCount(domain: String) -> Int {
        let key = "domain_query_count_\(domain.lowercased())"
        return userDefaults.integer(forKey: key)
    }
    
    // MARK: - Get Keyword Count for Domain
    
    private func getKeywordCount(for domain: String) -> Int {
        let allKeywordCounts = KeywordUsageTracker.shared.getAllCounts()
        return allKeywordCounts.count
    }
    
    // MARK: - Check Frequent Topics
    
    private func checkFrequentTopics(domain: String, topicName: String) -> Bool {
        let key = "topic_queries_\(domain.lowercased())_\(topicName.lowercased())"
        let topicQueryCount = userDefaults.integer(forKey: key)
        return topicQueryCount >= 3
    }
    
    // MARK: - Increment Topic Query Count
    
    func incrementTopicQueryCount(domain: String, topicName: String) {
        let key = "topic_queries_\(domain.lowercased())_\(topicName.lowercased())"
        let currentCount = userDefaults.integer(forKey: key)
        userDefaults.set(currentCount + 1, forKey: key)
    }
    
    // MARK: - Increment Domain Query Count
    
    func incrementDomainQueryCount(domain: String) {
        let key = "domain_query_count_\(domain.lowercased())"
        let currentCount = userDefaults.integer(forKey: key)
        userDefaults.set(currentCount + 1, forKey: key)
    }
    
    // MARK: - Reset
    
    func reset() {
        let domains = ["science", "technology", "history", "mathematics", "biology", "chemistry"]
        for domain in domains {
            let key = "domain_query_count_\(domain)"
            userDefaults.removeObject(forKey: key)
        }
    }
}
