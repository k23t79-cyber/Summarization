////
////  HierarchyBuilder.swift
////  UsersData
////
////  Builds hierarchical subtopic structure like Data Layer Developer
////
//
//import Foundation
//
//// MARK: - Subtopic Model
//
//struct Subtopic {
//    let id: String
//    let name: String
//    let keywords: [String]
//    let level: Int
//    let parentId: String?
//}
///
//// MARK: - Hierarchy Builder
//
//class HierarchyBuilder {
//    static let shared = HierarchyBuilder()
//    
//    private init() {}
//    
//    // MARK: - Build Hierarchical Structure
//    
//    func buildHierarchy(
//        from response: String,
//        mainTopic: String,
//        keywords: [String]
//    ) -> [Subtopic] {
//        
//        var subtopics: [Subtopic] = []
//        
//        // ✅ STEP 1: Extract main definition as Level 1
//        if let definition = extractMainDefinition(from: response, topic: mainTopic) {
//            subtopics.append(Subtopic(
//                id: "\(mainTopic)_definition",
//                name: "\(mainTopic) Definition",
//                keywords: [mainTopic.lowercased(), "definition", "meaning"],
//                level: 1,
//                parentId: nil
//            ))
//        }
//        
//        // ✅ STEP 2: Extract characteristics as Level 1
//        if let characteristics = extractCharacteristics(from: response) {
//            subtopics.append(Subtopic(
//                id: "\(mainTopic)_characteristics",
//                name: "\(mainTopic) Characteristics",
//                keywords: ["characteristics", "properties", "features"],
//                level: 1,
//                parentId: nil
//            ))
//        }
//        
//        // ✅ STEP 3: Extract structure/components as Level 2
//        let components = extractComponents(from: response, topic: mainTopic)
//        for (index, component) in components.enumerated() {
//            subtopics.append(Subtopic(
//                id: "\(mainTopic)_structure_\(index)",
//                name: component,
//                keywords: [component.lowercased()],
//                level: 2,
//                parentId: "\(mainTopic)_characteristics"
//            ))
//        }
//        
//        // ✅ STEP 4: Extract functions/processes as Level 1
//        let functions = extractFunctions(from: response, topic: mainTopic)
//        if !functions.isEmpty {
//            subtopics.append(Subtopic(
//                id: "\(mainTopic)_functions",
//                name: "\(mainTopic) Functions",
//                keywords: ["functions", "processes", "roles"],
//                level: 1,
//                parentId: nil
//            ))
//            
//            for (index, function) in functions.enumerated() {
//                subtopics.append(Subtopic(
//                    id: "\(mainTopic)_function_\(index)",
//                    name: function,
//                    keywords: [function.lowercased()],
//                    level: 2,
//                    parentId: "\(mainTopic)_functions"
//                ))
//            }
//        }
//        
//        // ✅ STEP 5: Extract types/categories as Level 1
//        let types = extractTypes(from: response, topic: mainTopic)
//        if !types.isEmpty {
//            subtopics.append(Subtopic(
//                id: "\(mainTopic)_types",
//                name: "\(mainTopic) Types",
//                keywords: ["types", "categories", "kinds"],
//                level: 1,
//                parentId: nil
//            ))
//            
//            for (index, type) in types.enumerated() {
//                subtopics.append(Subtopic(
//                    id: "\(mainTopic)_type_\(index)",
//                    name: type,
//                    keywords: [type.lowercased()],
//                    level: 2,
//                    parentId: "\(mainTopic)_types"
//                ))
//            }
//        }
//        
//        return subtopics
//    }
//    
//    // MARK: - Extraction Methods
//    
//    private func extractMainDefinition(from text: String, topic: String) -> String? {
//        let sentences = text.components(separatedBy: ". ")
//        
//        // Look for definition patterns in first 2 sentences
//        for sentence in sentences.prefix(2) {
//            let patterns = [" is a ", " is an ", " are ", " refers to ", " means "]
//            
//            for pattern in patterns {
//                if sentence.lowercased().contains(pattern) {
//                    return sentence.trimmingCharacters(in: .whitespacesAndNewlines)
//                }
//            }
//        }
//        
//        return nil
//    }
//    
//    private func extractCharacteristics(from text: String) -> String? {
//        // Look for characteristic indicators
//        let indicators = ["characteristic", "property", "feature", "attribute"]
//        
//        for indicator in indicators {
//            if text.lowercased().contains(indicator) {
//                return "Found characteristics"
//            }
//        }
//        
//        return nil
//    }
//    
//    private func extractComponents(from text: String, topic: String) -> [String] {
//        var components: [String] = []
//        
//        // Pattern: "consists of", "made of", "includes", "contains"
//        let componentPatterns = [
//            "consists of", "made of", "made up of", "includes", "contains",
//            "has", "have", "parts", "components"
//        ]
//        
//        let sentences = text.components(separatedBy: ". ")
//        
//        for sentence in sentences {
//            for pattern in componentPatterns {
//                if let range = sentence.range(of: pattern, options: .caseInsensitive) {
//                    let after = String(sentence[range.upperBound...])
//                    
//                    // Extract items after the pattern
//                    let items = after.components(separatedBy: ",")
//                    for item in items.prefix(3) {
//                        let cleaned = item
//                            .trimmingCharacters(in: .whitespacesAndNewlines)
//                            .components(separatedBy: " and ")[0]
//                            .trimmingCharacters(in: CharacterSet(charactersIn: ".,!?;:"))
//                        
//                        if cleaned.count > 2 && cleaned.count < 30 {
//                            components.append(cleaned.capitalized)
//                        }
//                    }
//                }
//            }
//        }
//        
//        return Array(Set(components)).prefix(3).map { $0 }
//    }
//    
//    private func extractFunctions(from text: String, topic: String) -> [String] {
//        var functions: [String] = []
//        
//        // Look for function patterns
//        let functionPatterns = ["function is", "role is", "purpose is", "used for", "helps"]
//        
//        let sentences = text.components(separatedBy: ". ")
//        
//        for sentence in sentences {
//            for pattern in functionPatterns {
//                if sentence.lowercased().contains(pattern) {
//                    // Extract the function description
//                    if let range = sentence.range(of: pattern, options: .caseInsensitive) {
//                        let function = String(sentence[range.upperBound...])
//                            .trimmingCharacters(in: .whitespacesAndNewlines)
//                            .prefix(50)
//                        
//                        if function.count > 5 {
//                            functions.append(String(function).capitalized)
//                        }
//                    }
//                }
//            }
//        }
//        
//        return Array(Set(functions)).prefix(2).map { $0 }
//    }
//    
//    private func extractTypes(from text: String, topic: String) -> [String] {
//        var types: [String] = []
//        
//        // Look for type patterns
//        let typePatterns = ["types of", "kinds of", "categories of", "such as", "like"]
//        
//        let sentences = text.components(separatedBy: ". ")
//        
//        for sentence in sentences {
//            for pattern in typePatterns {
//                if let range = sentence.range(of: pattern, options: .caseInsensitive) {
//                    let after = String(sentence[range.upperBound...])
//                    
//                    // Extract items
//                    let items = after.components(separatedBy: ",")
//                    for item in items.prefix(3) {
//                        let cleaned = item
//                            .trimmingCharacters(in: .whitespacesAndNewlines)
//                            .components(separatedBy: " and ")[0]
//                            .trimmingCharacters(in: CharacterSet(charactersIn: ".,!?;:"))
//                        
//                        if cleaned.count > 2 && cleaned.count < 30 {
//                            types.append(cleaned.capitalized)
//                        }
//                    }
//                }
//            }
//        }
//        
//        return Array(Set(types)).prefix(3).map { $0 }
//    }
//}
