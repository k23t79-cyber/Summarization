//
//  UserProfile.swift
//  UsersData
//
//  Created by Ri on 21/11/25.
//


//
//  UserProfile.swift
//  UsersData
//

import RealmSwift
import Foundation

class UserProfile: Object {
    @Persisted(primaryKey: true) var id: String = UUID().uuidString
    @Persisted var createdAt: Date = Date()
    @Persisted var lastUpdated: Date = Date()
    
    // Classification
    @Persisted var classificationRaw: String = "novice_generalist"
    
    // Domain tracking
    @Persisted var currentDomain: String = ""
    @Persisted var domainQueryCount: Int = 0
    
    // Topic tracking
    @Persisted var frequentTopicsString: String = "" // Comma-separated
    
    // Keyword tracking
    @Persisted var totalKeywordUsage: Int = 0
    @Persisted var averageKeywordFrequency: Double = 0.0
    
    // Computed property for classification
    var classification: UserClassification {
        get {
            return UserClassification(rawValue: classificationRaw) ?? .novice_generalist
        }
        set {
            classificationRaw = newValue.rawValue
        }
    }
    
    // Computed property for frequent topics
    var frequentTopics: [String] {
        get {
            return frequentTopicsString.isEmpty ? [] : frequentTopicsString.components(separatedBy: ",")
        }
        set {
            frequentTopicsString = newValue.joined(separator: ",")
        }
    }
    
    // Helper: Check if new user
    var isNewUser: Bool {
        return domainQueryCount == 0
    }
    
    // Helper: Check if has frequent topics
    var freqTopics: Bool {
        return !frequentTopics.isEmpty && domainQueryCount >= 15
    }
}