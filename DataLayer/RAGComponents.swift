//
//  RAGComponents.swift
//  UsersData
//
//  ALL NEW LOCAL RAG COMPONENTS IN ONE FILE
//

import Foundation

// ═══════════════════════════════════════════════════════════════════════════════
// MARK: - Keyword Labeler
// ═══════════════════════════════════════════════════════════════════════════════

struct LabeledKeyword {
    let keyword: String
    let label: String      // "K1", "K2", "K3"
    let position: Int      // 1, 2, 3
}

class KeywordLabeler {
    static let shared = KeywordLabeler()
    
    private init() {}
    
    func labelKeywords(_ keywords: [String]) -> [LabeledKeyword] {
        var labeled: [LabeledKeyword] = []
        
        for (index, keyword) in keywords.enumerated() {
            let position = index + 1
            let label = "K\(position)"
            
            labeled.append(LabeledKeyword(
                keyword: keyword,
                label: label,
                position: position
            ))
            
            FileLogger.shared.log("   📋 \(label): '\(keyword)'")
        }
        
        return labeled
    }
    
    func getKeyword(byLabel label: String, from labeledKeywords: [LabeledKeyword]) -> String? {
        return labeledKeywords.first(where: { $0.label == label })?.keyword
    }
    
    func getLabel(forKeyword keyword: String, from labeledKeywords: [LabeledKeyword]) -> String? {
        let normalized = keyword.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        return labeledKeywords.first(where: {
            $0.keyword.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) == normalized
        })?.label
    }
    
    func formatLabeled(_ labeledKeywords: [LabeledKeyword]) -> String {
        return labeledKeywords.map { "\($0.label): '\($0.keyword)'" }.joined(separator: ", ")
    }
}

// ═══════════════════════════════════════════════════════════════════════════════
// MARK: - Ambiguity Detector
// ═══════════════════════════════════════════════════════════════════════════════

struct AmbiguityResult {
    let intentClear: Bool
    let domainUnambiguous: Bool
    let semanticClear: Bool
    let structuralClear: Bool
    let contextualClear: Bool
    let overallAmbiguous: Bool
    let reason: String
}

private struct AmbiguityResponse: Codable {
    let intentClear: Bool
    let domainUnambiguous: Bool
    let semanticClear: Bool
    let structuralClear: Bool
    let contextualClear: Bool
    let overallAmbiguous: Bool
    let reason: String
    
    enum CodingKeys: String, CodingKey {
        case intentClear = "intent_clear"
        case domainUnambiguous = "domain_unambiguous"
        case semanticClear = "semantic_clear"
        case structuralClear = "structural_clear"
        case contextualClear = "contextual_clear"
        case overallAmbiguous = "overall_ambiguous"
        case reason
    }
}

class AmbiguityDetector {
    static let shared = AmbiguityDetector()
    private let geminiService = GeminiAPIService()
    
    private init() {}
    
    func checkAmbiguity(
        query: String,
        userClassification: UserClassification,
        domain: String
    ) async -> AmbiguityResult {
        
        FileLogger.shared.log("\n🔍 AMBIGUITY DETECTION")
        FileLogger.shared.log("   User: \(userClassification.rawValue)")
        
        // expert_specialist → NO ambiguity check needed
        if userClassification == .expert_specialist {
            FileLogger.shared.log("   ✅ Expert specialist - SKIP ambiguity check")
            return AmbiguityResult(
                intentClear: true,
                domainUnambiguous: true,
                semanticClear: true,
                structuralClear: true,
                contextualClear: true,
                overallAmbiguous: false,
                reason: "Expert specialist - ambiguity check skipped"
            )
        }
        
        let checksToPerform = determineChecks(for: userClassification)
        FileLogger.shared.log("   📋 Checks to perform: \(checksToPerform.joined(separator: ", "))")
        
        do {
            let result = try await performAmbiguityCheck(
                query: query,
                domain: domain,
                checksToPerform: checksToPerform
            )
            
            FileLogger.shared.log("   📊 Ambiguity Result:")
            FileLogger.shared.log("      Intent: \(result.intentClear ? "✅ Clear" : "❌ Ambiguous")")
            FileLogger.shared.log("      Domain: \(result.domainUnambiguous ? "✅ Clear" : "❌ Ambiguous")")
            FileLogger.shared.log("      Overall: \(result.overallAmbiguous ? "⚠️ AMBIGUOUS" : "✅ CLEAR")")
            
            return result
            
        } catch {
            FileLogger.shared.log("   ❌ Error checking ambiguity: \(error)")
            
            return AmbiguityResult(
                intentClear: true,
                domainUnambiguous: true,
                semanticClear: true,
                structuralClear: true,
                contextualClear: true,
                overallAmbiguous: false,
                reason: "Error during ambiguity check - assumed clear"
            )
        }
    }
    
    private func determineChecks(for userType: UserClassification) -> [String] {
        switch userType {
        case .expert_specialist:
            return []
        case .expert_multidomain:
            return ["domain"]
        case .novice_specialist:
            return ["intent"]
        case .novice_generalist:
            return ["intent", "domain", "semantic", "structural", "contextual"]
        }
    }
    
    private func performAmbiguityCheck(
        query: String,
        domain: String,
        checksToPerform: [String]
    ) async throws -> AmbiguityResult {
        
        let checksDescription = checksToPerform.isEmpty ? "No checks needed" : checksToPerform.joined(separator: ", ")
        
        let prompt = """
        You are an ambiguity detector. Analyze the following query for ambiguity.
        
        Query: "\(query)"
        Domain: "\(domain)"
        Checks to perform: \(checksDescription)
        
        Evaluate: Intent Clarity, Domain Ambiguity, Semantic Clarity, Structural Clarity, Contextual Clarity
        
        IMPORTANT:
        - If checksToPerform is empty, return all as true/clear
        - Only evaluate aspects listed in checksToPerform
        - For aspects NOT in checksToPerform, return true/clear by default
        
        Respond in STRICT JSON:
        {
            "intent_clear": true/false,
            "domain_unambiguous": true/false,
            "semantic_clear": true/false,
            "structural_clear": true/false,
            "contextual_clear": true/false,
            "overall_ambiguous": true/false,
            "reason": "Brief explanation"
        }
        """
        
        let response = try await geminiService.sendMessage(prompt)
        
        let cleanJSON = response
            .replacingOccurrences(of: "```json", with: "")
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        
        guard let jsonData = cleanJSON.data(using: .utf8) else {
            throw NSError(domain: "AmbiguityDetector", code: -1)
        }
        
        let decoder = JSONDecoder()
        let ambiguityResponse = try decoder.decode(AmbiguityResponse.self, from: jsonData)
        
        return AmbiguityResult(
            intentClear: ambiguityResponse.intentClear,
            domainUnambiguous: ambiguityResponse.domainUnambiguous,
            semanticClear: ambiguityResponse.semanticClear,
            structuralClear: ambiguityResponse.structuralClear,
            contextualClear: ambiguityResponse.contextualClear,
            overallAmbiguous: ambiguityResponse.overallAmbiguous,
            reason: ambiguityResponse.reason
        )
    }
}

// ═══════════════════════════════════════════════════════════════════════════════
// MARK: - Keyword Sufficiency Checker
// ═══════════════════════════════════════════════════════════════════════════════

struct SufficiencyResult {
    let isSufficient: Bool
    let coverageRatio: Double
    let keywordCoverage: [String: Bool]
    let coveredKeywords: [String]
    let missingKeywords: [String]
    let reason: String
}

private struct SufficiencyLLMResponse: Codable {
    let keywordCoverage: [String: Bool]
    let overallCoverage: Double
    let isSufficient: Bool
    let reason: String
    let missingAspects: [String]
    
    enum CodingKeys: String, CodingKey {
        case keywordCoverage = "keyword_coverage"
        case overallCoverage = "overall_coverage"
        case isSufficient = "is_sufficient"
        case reason
        case missingAspects = "missing_aspects"
    }
}

class KeywordSufficiencyChecker {
    static let shared = KeywordSufficiencyChecker()
    private let geminiService = GeminiAPIService()
    private let SUFFICIENCY_THRESHOLD = 0.7
    
    private init() {}
    
    func checkSufficiency(
        labeledKeywords: [LabeledKeyword],
        triplets: [Triplet],
        query: String
    ) async -> SufficiencyResult {
        
        FileLogger.shared.log("\n📊 KEYWORD SUFFICIENCY CHECK")
        FileLogger.shared.log("   Query: \"\(query)\"")
        FileLogger.shared.log("   Labeled Keywords: \(labeledKeywords.map { "\($0.label)=\($0.keyword)" }.joined(separator: ", "))")
        FileLogger.shared.log("   Available Triplets: \(triplets.count)")
        
        guard !triplets.isEmpty else {
            FileLogger.shared.log("   ❌ No triplets available - INSUFFICIENT")
            
            let allMissing = labeledKeywords.map { $0.label }
            var coverage: [String: Bool] = [:]
            for labeled in labeledKeywords {
                coverage[labeled.label] = false
            }
            
            return SufficiencyResult(
                isSufficient: false,
                coverageRatio: 0.0,
                keywordCoverage: coverage,
                coveredKeywords: [],
                missingKeywords: allMissing,
                reason: "No triplets available"
            )
        }
        
        do {
            let result = try await checkWithLLM(
                query: query,
                labeledKeywords: labeledKeywords,
                triplets: triplets
            )
            
            FileLogger.shared.log("   📈 Coverage: \(String(format: "%.2f", result.coverageRatio)) (\(result.isSufficient ? "✅ SUFFICIENT" : "❌ INSUFFICIENT"))")
            FileLogger.shared.log("   🔑 Keyword Coverage:")
            
            for labeled in labeledKeywords {
                let isCovered = result.keywordCoverage[labeled.label] ?? false
                FileLogger.shared.log("      \(labeled.label) ('\(labeled.keyword)'): \(isCovered ? "✅" : "❌")")
            }
            
            return result
            
        } catch {
            FileLogger.shared.log("   ❌ Error: \(error)")
            
            var coverage: [String: Bool] = [:]
            for labeled in labeledKeywords {
                coverage[labeled.label] = false
            }
            
            return SufficiencyResult(
                isSufficient: false,
                coverageRatio: 0.0,
                keywordCoverage: coverage,
                coveredKeywords: [],
                missingKeywords: labeledKeywords.map { $0.label },
                reason: "Error during check"
            )
        }
    }
    
    private func checkWithLLM(
        query: String,
        labeledKeywords: [LabeledKeyword],
        triplets: [Triplet]
    ) async throws -> SufficiencyResult {
        
        let keywordsList = labeledKeywords.map { "\($0.label): '\($0.keyword)'" }.joined(separator: "\n")
        let tripletsList = triplets.enumerated().map { index, triplet in
            "\(index + 1). (\(triplet.subject)) --[\(triplet.relation)]--> (\(triplet.object))"
        }.joined(separator: "\n")
        
        let prompt = """
        Check if triplets sufficiently cover labeled keywords.
        
        Query: "\(query)"
        
        Labeled Keywords:
        \(keywordsList)
        
        Triplets:
        \(tripletsList)
        
        A keyword is "covered" if it appears in triplets or related concepts are present.
        Coverage >= 0.7 is sufficient.
        
        Respond in STRICT JSON:
        {
            "keyword_coverage": {"K1": true/false, "K2": true/false},
            "overall_coverage": 0.0-1.0,
            "is_sufficient": true/false,
            "reason": "Brief explanation",
            "missing_aspects": ["K2"]
        }
        """
        
        let response = try await geminiService.sendMessage(prompt)
        
        let cleanJSON = response
            .replacingOccurrences(of: "```json", with: "")
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        
        guard let jsonData = cleanJSON.data(using: .utf8) else {
            throw NSError(domain: "KeywordSufficiencyChecker", code: -1)
        }
        
        let decoder = JSONDecoder()
        let llmResponse = try decoder.decode(SufficiencyLLMResponse.self, from: jsonData)
        
        let coveredKeywords = llmResponse.keywordCoverage.filter { $0.value }.map { $0.key }.sorted()
        let missingKeywords = llmResponse.keywordCoverage.filter { !$0.value }.map { $0.key }.sorted()
        
        return SufficiencyResult(
            isSufficient: llmResponse.isSufficient && llmResponse.overallCoverage >= SUFFICIENCY_THRESHOLD,
            coverageRatio: llmResponse.overallCoverage,
            keywordCoverage: llmResponse.keywordCoverage,
            coveredKeywords: coveredKeywords,
            missingKeywords: missingKeywords,
            reason: llmResponse.reason
        )
    }
}

// ═══════════════════════════════════════════════════════════════════════════════
// MARK: - Fetching Operation Manager
// ═══════════════════════════════════════════════════════════════════════════════

enum FetchingOperation {
    case complete([String])
    case individual([String])
    case partial([[String]])
    
    var description: String {
        switch self {
        case .complete(let keywords):
            return "COMPLETE: \(keywords.joined(separator: ", "))"
        case .individual(let keywords):
            return "INDIVIDUAL: \(keywords.map { "[\($0)]" }.joined(separator: ", "))"
        case .partial(let combinations):
            return "PARTIAL: \(combinations.map { "[\($0.joined(separator: ","))]" }.joined(separator: ", "))"
        }
    }
}

struct FetchResult {
    let operation: FetchingOperation
    let response: String
    let tripletsUsed: [Triplet]
}

class FetchingOperationManager {
    static let shared = FetchingOperationManager()
    
    private init() {}
    
    func classifyOperation(
        keywordCoverage: [String: Bool],
        labeledKeywords: [LabeledKeyword]
    ) -> FetchingOperation {
        
        FileLogger.shared.log("\n🎯 CLASSIFYING FETCHING OPERATION")
        
        let coveredLabels = keywordCoverage.filter { $0.value }.map { $0.key }.sorted()
        let coverageRatio = Double(coveredLabels.count) / Double(labeledKeywords.count)
        
        FileLogger.shared.log("   Covered: \(coveredLabels.joined(separator: ", "))")
        
        if coverageRatio == 1.0 {
            FileLogger.shared.log("   ✅ Operation: COMPLETE")
            return .complete(coveredLabels)
        }
        
        if hasOnlyIndividualKeywords(covered: coveredLabels, total: labeledKeywords.count) {
            FileLogger.shared.log("   ✅ Operation: INDIVIDUAL")
            return .individual(coveredLabels)
        }
        
        let partialCombinations = findPartialCombinations(covered: coveredLabels, all: labeledKeywords.map { $0.label })
        FileLogger.shared.log("   ✅ Operation: PARTIAL")
        return .partial(partialCombinations)
    }
    
    private func hasOnlyIndividualKeywords(covered: [String], total: Int) -> Bool {
        let positions = covered.compactMap { label -> Int? in
            guard label.hasPrefix("K"), let num = Int(label.dropFirst()) else { return nil }
            return num
        }.sorted()
        
        for i in 0..<positions.count - 1 {
            if positions[i + 1] - positions[i] == 1 {
                return false
            }
        }
        return true
    }
    
    private func findPartialCombinations(covered: [String], all: [String]) -> [[String]] {
        var combinations: [[String]] = []
        
        let coveredPositions = covered.compactMap { label -> Int? in
            guard label.hasPrefix("K"), let num = Int(label.dropFirst()) else { return nil }
            return num
        }.sorted()
        
        var currentSequence: [String] = []
        
        for position in coveredPositions {
            if currentSequence.isEmpty {
                currentSequence.append("K\(position)")
            } else {
                let lastPosition = Int(currentSequence.last!.dropFirst())!
                if position == lastPosition + 1 {
                    currentSequence.append("K\(position)")
                } else {
                    if currentSequence.count > 1 {
                        combinations.append(currentSequence)
                    }
                    currentSequence = ["K\(position)"]
                }
            }
        }
        
        if currentSequence.count > 1 {
            combinations.append(currentSequence)
        }
        
        if combinations.isEmpty && !covered.isEmpty {
            combinations = covered.map { [$0] }
        }
        
        return combinations
    }
    
    func executeFetch(
        operation: FetchingOperation,
        triplets: [Triplet],
        labeledKeywords: [LabeledKeyword],
        query: String
    ) -> FetchResult {
        
        FileLogger.shared.log("\n🔄 EXECUTING FETCH")
        
        var relevantTriplets: [Triplet] = []
        var response = ""
        
        switch operation {
        case .complete(let keywords):
            relevantTriplets = triplets
            response = buildCompleteResponse(triplets: triplets, keywords: keywords, labeledKeywords: labeledKeywords)
            
        case .individual(let keywords):
            for keyword in keywords {
                if let actualKeyword = labeledKeywords.first(where: { $0.label == keyword })?.keyword {
                    let filtered = filterTripletsByKeyword(triplets: triplets, keyword: actualKeyword)
                    relevantTriplets.append(contentsOf: filtered)
                }
            }
            response = buildIndividualResponse(triplets: relevantTriplets, keywords: keywords, labeledKeywords: labeledKeywords)
            
        case .partial(let combinations):
            for combo in combinations {
                for keyword in combo {
                    if let actualKeyword = labeledKeywords.first(where: { $0.label == keyword })?.keyword {
                        let filtered = filterTripletsByKeyword(triplets: triplets, keyword: actualKeyword)
                        relevantTriplets.append(contentsOf: filtered)
                    }
                }
            }
            response = buildPartialResponse(triplets: relevantTriplets, combinations: combinations, labeledKeywords: labeledKeywords)
        }
        
        FileLogger.shared.log("   📋 Triplets Used: \(relevantTriplets.count)")
        
        return FetchResult(
            operation: operation,
            response: response,
            tripletsUsed: relevantTriplets
        )
    }
    
    private func filterTripletsByKeyword(triplets: [Triplet], keyword: String) -> [Triplet] {
        let normalized = keyword.lowercased()
        return triplets.filter { triplet in
            triplet.subject.lowercased().contains(normalized) ||
            triplet.object.lowercased().contains(normalized) ||
            triplet.relation.lowercased().contains(normalized)
        }
    }
    
    private func buildCompleteResponse(triplets: [Triplet], keywords: [String], labeledKeywords: [LabeledKeyword]) -> String {
        var response = "**Complete Information:**\n\n"
        for keyword in keywords {
            if let labeled = labeledKeywords.first(where: { $0.label == keyword }) {
                response += "**\(keyword) - \(labeled.keyword):**\n"
                let filtered = filterTripletsByKeyword(triplets: triplets, keyword: labeled.keyword)
                for triplet in filtered.prefix(5) {
                    response += "• \(triplet.subject) \(naturalizeRelation(triplet.relation)) \(triplet.object)\n"
                }
                response += "\n"
            }
        }
        response += "_Retrieved from local knowledge base (COMPLETE) ✅_"
        return response
    }
    
    private func buildIndividualResponse(triplets: [Triplet], keywords: [String], labeledKeywords: [LabeledKeyword]) -> String {
        var response = "**Individual Keyword Information:**\n\n"
        for keyword in keywords {
            if let labeled = labeledKeywords.first(where: { $0.label == keyword }) {
                response += "**[\(keyword)] \(labeled.keyword):**\n"
                let filtered = filterTripletsByKeyword(triplets: triplets, keyword: labeled.keyword)
                for triplet in filtered.prefix(3) {
                    response += "• \(triplet.subject) \(naturalizeRelation(triplet.relation)) \(triplet.object)\n"
                }
                response += "\n"
            }
        }
        response += "_Retrieved from local knowledge base (INDIVIDUAL) ⚡_"
        return response
    }
    
    private func buildPartialResponse(triplets: [Triplet], combinations: [[String]], labeledKeywords: [LabeledKeyword]) -> String {
        var response = "**Partial Information:**\n\n"
        for combo in combinations {
            response += "**[\(combo.joined(separator: ", "))]:**\n"
            for keyword in combo {
                if let labeled = labeledKeywords.first(where: { $0.label == keyword }) {
                    let filtered = filterTripletsByKeyword(triplets: triplets, keyword: labeled.keyword)
                    for triplet in filtered.prefix(2) {
                        response += "• \(triplet.subject) \(naturalizeRelation(triplet.relation)) \(triplet.object)\n"
                    }
                }
            }
            response += "\n"
        }
        response += "_Retrieved from local knowledge base (PARTIAL) ⚠️_"
        return response
    }
    
    private func naturalizeRelation(_ relation: String) -> String {
        switch relation.lowercased() {
        case "located_in": return "is located in"
        case "functions_as": return "functions as"
        case "serves_as": return "serves as"
        default: return relation.replacingOccurrences(of: "_", with: " ")
        }
    }
}
