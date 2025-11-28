//
//  Triplet.swift
//  UsersData
//
//  Created by Ri on 17/11/25.
//


//
// TripletExtractor.swift
// Extract (Subject, Relation, Object) triplets from text

import Foundation

struct Triplet: Hashable {
    let subject: String
    let relation: String
    let object: String
    
    var id: String {
        return "\(subject.lowercased())_\(relation.lowercased())_\(object.lowercased())"
    }
}

class TripletExtractor {
    static let shared = TripletExtractor()
    
    private init() {}
    
    // MARK: - Main Extraction Method
    
    func extractTriplets(from text: String, query: String) -> [Triplet] {
        var triplets: [Triplet] = []
        
        // ✅ FIRST: Try to parse as JSON (from LLM response)
        triplets.append(contentsOf: extractFromJSON(text))
        
        // If JSON parsing found triplets, return them
        if !triplets.isEmpty {
            print("📊 Extracted \(triplets.count) triplets from JSON")
            return Array(triplets.prefix(10))
        }
        
        // Fallback: pattern-based extraction
        triplets.append(contentsOf: extractFromBulletPoints(text))
        triplets.append(contentsOf: extractFromDefinitions(text))
        triplets.append(contentsOf: extractFromRelationships(text))
        triplets.append(contentsOf: extractFromQueryContext(query, text))
        
        print("📊 Extracted \(triplets.count) triplets total")
        
        return Array(Set(triplets.map { $0.id }).compactMap { id in
            triplets.first { $0.id == id }
        }.prefix(10))
    }

    // ✅ ADD THIS NEW METHOD:
    private func extractFromJSON(_ text: String) -> [Triplet] {
        var triplets: [Triplet] = []
        
        // Find JSON in the response (might be wrapped in ```json ... ```)
        var jsonString = text
        
        // Remove markdown code blocks if present
        if let jsonStart = text.range(of: "```json") {
            jsonString = String(text[jsonStart.upperBound...])
            if let jsonEnd = jsonString.range(of: "```") {
                jsonString = String(jsonString[..<jsonEnd.lowerBound])
            }
        } else if let jsonStart = text.range(of: "{") {
            jsonString = String(text[jsonStart.lowerBound...])
        }
        
        jsonString = jsonString.trimmingCharacters(in: .whitespacesAndNewlines)
        
        guard let data = jsonString.data(using: .utf8) else { return [] }
        
        do {
            if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
               let tripletArray = json["triplets"] as? [[String: String]] {
                
                for item in tripletArray {
                    guard let subject = item["subject"],
                          let relation = item["relation"],
                          let object = item["object"] else { continue }
                    
                    // Clean LaTeX formatting
                    let cleanSubject = cleanLatexFormatting(subject)
                    let cleanRelation = cleanLatexFormatting(relation)
                    let cleanObject = cleanLatexFormatting(object)
                    
                    guard !cleanSubject.isEmpty, !cleanRelation.isEmpty, !cleanObject.isEmpty else { continue }
                    
                    triplets.append(Triplet(
                        subject: cleanSubject,
                        relation: cleanRelation,
                        object: cleanObject
                    ))
                }
            }
        } catch {
            print("⚠️ JSON parsing error: \(error)")
        }
        
        return triplets
    }

    // ✅ ADD THIS HELPER:
    private func cleanLatexFormatting(_ text: String) -> String {
        var cleaned = text
        // Remove LaTeX patterns
        cleaned = cleaned.replacingOccurrences(of: "\\$[^$]*\\$", with: "", options: .regularExpression)
        cleaned = cleaned.replacingOccurrences(of: "\\\\text\\{([^}]*)\\}", with: "$1", options: .regularExpression)
        cleaned = cleaned.replacingOccurrences(of: "_", with: "")
        cleaned = cleaned.replacingOccurrences(of: "{", with: "")
        cleaned = cleaned.replacingOccurrences(of: "}", with: "")
        cleaned = cleaned.replacingOccurrences(of: "\\", with: "")
        cleaned = cleaned.replacingOccurrences(of: "$", with: "")
        // Clean up extra spaces
        cleaned = cleaned.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        return cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    // MARK: - Extraction Strategies
    
    private func extractFromBulletPoints(_ text: String) -> [Triplet] {
        var triplets: [Triplet] = []
        
        let lines = text.components(separatedBy: "\n")
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            
            // Pattern: "• Something: Description"
            if trimmed.hasPrefix("•") || trimmed.hasPrefix("*") || trimmed.hasPrefix("-") {
                let cleaned = trimmed
                    .replacingOccurrences(of: "•", with: "")
                    .replacingOccurrences(of: "*", with: "")
                    .replacingOccurrences(of: "-", with: "")
                    .trimmingCharacters(in: .whitespaces)
                
                if let colonIndex = cleaned.firstIndex(of: ":") {
                    let subject = String(cleaned[..<colonIndex]).trimmingCharacters(in: .whitespaces)
                    let object = String(cleaned[cleaned.index(after: colonIndex)...])
                        .trimmingCharacters(in: .whitespaces)
                        .prefix(100) // Limit object length
                    
                    if subject.count > 2 && object.count > 5 {
                        triplets.append(Triplet(
                            subject: subject,
                            relation: "is_described_as",
                            object: String(object)
                        ))
                    }
                }
            }
        }
        
        return triplets
    }
    
    private func extractFromDefinitions(_ text: String) -> [Triplet] {
        var triplets: [Triplet] = []
        
        // Pattern: "X is Y" or "X are Y"
        let definitionPatterns = [
            "is a", "is an", "is the", "are",
            "refers to", "means", "defined as"
        ]
        
        let sentences = text.components(separatedBy: ". ")
        for sentence in sentences {
            for pattern in definitionPatterns {
                if let range = sentence.range(of: pattern, options: .caseInsensitive) {
                    let subject = String(sentence[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                    let object = String(sentence[range.upperBound...])
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                        .prefix(100)
                    
                    if subject.count > 2 && subject.count < 50 && object.count > 5 {
                        triplets.append(Triplet(
                            subject: subject,
                            relation: pattern.replacingOccurrences(of: " ", with: "_"),
                            object: String(object)
                        ))
                    }
                }
            }
        }
        
        return triplets
    }
    
    private func extractFromRelationships(_ text: String) -> [Triplet] {
        var triplets: [Triplet] = []
        
        // Pattern: "X includes Y", "X contains Y", "X consists of Y"
        let relationPatterns = [
            ("includes", "includes"),
            ("contains", "contains"),
            ("consists of", "consists_of"),
            ("part of", "is_part_of"),
            ("subset of", "is_subset_of"),
            ("type of", "is_type_of"),
            ("example of", "is_example_of")
        ]
        
        let sentences = text.components(separatedBy: ". ")
        for sentence in sentences {
            for (pattern, relation) in relationPatterns {
                if let range = sentence.range(of: pattern, options: .caseInsensitive) {
                    let subject = String(sentence[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                    let object = String(sentence[range.upperBound...])
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                        .components(separatedBy: ",")[0] // Take first part before comma
                        .prefix(100)
                    
                    if subject.count > 2 && subject.count < 50 && object.count > 2 {
                        triplets.append(Triplet(
                            subject: subject,
                            relation: relation,
                            object: String(object)
                        ))
                    }
                }
            }
        }
        
        return triplets
    }
    
    private func extractFromQueryContext(_ query: String, _ text: String) -> [Triplet] {
        var triplets: [Triplet] = []
        
        // Extract main subject from query
        let queryWords = query.lowercased()
            .replacingOccurrences(of: "what is ", with: "")
            .replacingOccurrences(of: "explain ", with: "")
            .replacingOccurrences(of: "describe ", with: "")
            .replacingOccurrences(of: "?", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        
        if queryWords.count > 1 && queryWords.count < 50 {
            // Extract first paragraph as main definition
            if let firstSentence = text.components(separatedBy: "\n\n").first {
                let cleanSentence = firstSentence
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .prefix(200)
                
                if cleanSentence.count > 10 {
                    triplets.append(Triplet(
                        subject: queryWords.capitalized,
                        relation: "is_defined_as",
                        object: String(cleanSentence)
                    ))
                }
            }
        }
        
        return triplets
    }
}
