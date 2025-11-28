//
//  ContextFilterManager.swift
//  UsersData
//
//  TWO-STEP: Generate full content, then filter
//

import Foundation

enum ContextFilter {
    case filter1_expertSpecialist_complex
    case filter1_expertSpecialist_medium
    case filter1_expertSpecialist_simple
    
    case filter2_expertMultidomain_complex
    case filter2_expertMultidomain_medium
    case filter2_expertMultidomain_simple
    
    case filter3_noviceSpecialist_complex
    case filter3_noviceSpecialist_medium
    case filter3_noviceSpecialist_simple
    
    case filter4_noviceGeneralist_complex
    case filter4_noviceGeneralist_medium
    case filter4_noviceGeneralist_simple
    
    var userTypeString: String {
        switch self {
        case .filter1_expertSpecialist_complex,
             .filter1_expertSpecialist_medium,
             .filter1_expertSpecialist_simple:
            return "expert_specialist"
            
        case .filter2_expertMultidomain_complex,
             .filter2_expertMultidomain_medium,
             .filter2_expertMultidomain_simple:
            return "expert_multidomain"
            
        case .filter3_noviceSpecialist_complex,
             .filter3_noviceSpecialist_medium,
             .filter3_noviceSpecialist_simple:
            return "novice_specialist"
            
        case .filter4_noviceGeneralist_complex,
             .filter4_noviceGeneralist_medium,
             .filter4_noviceGeneralist_simple:
            return "novice_generalist"
        }
    }
    
    var description: String {
        return "\(userTypeString)"
    }
}

// MARK: - Filtered Response Model

struct FilteredContentResponse: Codable {
    let queryComponents: [String]
    let componentsAnswered: [String: Bool]
    let completenessRatio: Double
    let isSufficient: Bool
    let confidence: Double
    let reason: String
    let missingAspects: [String]
    let filteredContent: String
    let contentQuality: String
    
    enum CodingKeys: String, CodingKey {
        case queryComponents = "query_components"
        case componentsAnswered = "components_answered"
        case completenessRatio = "completeness_ratio"
        case isSufficient = "is_sufficient"
        case confidence
        case reason
        case missingAspects = "missing_aspects"
        case filteredContent = "filtered_content"
        case contentQuality = "content_quality"
    }
}

class ContextFilterManager {
    static let shared = ContextFilterManager()
    private let geminiService = GeminiAPIService()
    
    private init() {}
    
    func selectFilter(
        userClassification: UserClassification,
        queryComplexity: QueryComplexity
    ) -> ContextFilter {
        
        switch (userClassification, queryComplexity) {
            
        case (.expert_specialist, .complex):
            return .filter1_expertSpecialist_complex
        case (.expert_specialist, .medium):
            return .filter1_expertSpecialist_medium
        case (.expert_specialist, .simple):
            return .filter1_expertSpecialist_simple
            
        case (.expert_multidomain, .complex):
            return .filter2_expertMultidomain_complex
        case (.expert_multidomain, .medium):
            return .filter2_expertMultidomain_medium
        case (.expert_multidomain, .simple):
            return .filter2_expertMultidomain_simple
            
        case (.novice_specialist, .complex):
            return .filter3_noviceSpecialist_complex
        case (.novice_specialist, .medium):
            return .filter3_noviceSpecialist_medium
        case (.novice_specialist, .simple):
            return .filter3_noviceSpecialist_simple
            
        case (.novice_generalist, .complex):
            return .filter4_noviceGeneralist_complex
        case (.novice_generalist, .medium):
            return .filter4_noviceGeneralist_medium
        case (.novice_generalist, .simple):
            return .filter4_noviceGeneralist_simple
        }
    }
    
    // MARK: - STEP 1: Generate Full Content (Unfiltered)
    
    func buildFullContentPrompt(query: String) -> String {
        return """
        Answer this question comprehensively with all relevant details:
        
        Question: "\(query)"
        
        Provide a complete, detailed explanation that covers:
        - Core definition/concept
        - Key mechanisms or principles
        - Important details and examples
        - Practical applications if relevant
        
        Be thorough and include all essential information.
        
        Answer:
        """
    }
    
    // MARK: - STEP 2: Filter Content (MATCHES ANDROID)
    
    func buildFilteringPrompt(query: String, fullContext: String, userType: String) -> String {
        return """
        Analyze if the context completely answers the query. Apply the same completeness standard for all users.
        
        Query: "\(query)"
        User Type: \(userType) (affects presentation style only, not completeness requirements)
        
        Full Context:
        \(fullContext)
        
        COMPLETENESS EVALUATION:
        
        1. Break down the query into its essential components
        2. Check if each component is answered in the context
        3. Calculate completeness ratio (components answered / total components)
        4. A query is sufficient ONLY if completeness_ratio >= 0.8
        
        CONTENT FILTERING:
        Based on the user type, extract and rewrite with appropriate complexity:
        - novice_generalist: Simple, jargon-free explanation (2-3 short sentences)
        - novice_specialist: Clear technical explanation with brief examples (3-4 sentences)
        - expert_multidomain: Technical details with context (4-5 sentences)
        - expert_specialist: Advanced technical details and principles (5-6 sentences)
        
        Respond in JSON format:
        {
            "query_components": ["component1", "component2", ...],
            "components_answered": {
                "component1": true/false,
                "component2": true/false
            },
            "completeness_ratio": 0.0-1.0,
            "is_sufficient": true/false (true only if completeness_ratio >= 0.8),
            "confidence": 0.0-1.0,
            "reason": "explanation of what's present and what's missing",
            "missing_aspects": ["list of missing components"],
            "filtered_content": "adapted for the user type - BRIEF and CONCISE",
            "content_quality": "high/medium/low"
        }
        
        IMPORTANT: 
        - Apply the same completeness standard (>= 0.8) for ALL user types
        - filtered_content should be MUCH SHORTER than the full context
        - Extract only the essential information adapted to the user's level
        """
    }
    
    // MARK: - Complete Two-Step Process
    
    func generateAndFilterContent(
        query: String,
        filter: ContextFilter
    ) async throws -> FilteredContentResponse {
        
        FileLogger.shared.log("\n🔄 TWO-STEP FILTERING PROCESS")
        
        // STEP 1: Get full comprehensive answer
        FileLogger.shared.log("   📝 STEP 1: Generating full content...")
        let fullContentPrompt = buildFullContentPrompt(query: query)
        let fullContent = try await geminiService.sendMessage(fullContentPrompt)
        FileLogger.shared.log("   ✅ Full content: \(fullContent.count) chars")
        
        // STEP 2: Filter based on user type
        FileLogger.shared.log("   🔍 STEP 2: Filtering for \(filter.userTypeString)...")
        let filteringPrompt = buildFilteringPrompt(
            query: query,
            fullContext: fullContent,
            userType: filter.userTypeString
        )
        let filteringResponse = try await geminiService.sendMessage(filteringPrompt)
        
        // Parse JSON response
        let cleanJSON = filteringResponse
            .replacingOccurrences(of: "```json", with: "")
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        
        guard let jsonData = cleanJSON.data(using: .utf8) else {
            throw NSError(domain: "ContextFilterManager", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "Failed to convert response to data"
            ])
        }
        
        let decoder = JSONDecoder()
        let filtered = try decoder.decode(FilteredContentResponse.self, from: jsonData)
        
        FileLogger.shared.log("   ✅ Filtered content: \(filtered.filteredContent.count) chars")
        FileLogger.shared.log("   📊 Completeness: \(String(format: "%.2f", filtered.completenessRatio))")
        FileLogger.shared.log("   📊 Word count: ~\(filtered.filteredContent.split(separator: " ").count) words")
        
        return filtered
    }
}
