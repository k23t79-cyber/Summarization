//
//  PreprocessingLayer.swift
//  UsersData
//
//  Simulates preprocessing layer with intelligent keyword extraction
//

import Foundation

// MARK: - Query Complexity Enum (MUST BE HERE BEFORE STRUCT)

enum QueryComplexity: String {
    case simple = "simple"
    case medium = "medium"
    case complex = "complex"
}

// MARK: - Preprocessed Query Model

struct PreprocessedQuery {
    let originalQuery: String
    let keywords: [String]
    let keywordCount: Int
    let themes: [String]
    let domain: String
    let queryComplexity: QueryComplexity
    let timestamp: Int64
}

// MARK: - Preprocessing Layer

class PreprocessingLayer {
    static let shared = PreprocessingLayer()
    
    private init() {}
    
    // MARK: - Main Preprocessing Method
    
    func preprocess(query: String) -> PreprocessedQuery {
        let lowercased = query.lowercased()
        
        // ✅ ALWAYS use intelligent extraction for ALL queries
        // Only use specific preprocessors for domain/theme assignment
        
        let extractedKeywords = extractKeywords(from: query)
        let uniqueKeywords = Array(Set(extractedKeywords))
        let keywordCount = uniqueKeywords.count
        
        // Determine domain and themes based on keywords
        let domain = determineDomain(from: uniqueKeywords)
        let themes = extractThemes(keywords: uniqueKeywords, domain: domain)
        let complexity = determineComplexity(keywordCount: keywordCount)
        
        return PreprocessedQuery(
            originalQuery: query,
            keywords: uniqueKeywords,
            keywordCount: keywordCount,
            themes: themes,
            domain: domain,
            queryComplexity: complexity,
            timestamp: Int64(Date().timeIntervalSince1970)
        )
    }
    
    // MARK: - Intelligent Keyword Extraction
    // MARK: - Extract Keywords (IMPROVED)

    // MARK: - Extract Keywords (FIXED)

    private func extractKeywords(from text: String) -> [String] {
        var lowercased = text.lowercased()
        
        // Split compound words BEFORE processing
        lowercased = lowercased
            .replacingOccurrences(of: "machinelearning", with: "machine learning")
            .replacingOccurrences(of: "artificialintelligence", with: "artificial intelligence")
            .replacingOccurrences(of: "deeplearning", with: "deep learning")
        
        // ✅ COMPREHENSIVE STOP WORDS LIST
        let stopWords = Set([
            // Articles
            "a", "an", "the",
            
            // Pronouns
            "i", "you", "he", "she", "it", "we", "they", "me", "him", "her", "us", "them",
            "my", "your", "his", "its", "our", "their", "mine", "yours", "hers", "ours", "theirs",
            "this", "that", "these", "those",
            
            // Prepositions
            "in", "on", "at", "by", "for", "with", "about", "against", "between", "into",
            "through", "during", "before", "after", "above", "below", "to", "from", "up", "down",
            "of", "off", "over", "under", "again", "further", "then", "once",
            
            // Conjunctions
            "and", "but", "or", "nor", "so", "yet", "if", "because", "as", "until", "while",
            
            // Verbs (common auxiliary and linking)
            "is", "are", "was", "were", "be", "been", "being", "have", "has", "had",
            "do", "does", "did", "will", "would", "should", "could", "may", "might", "must",
            "can", "shall",
            
            // Question words
            "what", "when", "where", "which", "who", "whom", "whose", "why", "how",
            
            // ✅ COMMON ACTION VERBS TO FILTER (YOUR ISSUE)
            "give", "tell", "show", "explain", "describe", "define", "mean", "means",
            "get", "make", "take", "come", "go", "see", "know", "think", "want", "use",
            "need", "try", "ask", "work", "seem", "feel", "leave", "put", "keep", "let",
            
            // ✅ QUANTIFIERS AND DETERMINERS
            "some", "any", "many", "much", "more", "most", "few", "several", "all", "both",
            "each", "every", "other", "another", "such", "no", "not", "only", "own", "same",
            
            // ✅ TIME/SEQUENCE WORDS
            "now", "then", "here", "there", "when", "where", "why", "how",
            
            // ✅ SENTENCE STRUCTURE WORDS (YOUR ISSUE)
            "starts", "starting", "start", "begin", "beginning", "end", "ending",
            "sentence", "sentences", "word", "words", "phrase", "phrases",
            "example", "examples", "list", "lists",
            
            // Other common words
            "just", "like", "very", "too", "also", "well", "even", "back", "still",
            "way", "out", "than", "them", "said", "she", "up", "its", "about"
        ])
        
        let words = lowercased
            .components(separatedBy: CharacterSet.punctuationCharacters.union(.whitespaces))
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { word in
                word.count >= 2 &&
                !stopWords.contains(word) &&
                !word.allSatisfy { $0.isNumber }
            }
        
        return Array(Set(words)).prefix(10).map { $0 }
    }
    // MARK: - Determine Domain
    private func determineDomain(from keywords: [String]) -> String {
        let allTerms = keywords.map { $0.lowercased() }
        
        // Politics/Government domain (PRIORITY 1)
        let politicsKeywords = [
            "politics", "political", "government", "election", "democracy",
            "mla", "mp", "minister", "parliament", "congress", "senator",
            "vote", "campaign", "law", "legislation", "policy", "legislative"
        ]
        
        // Technology domain (PRIORITY 2)
        let techKeywords = [
            "machine", "learning", "ml", "ai", "artificial", "intelligence",
            "algorithm", "data", "neural", "network", "deep", "computer",
            "programming", "software", "hardware", "code", "technology",
            "digital", "cyber", "tech", "model", "training", "supervised",
            "unsupervised", "classification", "regression",
        ]
        
        // Science domain (PRIORITY 3)
        let scienceKeywords = [
            "biology", "chemistry", "physics", "photosynthesis", "cell",
            "molecule", "atom", "energy", "force", "evolution", "ecosystem",
            "mitochondria", "dna", "rna", "protein"
        ]
        
        // Check for politics FIRST
        if allTerms.contains(where: { term in
            politicsKeywords.contains { politics in term.contains(politics) }
        }) {
            return "General"
        }
        
        // Check for technology
        if allTerms.contains(where: { term in
            techKeywords.contains { tech in term.contains(tech) }
        }) {
            return "Technology"
        }
        
        // Check for science
        if allTerms.contains(where: { term in
            scienceKeywords.contains { science in term.contains(science) }
        }) {
            return "Science"
        }
        
        return "General"
    }
    // MARK: - Extract Themes
    
    private func extractThemes(keywords: [String], domain: String) -> [String] {
        var themes: [String] = []
        
        let keywordSet = Set(keywords.map { $0.lowercased() })
        
        if domain == "Science" {
            if keywordSet.contains("photosynthesis") || keywordSet.contains("plant") {
                themes.append("Plant Science")
                themes.append("Energy Conversion")
            }
            if keywordSet.contains("mitochondria") || keywordSet.contains("cell") {
                themes.append("Cell Biology")
                themes.append("Cellular Energy")
            }
            if keywordSet.contains("dna") || keywordSet.contains("genetics") {
                themes.append("Genetics")
                themes.append("Molecular Biology")
            }
            if themes.isEmpty {
                themes.append("Life Sciences")
            }
        } else if domain == "Technology" {
            if keywordSet.contains("machine") || keywordSet.contains("learning") {
                themes.append("Machine Learning")
                themes.append("Artificial Intelligence")
            }
            if keywordSet.contains("svm") || keywordSet.contains("classification") {
                themes.append("Supervised Learning")
                themes.append("Classification Algorithms")
            }
            if keywordSet.contains("clustering") {
                themes.append("Unsupervised Learning")
                themes.append("Pattern Recognition")
            }
            if themes.isEmpty {
                themes.append("Computer Science")
            }
        } else {
            themes.append("General Knowledge")
        }
        
        return themes
    }
    
    // MARK: - Determine Complexity
    
    private func determineComplexity(keywordCount: Int) -> QueryComplexity {
        if keywordCount <= 1 {
            return .simple
        } else if keywordCount >= 2 && keywordCount <= 3 {
            return .medium
        } else {
            return .complex
        }
    }
}
