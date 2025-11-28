//
//  QueryProcessor.swift
//  UsersData
//
//  NEW HIERARCHY: Domain → Topic (keywords/themes) → Subject (flat) → Query → Triplet
//
import RealmSwift
import Foundation
import Kuzu

private struct FilteredResponse: Codable {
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
private struct TripletResponse: Codable {
    let triplets: [TripletData]
}

private struct TripletData: Codable {
    let subject: String
    let relation: String
    let object: String
}

private struct SufficiencyResponse: Codable {
    let sufficient: Bool
    let reason: String
}



// MARK: - Query Processor

class QueryProcessor {
    static let shared = QueryProcessor()
    private let kuzuManager = KuzuDatabaseManager.shared
    private let geminiService = GeminiAPIService()
    private lazy var summarizationManager = SummarizationManager(
        geminiService: geminiService,
        kuzuManager: kuzuManager
    )
    // ✅ ADD THIS STRUCT HERE
      private struct TripletWithQueryInfo {
          let subject: String
          let relation: String
          let object: String
          let queryText: String
      }
    
    // MARK: - Helper Methods for Summarization
    func removeSummarizedTriplets(forSubjectId subjectId: String, count: Int) {
        guard let existingTriplets = Self.subjectTripletMapping[subjectId] else { return }
        
        // ✅ Convert to Array first, then assign
        let droppedTriplets = existingTriplets.dropFirst(count)
        let remainingTriplets = Array(droppedTriplets)
        
        if remainingTriplets.isEmpty {
            Self.subjectTripletMapping[subjectId] = []
            FileLogger.shared.log("[Summarization] ✅ Removed \(count) triplets, none remaining (only summary)")
        } else {
            Self.subjectTripletMapping[subjectId] = remainingTriplets
            FileLogger.shared.log("[Summarization] ✅ Removed \(count) triplets, \(remainingTriplets.count) remaining")
        }
    }
    // FIX: store multiple triplets per subject
    static var subjectTripletMapping: [String: [(object: String, relation: String, timestamp: Date)]] = [:];
    private init() {}
    
    // MARK: - Main Processing Pipelinea
    public func getStoredTriplets(forSubjectId subjectId: String) -> [(object: String, relation: String, timestamp: Date)]? {
        return Self.subjectTripletMapping[subjectId]
    }
    func processQuery(_ queryText: String) async throws -> String {
        FileLogger.shared.log("\n" + String(repeating: "=", count: 60))
        FileLogger.shared.log("📱 QUERY RECEIVED: \"\(queryText)\"")
        FileLogger.shared.log(String(repeating: "=", count: 60))
        
        // STEP 1: PREPROCESSING
        FileLogger.shared.log("\n📋 STEP 1: PREPROCESSING")
        let preprocessed = PreprocessingLayer.shared.preprocess(query: queryText)
        
        KeywordUsageTracker.shared.incrementKeywords(preprocessed.keywords)
        
        FileLogger.shared.log("   Keywords: \(preprocessed.keywords.joined(separator: ", ")) (\(preprocessed.keywordCount) total)")
        FileLogger.shared.log("   Themes: \(preprocessed.themes.joined(separator: ", "))")
        FileLogger.shared.log("   Domain: \(preprocessed.domain)")
        FileLogger.shared.log("   Complexity: \(preprocessed.queryComplexity.rawValue)")
        
        // STEP 2: USER CLASSIFICATION
        FileLogger.shared.log("\n👤 STEP 2: USER CLASSIFICATION")
        let topicName = determineTopicName(from: queryText, keywords: preprocessed.keywords)

        // Get user profile with classification
        let userProfile = UserClassifier.shared.getUserProfile(
            domain: preprocessed.domain,
            topicName: topicName,
            keywords: preprocessed.keywords
        )
        UserClassifier.shared.incrementDomainQueryCount(domain: preprocessed.domain)
        UserClassifier.shared.incrementTopicQueryCount(domain: preprocessed.domain, topicName: topicName)

        FileLogger.shared.log("   Classification: \(userProfile.classification.rawValue)")
        FileLogger.shared.log("   Domain Queries: \(userProfile.domainQueryCount + 1)") // Show updated count
        FileLogger.shared.log("   freq_topics: \(userProfile.freqTopics ? "YES" : "NO")")
        FileLogger.shared.log("   New User: \(userProfile.isNewUser ? "YES" : "NO")")
        
        // STEP 3: RAG ROUTING
        FileLogger.shared.log("\n🎯 STEP 3: RAG ROUTING")
        
        let domain = preprocessed.domain
        // topicName already determined above
        let topicInfo = TopicInfo(
            name: topicName,
            keywords: preprocessed.keywords,
            themes: preprocessed.themes
        )
        
        try ensureDomainExists(domain: domain)
        
        // NEW USER → Direct to GLOBAL RAG
        if userProfile.isNewUser {
            FileLogger.shared.log("   Decision: GLOBAL RAG (New user)")
            
            let (response, subjectHierarchy) = try await performGlobalRAG(
                query: queryText,
                domain: domain,
                topicInfo: TopicInfo(name: topicName, keywords: preprocessed.keywords, themes: preprocessed.themes),
                userClassification: userProfile.classification,
                preprocessed: preprocessed
            )
            
            printHierarchy(
                domain: domain,
                topicName: topicName,
                topicKeywords: topicInfo.keywords,
                topicThemes: topicInfo.themes,
                subjects: subjectHierarchy
            )
            
            printDatabaseStatus()
            FileLogger.shared.log("\n" + String(repeating: "=", count: 60))
            FileLogger.shared.log("✅ PROCESSING COMPLETE")
            FileLogger.shared.log(String(repeating: "=", count: 60) + "\n")
            
            return response
        }
        
        // Check for topic match
        let matchResult = try matchTopic(
            topicName: topicInfo.name,
            keywords: topicInfo.keywords,
            inDomain: domain
        )
        
        if matchResult.exists {
            FileLogger.shared.log("   Match Found: YES ✅")
            FileLogger.shared.log("   Topic: \(topicInfo.name)")
            FileLogger.shared.log("   Similarity: \(String(format: "%.2f", matchResult.score))")
            FileLogger.shared.log("   Decision: LOCAL RAG")
        } else {
            FileLogger.shared.log("   Match Found: NO")
            FileLogger.shared.log("   Decision: GLOBAL RAG (New topic)")
        }
        
        // STEP 4: EXECUTE RAG
        let response: String
        let subjectHierarchy: [(id: String, name: String, keywords: [String])]
        
        if matchResult.exists {
            (response, subjectHierarchy) = try await performLocalRAG(
                query: queryText,
                topicId: matchResult.topicId!,
                topicName: topicInfo.name,
                domain: domain,
                userClassification: userProfile.classification,
                keywords: preprocessed.keywords,
                preprocessed: preprocessed
            )
        } else {
            (response, subjectHierarchy) = try await performGlobalRAG(
                query: queryText,
                domain: domain,
                topicInfo: topicInfo,
                userClassification: userProfile.classification,
                preprocessed: preprocessed
            )
        }
        
        // Print hierarchy
        let topicDetails = try? kuzuManager.getTopicDetails(topicId: matchResult.topicId ?? "")
        printHierarchy(
            domain: domain,
            topicName: topicInfo.name,
            topicKeywords: topicDetails?.keywords ?? topicInfo.keywords,
            topicThemes: topicDetails?.themes ?? topicInfo.themes,
            subjects: subjectHierarchy
        )
        
        printDatabaseStatus()
        FileLogger.shared.log("\n" + String(repeating: "=", count: 60))
        FileLogger.shared.log("✅ PROCESSING COMPLETE")
        FileLogger.shared.log(String(repeating: "=", count: 60) + "\n")
        
        return response
    }
    
    // MARK: - Topic Info Structure
    
    private struct TopicInfo {
        let name: String
        let keywords: [String]
        let themes: [String]
    }
    
    // MARK: - Parse Filtered Response

    private func parseFilteredResponse(_ jsonString: String) -> String {
        // Remove markdown code blocks
        var cleanJSON = jsonString
            .replacingOccurrences(of: "```json", with: "")
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        
        guard let jsonData = cleanJSON.data(using: .utf8) else {
            FileLogger.shared.log("❌ Failed to convert response to data")
            return jsonString // Fallback to raw response
        }
        
        do {
            let decoder = JSONDecoder()
            let response = try decoder.decode(FilteredResponse.self, from: jsonData)
             
            FileLogger.shared.log("\n📊 RESPONSE ANALYSIS:")
            FileLogger.shared.log("   Completeness: \(String(format: "%.2f", response.completenessRatio))")
            FileLogger.shared.log("   Sufficient: \(response.isSufficient ? "YES ✅" : "NO ❌")")
            FileLogger.shared.log("   Confidence: \(String(format: "%.2f", response.confidence))")
            FileLogger.shared.log("   Content Quality: \(response.contentQuality)")
            FileLogger.shared.log("   Word Count: ~\(response.filteredContent.split(separator: " ").count) words")
            
            if !response.missingAspects.isEmpty {
                FileLogger.shared.log("   Missing: \(response.missingAspects.joined(separator: ", "))")
            }
            
            // Return ONLY the filtered_content
            return response.filteredContent
            
        } catch {
            FileLogger.shared.log("❌ JSON parsing error: \(error.localizedDescription)")
            
            // Fallback: Try to extract filtered_content manually
            if let contentRange = cleanJSON.range(of: "\"filtered_content\"\\s*:\\s*\"([^\"]+)\"", options: .regularExpression) {
                let extracted = String(cleanJSON[contentRange])
                if let startIndex = extracted.firstIndex(of: "\""),
                   let endIndex = extracted.lastIndex(of: "\"") {
                    let content = String(extracted[extracted.index(after: startIndex)..<endIndex])
                    return content.replacingOccurrences(of: "\\n", with: "\n")
                }
            }
            
            return jsonString // Last resort fallback
        }
    }
    // MARK: - Print Hierarchy (Hierarchical with Nesting)
    private func printHierarchy(
        domain: String,
        topicName: String,
        topicKeywords: [String],
        topicThemes: [String],
        subjects: [(id: String, name: String, keywords: [String])]
    ) {
        guard let conn = kuzuManager.connection else { return }
        
        FileLogger.shared.log("\n📁 [DOMAIN] \(domain.capitalized)")
        
        // Get ALL topics in this domain
        do {
            let topicsQuery = """
                MATCH (d:Domain {name: '\(escapeForCypher(domain))'})-[:HAS_TOPIC]->(t:Topic)
                RETURN t.id, t.name, t.keywords, t.themes
                ORDER BY t.name
            """
            
            let topicsResult = try conn.query(topicsQuery)
            var allTopics: [(id: String, name: String, keywords: [String], themes: [String])] = []
            
            while try topicsResult.hasNext() {
                if let tuple = try topicsResult.getNext() {
                    let id = (try? tuple.getValue(0) as? String) ?? ""
                    let name = (try? tuple.getValue(1) as? String) ?? ""
                    
                    var keywords: [String] = []
                    if let keywordsValue = try? tuple.getValue(2) {
                        if let keywordsStr = keywordsValue as? String {
                            keywords = keywordsStr.components(separatedBy: ", ")
                        } else if let keywordsArray = keywordsValue as? [String] {
                            keywords = keywordsArray
                        }
                    }
                    
                    var themes: [String] = []
                    if let themesValue = try? tuple.getValue(3) {
                        if let themesStr = themesValue as? String {
                            themes = themesStr.components(separatedBy: ", ")
                        } else if let themesArray = themesValue as? [String] {
                            themes = themesArray
                        }
                    }
                    
                    if !id.isEmpty {
                        allTopics.append((id: id, name: name, keywords: keywords, themes: themes))
                    }
                }
            }
            
            FileLogger.shared.log("   Total Topics in Domain: \(allTopics.count)\n")
            
            // ✅ Get ALL subjects across ALL topics (for cross-topic linking)
            var allSubjectsInDomain: [(id: String, name: String, keywords: [String], topicId: String)] = []
            var allTripletsInDomain: [TripletWithQuery] = []
            
            for topic in allTopics {
                let topicSubjects = try getSubjectsForTopic(topicId: topic.id, connection: conn)
                for subject in topicSubjects {
                    allSubjectsInDomain.append((id: subject.id, name: subject.name, keywords: subject.keywords, topicId: topic.id))
                }
                
                let topicTriplets = getAllTripletsWithQuery(topicId: topic.id, connection: conn)
                allTripletsInDomain.append(contentsOf: topicTriplets)
            }
            
            FileLogger.shared.log("   Total Subjects in Domain: \(allSubjectsInDomain.count)")
            FileLogger.shared.log("   Total Triplets in Domain: \(allTripletsInDomain.count)\n")
            
            // ✅ Build object→subject map for cross-topic linking
            var objectToSubjectMap: [String: Set<String>] = [:]
            for triplet in allTripletsInDomain {
                let objectLower = triplet.object.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
                if objectToSubjectMap[objectLower] == nil {
                    objectToSubjectMap[objectLower] = Set()
                }
                objectToSubjectMap[objectLower]?.insert(triplet.subject)
            }
            
            // ✅ Find subjects that are NOT objects anywhere (true root subjects)
            var displayedSubjects: Set<String> = []
            
            // Display each topic with its root subjects
            for (topicIndex, topic) in allTopics.enumerated() {
                let isLastTopic = (topicIndex == allTopics.count - 1)
                let topicPrefix = isLastTopic ? "└─>" : "├─>"
                
                let themesStr = topic.themes.joined(separator: "; ")
                FileLogger.shared.log("    \(topicPrefix) [TOPIC \(topicIndex + 1)] \(topic.name) | \(themesStr)")
                
                // Get subjects for this topic
                let topicSubjects = try getSubjectsForTopic(topicId: topic.id, connection: conn)
                
                if !topicSubjects.isEmpty {
                    let topicIndent = isLastTopic ? "        " : "    │   "
                    
                    // ✅ Find ROOT subjects (those NOT appearing as objects in ANY triplet)
                    let topicTriplets = allTripletsInDomain.filter { triplet in
                        // Find which topic this triplet belongs to
                        allSubjectsInDomain.contains { $0.name == triplet.subject && $0.topicId == topic.id }
                    }

                    var topicObjectSet: Set<String> = []
                    for triplet in topicTriplets {
                        let normalizedObject = normalizeForComparison(triplet.object)
                        topicObjectSet.insert(normalizedObject)
                    }

                    var rootSubjects: [(id: String, name: String, keywords: [String])] = []
                    for subject in topicSubjects {
                        let normalizedSubject = normalizeForComparison(subject.name)
                        
                        // Check if this subject is an object ONLY within THIS topic
                        if !topicObjectSet.contains(normalizedSubject) {
                            rootSubjects.append(subject)
                            FileLogger.shared.log("\(topicIndent)   Root: '\(subject.name)'")
                        } else {
                            FileLogger.shared.log("\(topicIndent)   Child: '\(subject.name)' (will appear under parent)")
                        }
                                        }
                    if rootSubjects.isEmpty && !topicSubjects.isEmpty {
                        // Fallback: if all subjects are children, show first one
                        rootSubjects = [topicSubjects[0]]
                    }
                    let sortedRootSubjects = rootSubjects.sorted { subject1, subject2 in
                        // Get hierarchy numbers from database
                        do {
                            let num1 = try getHierarchyNumber(subjectId: subject1.id, connection: conn)
                            let num2 = try getHierarchyNumber(subjectId: subject2.id, connection: conn)
                            return num1.compare(num2, options: .numeric) == .orderedAscending
                        } catch {
                            return false
                        }
                    }
                    // Print root subjects for this topic
                    for (subjectIndex, rootSubject) in rootSubjects.enumerated() {
                        // Don't display if already shown as a child
                        if displayedSubjects.contains(rootSubject.id) {
                            continue
                        }
                        
                        let level = "\(topicIndex + 1).\(subjectIndex + 1)"
                        
                        printSubjectWithHierarchy(
                            subjectId: rootSubject.id,
                            subjectName: rootSubject.name,
                            level: level,
                            indent: topicIndent,
                            connection: conn,
                            allSubjects: Array(allSubjectsInDomain.map { ($0.id, $0.name, $0.keywords) }),
                            isLast: subjectIndex == rootSubjects.count - 1,
                            visitedSubjects: []
                        )
                        
                        displayedSubjects.insert(rootSubject.id)
                    }
                }
            }
            
        } catch {
            FileLogger.shared.log("   ⚠️ Error displaying domain hierarchy: \(error)")
        }
    }

    // MARK: - Get Hierarchy Number Helper

    private func getHierarchyNumber(subjectId: String, connection: Connection) throws -> String {
        let query = """
            MATCH (s:Subject {id: '\(subjectId)'})
            RETURN s.hierarchy_number
        """
        
        let result = try connection.query(query)
        if try result.hasNext(), let tuple = try result.getNext() {
            return (try? tuple.getValue(0) as? String) ?? "999"  // Default to end if missing
        }
        return "999"
    }
    // MARK: - Get Summary Text Helper
    private func getSummaryText(from object: String) -> String {
        // Extract summary version number
        if object.hasPrefix("SUMMARY ") {
            return object  // Return "SUMMARY 1", "SUMMARY 2", etc.
        }
        return object
    }
    
    // MARK: - Helper: Get Subjects for Topic

    private func getSubjectsForTopic(
        topicId: String,
        connection: Connection
    ) throws -> [(id: String, name: String, keywords: [String])] {
        
        let query = """
            MATCH (t:Topic {id: '\(topicId)'})-[:CONTAINS]->(s:Subject)
            WHERE s.parent_id = '\(topicId)'
            RETURN s.id, s.name, s.keywords
        """
        
        let result = try connection.query(query)
        var subjects: [(id: String, name: String, keywords: [String])] = []
        
        while try result.hasNext() {
            if let tuple = try result.getNext() {
                let id = (try? tuple.getValue(0) as? String) ?? ""
                let name = (try? tuple.getValue(1) as? String) ?? ""
                
                var keywords: [String] = []
                if let keywordsValue = try? tuple.getValue(2) {
                    if let keywordsStr = keywordsValue as? String {
                        keywords = keywordsStr.components(separatedBy: ", ")
                    } else if let keywordsArray = keywordsValue as? [String] {
                        keywords = keywordsArray
                    }
                }
                
                if !id.isEmpty {
                    subjects.append((id: id, name: name, keywords: keywords))
                }
            }
        }
        
        return subjects
    }
    
    // MARK: - Get All Triplets With Query

    private struct TripletWithQuery {
        let subject: String
        let relation: String
        let object: String
        let queryText: String
    }

    private func getAllTripletsWithQuery(topicId: String, connection: Connection) -> [TripletWithQuery] {
        do {
            let query = """
                MATCH (q:Query)-[:HAS_TRIPLET]->(t:Triplet)
                RETURN t.subject, t.relation, t.object, q.query_text
            """
            
            let result = try connection.query(query)
            var triplets: [TripletWithQuery] = []
            
            while try result.hasNext() {
                if let tuple = try result.getNext() {
                    let subject = (try? tuple.getValue(0) as? String) ?? ""
                    let relation = (try? tuple.getValue(1) as? String) ?? ""
                    let object = (try? tuple.getValue(2) as? String) ?? ""
                    let queryText = (try? tuple.getValue(3) as? String) ?? "Unknown query"
                    
                    if !subject.isEmpty {
                        triplets.append(TripletWithQuery(
                            subject: subject,
                            relation: relation,
                            object: object,
                            queryText: queryText
                        ))
                    }
                }
            }
            
            return triplets
            
        } catch {
            return []
        }
    }
    
    private func normalizeForComparison(_ text: String) -> String {
        var normalized = text
            .lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        
        // Remove articles and common prefixes
        let prefixesToRemove = ["a ", "an ", "the ", "a significant "]
        for prefix in prefixesToRemove {
            if normalized.hasPrefix(prefix) {
                normalized = String(normalized.dropFirst(prefix.count))
            }
        }
        
        // ✅ Remove parentheses and their contents (like chemical formulas)
        normalized = normalized.replacingOccurrences(
            of: "\\s*\\([^)]*\\)",
            with: "",
            options: .regularExpression
        )
        
        // Remove special characters but keep spaces
        normalized = normalized.replacingOccurrences(
            of: "[^a-z0-9 ]",
            with: "",
            options: .regularExpression
        )
        
        // Collapse multiple spaces
        normalized = normalized.replacingOccurrences(
            of: "\\s+",
            with: " ",
            options: .regularExpression
        )
        
        return normalized.trimmingCharacters(in: .whitespaces)
    }
    private func printSubjectWithHierarchy(
        subjectId: String,
        subjectName: String,
        level: String,
        indent: String,
        connection: Connection,
        allSubjects: [(id: String, name: String, keywords: [String])],
        isLast: Bool,
        visitedSubjects: Set<String>
    ) {
        if visitedSubjects.contains(subjectId) {
            return
        }
        
        var visited = visitedSubjects
        visited.insert(subjectId)
        
        var actualHierarchyNumber = level
        do {
            let hierarchyQuery = """
                MATCH (s:Subject {id: '\(subjectId)'})
                RETURN s.hierarchy_number
            """
            let result = try connection.query(hierarchyQuery)
            if try result.hasNext(), let tuple = try result.getNext(),
               let dbNumber = try? tuple.getValue(0) as? String, !dbNumber.isEmpty {
                actualHierarchyNumber = dbNumber
            }
        } catch {}
        
        let prefix = isLast ? "└─>" : "├─>"
        FileLogger.shared.log("\(indent)\(prefix) [\(actualHierarchyNumber)] \(subjectName)")
        
        let nextIndent = indent + (isLast ? "    " : "│   ")
        
        let children = getChildSubjects(parentId: subjectId, connection: connection)
        let summaries = getSummaries(parentId: subjectId, connection: connection)
        
        // ✅ Check if subject has triplets OR summaries
        let hasTriplets = Self.subjectTripletMapping[subjectId] != nil && !Self.subjectTripletMapping[subjectId]!.isEmpty
        let hasSummaries = !summaries.isEmpty
        
        if hasTriplets || hasSummaries {
            
            let queryText = getQueryText(forSubjectId: subjectId, connection: connection)
            FileLogger.shared.log("\(nextIndent)[Q_xxx]: \"\(queryText)\"")
            
            // ✅ FIRST: Display summaries if they exist
            if hasSummaries {
                for (index, summary) in summaries.enumerated() {
                    let isLastItem = !hasTriplets && (index == summaries.count - 1) && children.isEmpty
                    let summaryPrefix = isLastItem ? "└─>" : "├─>"
                    FileLogger.shared.log("\(nextIndent)\(summaryPrefix) [\(summary.hierarchyNumber)] \(summary.name) \"\(summary.content)\"")
                }
            }
            
            // ✅ THEN: Display remaining triplets
            if let tripletList = Self.subjectTripletMapping[subjectId], !tripletList.isEmpty {
                
                for (index, tripletInfo) in tripletList.enumerated() {
                    
                    // ✅ UPDATE TIMESTAMP on access
                    Self.subjectTripletMapping[subjectId]?[index].timestamp = Date()
                    
                    let normalizedObject = normalizeForComparison(tripletInfo.object)
                    
                    let matchingChildren = children.filter { child in
                        let normalizedChildName = normalizeForComparison(child.name)
                        let normalizedChildNameAlt = normalizeSubjectName(child.name)
                        let normalizedObjectAlt = normalizeSubjectName(tripletInfo.object)
                        return normalizedChildName == normalizedObject || normalizedChildNameAlt == normalizedObjectAlt
                    }
                    
                    if !matchingChildren.isEmpty {
                        FileLogger.shared.log("   🔗 Found \(matchingChildren.count) children matching '\(tripletInfo.object)'")
                    }
                    
                    let hasChildrenForThisObject = !matchingChildren.isEmpty
                    let isLastTriplet = (index == tripletList.count - 1) && matchingChildren.isEmpty && children.isEmpty
                    let tripletPrefix = isLastTriplet ? "└─>" : "├─>"
                    
                    // ✅ Format timestamp for display
                    let formatter = DateFormatter()
                    formatter.dateFormat = "HH:mm:ss"
                    let timeStr = formatter.string(from: tripletInfo.timestamp)
                    
                    if tripletInfo.relation == "summarizes" {
                        FileLogger.shared.log("\(nextIndent)\(tripletPrefix) [\(tripletInfo.object)] (summarized) [\(timeStr)]")
                    } else {
                        let objectNumber = " [\(actualHierarchyNumber).\(index + 1)]"
                        FileLogger.shared.log("\(nextIndent)\(tripletPrefix) [R_\(index + 1)] \(tripletInfo.relation) → \(tripletInfo.object) (accessed: \(timeStr))\(objectNumber)")
                    }
                    
                    if hasChildrenForThisObject {
                        // ✅ Use proper indentation - add extra spacing for child clarity
                        let relationIndent = nextIndent + "    "
                        
                        for (childIndex, child) in matchingChildren.enumerated() {
                            var childActualNumber = "\(actualHierarchyNumber).\(index + 1)"
                            do {
                                let childHierarchyQuery = """
                                    MATCH (s:Subject {id: '\(child.id)'})
                                    RETURN s.hierarchy_number
                                """
                                let childResult = try connection.query(childHierarchyQuery)
                                if try childResult.hasNext(), let childTuple = try childResult.getNext(),
                                   let childDbNumber = try? childTuple.getValue(0) as? String, !childDbNumber.isEmpty {
                                    childActualNumber = childDbNumber
                                    FileLogger.shared.log("   🔍 Child '\(child.name)' DB number: \(childDbNumber)")
                                }
                            } catch {}
                            
                            printSubjectWithHierarchy(
                                subjectId: child.id,
                                subjectName: child.name,
                                level: childActualNumber,
                                indent: relationIndent,
                                connection: connection,
                                allSubjects: allSubjects,
                                isLast: childIndex == matchingChildren.count - 1,
                                visitedSubjects: visited
                            )
                        }
                    }
                }
            }
            
        } else {
            // ✅ No triplets in memory - check for specific triplet
            if let (object, relation, queryText) = getSpecificTripletForSubject(subjectId: subjectId, connection: connection) {
                FileLogger.shared.log("\(nextIndent)[Q_xxx]: \"\(queryText)\"")
                
                if relation == "summarizes" {
                    FileLogger.shared.log("\(nextIndent)└─> [\(object)] (summarized)")
                } else {
                    FileLogger.shared.log("\(nextIndent)└─> [R_xxx] \(relation) → \(object) (accessed: 1.0x)")
                }
            }
            
            // ✅ Display child subjects if no triplets
            if !children.isEmpty {
                let childIndent = nextIndent + "    "
                
                for (childIndex, child) in children.enumerated() {
                    var childActualNumber = "\(actualHierarchyNumber).\(childIndex + 1)"
                    do {
                        let childHierarchyQuery = """
                            MATCH (s:Subject {id: '\(child.id)'})
                            RETURN s.hierarchy_number
                        """
                        let childResult = try connection.query(childHierarchyQuery)
                        if try childResult.hasNext(), let childTuple = try childResult.getNext(),
                           let childDbNumber = try? childTuple.getValue(0) as? String, !childDbNumber.isEmpty {
                            childActualNumber = childDbNumber
                        }
                    } catch {}
                    
                    printSubjectWithHierarchy(
                        subjectId: child.id,
                        subjectName: child.name,
                        level: childActualNumber,
                        indent: childIndent,
                        connection: connection,
                        allSubjects: allSubjects,
                        isLast: childIndex == children.count - 1,
                        visitedSubjects: visited
                    )
                }
            }
            
            // ✅ Display summaries if exist (even without triplets)
            if !summaries.isEmpty {
                for (index, summary) in summaries.enumerated() {
                    let isLastSummary = (index == summaries.count - 1)
                    let summaryPrefix = isLastSummary ? "└─>" : "├─>"
                    FileLogger.shared.log("\(nextIndent)\(summaryPrefix) [\(summary.hierarchyNumber)] \(summary.name) \"\(summary.content)\"")
                }
            }
        }
    }

    private func getSummaries(parentId: String, connection: Connection) -> [(id: String, name: String, hierarchyNumber: String, content: String)] {
        var summaries: [(id: String, name: String, hierarchyNumber: String, content: String)] = []
        
        do {
            let query = """
                MATCH (s:Subject {parent_id: '\(parentId)', type: 'summary'})
                RETURN s.id, s.name, s.hierarchy_number, s.summary_content
                ORDER BY s.hierarchy_number
            """
            
            let result = try connection.query(query)
            while try result.hasNext() {
                if let tuple = try result.getNext() {
                    let id = (try? tuple.getValue(0) as? String) ?? ""
                    let name = (try? tuple.getValue(1) as? String) ?? "[SUMMARY]"
                    let hierarchyNumber = (try? tuple.getValue(2) as? String) ?? ""
                    let content = (try? tuple.getValue(3) as? String) ?? ""
                    
                    if !id.isEmpty && !content.isEmpty {
                        summaries.append((id, name, hierarchyNumber, content))
                    }
                }
            }
        } catch {
            FileLogger.shared.log("Error getting summaries: \(error)")
        }
        
        return summaries
    }
    
    private func getQueryText(forSubjectId subjectId: String, connection: Connection) -> String {
        do {
            let query = """
                MATCH (q:Query)-[:HAS_TRIPLET]->(t:Triplet)
                MATCH (s:Subject {id: '\(subjectId)'})
                WHERE t.subject = s.name
                RETURN q.query_text
                ORDER BY q.timestamp DESC
                LIMIT 1
            """
            
            let result = try connection.query(query)
            if try result.hasNext(), let tuple = try result.getNext() {
                return (try? tuple.getValue(0) as? String) ?? "Unknown query"
            }
        } catch {
            FileLogger.shared.log("⚠️ Error getting query text: \(error)")
        }
        return "Unknown query"
    }

    // ✅ NEW: Get the specific triplet for this subject
    private func getSpecificTripletForSubject(
        subjectId: String,
        connection: Connection
    ) -> (object: String, relation: String, queryText: String)? {
        
        if let tripletInfoList = Self.subjectTripletMapping[subjectId], let first = tripletInfoList.first {
            do {
                let queryResult = try connection.query("MATCH (q:Query) RETURN q.query_text ORDER BY q.timestamp DESC LIMIT 1")
                if try queryResult.hasNext(), let tuple = try queryResult.getNext() {
                    let queryText = (try? tuple.getValue(0) as? String) ?? "Unknown query"
                    return (first.object, first.relation, queryText)  // ✅ Access by name
                }
            } catch {
                // Fallback
            }
            return (first.object, first.relation, "Unknown query")
        }
        
        return nil
    }
    // ✅ NEW: Get direct children of a subject
    private func getChildSubjects(
        parentId: String,
        connection: Connection
    ) -> [(id: String, name: String)] {
        do {
            let query = """
                MATCH (s:Subject {parent_id: '\(parentId)'})
                RETURN s.id, s.name
                ORDER BY s.hierarchy_number
            """
            
            let result = try connection.query(query)
            var children: [(String, String)] = []
            
            while try result.hasNext() {
                if let tuple = try result.getNext() {
                    let id = (try? tuple.getValue(0) as? String) ?? ""
                    let name = (try? tuple.getValue(1) as? String) ?? ""
                    if !id.isEmpty {
                        children.append((id, name))
                    }
                }
            }
            
            return children
        } catch {
            return []
        }
    }
    // MARK: - Find Root Subjects

    private func findRootSubjects(
        subjects: [(id: String, name: String, keywords: [String])],
        connection: Connection
    ) -> [(id: String, name: String, keywords: [String])] {
        
        var roots: [(id: String, name: String, keywords: [String])] = []
        
        for subject in subjects {
            // Check if this subject has no parent
            let checkQuery = """
                MATCH (s:Subject {id: '\(subject.id)'})-[:CHILD_OF]->()
                RETURN count(*) as count
            """
            
            do {
                let result = try connection.query(checkQuery)
                if try result.hasNext(), let tuple = try result.getNext() {
                    let count = (try? tuple.getValue(0) as? Int64) ?? 0
                    
                    if count == 0 {
                        roots.append(subject)
                    }
                }
            } catch {
                roots.append(subject) // If error, assume it's a root
            }
        }
        
        return roots.isEmpty ? subjects : roots
    }

    // MARK: - Print Subject Recursively

    private func printSubjectRecursive(
        subject: (id: String, name: String, keywords: [String]),
        level: String,
        indent: String,
        connection: Connection,
        isLast: Bool
    ) {
        let prefix = isLast ? "└─>" : "├─>"
        
        FileLogger.shared.log("\(indent)\(prefix) [\(level)] \(subject.name)")
        
        if let summaryInfo = getSummaryInfo(subjectId: subject.id, connection: connection) {
            let summaryIndent = indent + (isLast ? "    " : "│   ")
            FileLogger.shared.log("\(summaryIndent)└─> [\(summaryInfo.hierarchyNumber)] \(summaryInfo.name) \"\(summaryInfo.content)\"")
            return
        }

        
        // Get queries for this subject
        let queries = getQueriesAndTripletsForSubject(
            subjectId: subject.id,
            subjectIndex: 0,
            connection: connection
        )
        
        let nextIndent = indent + (isLast ? "    " : "│   ")
        
        // Print queries
        for (qIndex, query) in queries.enumerated() {
            let isLastQuery = (qIndex == queries.count - 1)
            let qPrefix = isLastQuery ? "└─>" : "├─>"
            
            FileLogger.shared.log("\(nextIndent)[Q_\(query.queryId)]: \"\(query.queryText)\"")
            FileLogger.shared.log("\(nextIndent)\(qPrefix) [R_\(query.responseId)] \(query.relation) → [\(level).\(qIndex + 1)] \(query.object) (accessed: 1.0x)")
            
            // Check if this object is a child subject
            let childSubjects = findChildSubjects(
                parentId: subject.id,
                objectName: query.object,
                connection: connection
            )
            
            for (childIndex, childSubject) in childSubjects.enumerated() {
                let childLevel = "\(level).\(qIndex + 1).\(childIndex + 1)"
                let childIndent = nextIndent + "    "
                
                printSubjectRecursive(
                    subject: childSubject,
                    level: childLevel,
                    indent: childIndent,
                    connection: connection,
                    isLast: childIndex == childSubjects.count - 1
                )
            }
        }
    }

    // MARK: - Find Child Subjects

    private func findChildSubjects(
        parentId: String,
        objectName: String,
        connection: Connection
    ) -> [(id: String, name: String, keywords: [String])] {
        
        let query = """
            MATCH (parent:Subject {id: '\(parentId)'})<-[:CHILD_OF]-(child:Subject)
            WHERE toLower(child.name) = toLower('\(escapeForCypher(objectName))')
            RETURN child.id, child.name, child.keywords
        """
        
        do {
            let result = try connection.query(query)
            var children: [(id: String, name: String, keywords: [String])] = []
            
            while try result.hasNext() {
                if let tuple = try result.getNext() {
                    let id = (try? tuple.getValue(0) as? String) ?? ""
                    let name = (try? tuple.getValue(1) as? String) ?? ""
                    let keywordsStr = (try? tuple.getValue(2) as? String) ?? ""
                    let keywords = keywordsStr.components(separatedBy: ", ")
                    
                    children.append((id, name, keywords))
                }
            }
            
            return children
            
        } catch {
            return []
        }
    }
   // MARK: - Build Hierarchy Map

    private struct HierarchyNode {
        let subject: String
        let queries: [(queryId: String, queryText: String, relation: String, object: String, path: String)]
        var children: [String: HierarchyNode] = [:]
    }

    private func buildHierarchyMap(
        triplets: [Triplet],
        subjects: [(id: String, name: String, keywords: [String])]
    ) -> [String: HierarchyNode] {
        
        var map: [String: HierarchyNode] = [:]
        
        // Group triplets by subject
        var subjectTriplets: [String: [Triplet]] = [:]
        for triplet in triplets {
            let subject = triplet.subject
            if subjectTriplets[subject] == nil {
                subjectTriplets[subject] = []
            }
            subjectTriplets[subject]?.append(triplet)
        }
        
        // Build nodes
        var pathCounter = 1
        for (subject, triplets) in subjectTriplets {
            var queries: [(String, String, String, String, String)] = []
            
            for (index, triplet) in triplets.enumerated() {
                let queryId = "896199095_\(String(format: "%03d", pathCounter))"
                let path = "1.1.\(pathCounter)"
                queries.append((
                    queryId,
                    "What is Machine Learning?", // You'll need to get actual query text
                    triplet.relation,
                    triplet.object,
                    path
                ))
                pathCounter += 1
            }
            
            map[subject] = HierarchyNode(subject: subject, queries: queries)
        }
        
        return map
    }

    // MARK: - Print Hierarchy Recursively

    private func printHierarchyRecursive(
        level: String,
        hierarchyMap: [String: HierarchyNode],
        connection: Connection,
        indent: String
    ) {
        
        for (subject, node) in hierarchyMap {
            FileLogger.shared.log("\(indent)└─> [\(level)] \(subject)")
            
            // Print queries for this subject
            for (index, query) in node.queries.enumerated() {
                let queryIndent = indent + "    "
                FileLogger.shared.log("\(queryIndent)[Q_\(query.0)]: \"\(query.1)\"")
                FileLogger.shared.log("\(queryIndent)└─> [R_\(query.0)] \(query.2) → [\(query.4)] \(query.3) (accessed: 1.0x)")
                
                // If the object matches another subject, recurse
                if let childNode = hierarchyMap[query.3] {
                    let childLevel = "\(query.4).1"
                    printHierarchyRecursive(
                        level: childLevel,
                        hierarchyMap: [query.3: childNode],
                        connection: connection,
                        indent: queryIndent + "    "
                    )
                }
            }
        }
    }

    // MARK: - Get All Triplets for Topic

    private func getAllTripletsForTopic(topicId: String, connection: Connection) -> [Triplet] {
        do {
            let query = """
                MATCH (t:Topic {id: '\(topicId)'})-[:CONTAINS]->(s:Subject)<-[:SUBJECT_RELATES_TO]-(r:QueryRelationship)<-[:ASKS_ABOUT]-(q:Query)-[:HAS_TRIPLET]->(tr:Triplet)
                RETURN tr.subject, tr.relation, tr.object
            """
            
            let result = try connection.query(query)
            var triplets: [Triplet] = []
            
            while try result.hasNext() {
                if let tuple = try result.getNext() {
                    let subject = (try? tuple.getValue(0) as? String) ?? ""
                    let relation = (try? tuple.getValue(1) as? String) ?? ""
                    let object = (try? tuple.getValue(2) as? String) ?? ""
                    
                    if !subject.isEmpty && !object.isEmpty {
                        triplets.append(Triplet(subject: subject, relation: relation, object: object))
                    }
                }
            }
            
            return triplets
            
        } catch {
            return []
        }
    }

    // MARK: - Extract All Keywords

    private func extractAllKeywords(from hierarchyMap: [String: HierarchyNode]) -> [String] {
        var keywords: Set<String> = []
        
        for (subject, _) in hierarchyMap {
            let words = subject.components(separatedBy: " ")
            keywords.formUnion(words.map { $0 })
        }
        
        return Array(keywords)
    }
    // MARK: - Query and Triplet Info

    private struct QueryTripletInfo {
        let queryId: String
        let queryText: String
        let responseId: String
        let relation: String
        let object: String
    }

   

    // MARK: - Get Triplets for Subject with Query Info

    private func getTripletsForSubject(subjectId: String, connection: Connection) -> [TripletWithQuery] {
        do {
            let query = """
                MATCH (s:Subject {id: '\(subjectId)'})<-[:SUBJECT_RELATES_TO]-(r:QueryRelationship)<-[:ASKS_ABOUT]-(q:Query)-[:HAS_TRIPLET]->(t:Triplet)
                RETURN t.subject, t.relation, t.object, q.text as query_text
            """
            
            let result = try connection.query(query)
            var triplets: [TripletWithQuery] = []
            
            while try result.hasNext() {
                if let tuple = try result.getNext() {
                    let subject = (try? tuple.getValue(0) as? String) ?? ""
                    let relation = (try? tuple.getValue(1) as? String) ?? ""
                    let object = (try? tuple.getValue(2) as? String) ?? ""
                    let queryText = (try? tuple.getValue(3) as? String) ?? "Unknown query"
                    
                    if !subject.isEmpty && !object.isEmpty {
                        triplets.append(TripletWithQuery(
                            subject: subject,
                            relation: relation,
                            object: object,
                            queryText: queryText
                        ))
                    }
                }
            }
            
            return triplets
            
        } catch {
            FileLogger.shared.log("❌ Error getting triplets: \(error)")
            return []
        }
    }
    // MARK: - Determine Topic Name
    private func determineTopicName(from query: String, keywords: [String]) -> String {
        let lowercased = query.lowercased()
        
        // Try to extract multi-word topic from query patterns
        let patterns = [
            "what is ([\\w\\s]+?)\\s*(?:in|\\?|$)",
            "what are ([\\w\\s]+?)\\s*(?:in|\\?|$)",
            "tell me about ([\\w\\s]+?)\\s*(?:in|\\?|$)"
        ]
        
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
               let match = regex.firstMatch(in: lowercased, range: NSRange(lowercased.startIndex..., in: lowercased)),
               match.numberOfRanges > 1,
               let range = Range(match.range(at: 1), in: lowercased) {
                
                var topic = String(lowercased[range])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                
                // Remove articles
                for prefix in ["a ", "an ", "the "] {
                    if topic.hasPrefix(prefix) {
                        topic = String(topic.dropFirst(prefix.count))
                    }
                }
                
                if topic.count >= 3 {
                    FileLogger.shared.log("   ✅ Topic extracted: \(topic.capitalized)")
                    return topic.split(separator: " ").map { $0.capitalized }.joined(separator: " ")
                }
            }
        }
        
        // Fallback: combine first two meaningful keywords
        let skipWords: Set<String> = ["a", "an", "the", "what", "is", "are", "in", "chemistry"]
        let meaningful = keywords.filter { !skipWords.contains($0.lowercased()) && $0.count >= 3 }
        
        if meaningful.count >= 2 {
            return "\(meaningful[0].capitalized) \(meaningful[1].capitalized)"
        } else if let first = meaningful.first {
            return first.capitalized
        }
        
        return "General Knowledge"
    }
    private func ensureDomainExists(domain: String) throws {
        guard let conn = kuzuManager.connection else {
            throw NSError(domain: "QueryProcessor", code: -1)
        }
        
        let checkQuery = """
            MATCH (d:Domain {name: '\(domain)'})
            RETURN d.id
        """
        
        let result = try conn.query(checkQuery)
        
        if !(try result.hasNext()) {
            let domainId = String(Int(Date().timeIntervalSince1970))
            try kuzuManager.insertDomain(id: domainId, name: domain)
        }
    }
    
    // MARK: - Topic Matching
    
    private struct TopicMatchResult {
        let exists: Bool
        let topicId: String?
        let score: Double
    }
    
    // MARK: - Topic Matching (IMPROVED)

    private func matchTopic(
        topicName: String,
        keywords: [String],
        inDomain domain: String
    ) throws -> TopicMatchResult {
        
        guard let conn = kuzuManager.connection else {
            throw NSError(domain: "QueryProcessor", code: -1)
        }
        
        FileLogger.shared.log("\n🔍 SEARCHING FOR TOPIC MATCH")
        FileLogger.shared.log("   Looking for: '\(topicName)' in domain '\(domain)'")
        FileLogger.shared.log("   Query keywords: \(keywords.joined(separator: ", "))")
        
        let query = """
            MATCH (d:Domain {name: '\(escapeForCypher(domain))'})-[:HAS_TOPIC]->(t:Topic)
            RETURN t.id, t.name, t.keywords
        """
        
        let result = try conn.query(query)
        
        var bestMatch: (id: String, score: Double)? = nil
        
        while try result.hasNext() {
            if let tuple = try result.getNext() {
                let existingTopicId = (try? tuple.getValue(0) as? String) ?? ""
                let existingTopicName = (try? tuple.getValue(1) as? String) ?? ""
                
                FileLogger.shared.log("\n   📊 Comparing with existing topic: '\(existingTopicName)'")
                
                // Get existing keywords
                var existingKeywords: [String] = []
                if let keywordsValue = try? tuple.getValue(2) {
                    // Handle both String and [String] types
                    if let keywordsStr = keywordsValue as? String {
                        existingKeywords = keywordsStr.components(separatedBy: ", ")
                    } else if let keywordsArray = keywordsValue as? [String] {
                        existingKeywords = keywordsArray
                    }
                }
                
                FileLogger.shared.log("      Existing keywords: \(existingKeywords.joined(separator: ", "))")
                
                // ✅ STRATEGY 1: Exact name match (case-insensitive)
                let normalizedTopicName = topicName.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
                let normalizedExistingName = existingTopicName.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)

                let exactMatch = normalizedTopicName == normalizedExistingName
                FileLogger.shared.log("      Exact match: \(exactMatch ? "YES ✅" : "NO")")

                if exactMatch {
                    FileLogger.shared.log("      ✅ EXACT MATCH FOUND!")
                    return TopicMatchResult(
                        exists: true,
                        topicId: existingTopicId,
                        score: 1.0
                    )
                }

                // ✅ STRATEGY 1.5: Check if topic name appears as an OBJECT in this topic
                let objectCheckQuery = """
                    MATCH (t:Topic {id: '\(existingTopicId)'})-[:CONTAINS]->(s:Subject)
                    WHERE s.triplet_object CONTAINS '\(escapeForCypher(normalizedTopicName))'
                    RETURN count(s) as count
                """

                do {
                    let objResult = try conn.query(objectCheckQuery)
                    if try objResult.hasNext(), let objTuple = try objResult.getNext() {
                        let count = Int((try? objTuple.getValue(0) as? Int64) ?? 0)
                        if count > 0 {
                            FileLogger.shared.log("      ✅ OBJECT MATCH! '\(topicName)' found as object in topic '\(existingTopicName)'")
                            return TopicMatchResult(
                                exists: true,
                                topicId: existingTopicId,
                                score: 0.95
                            )
                        }
                    }
                } catch {
                    FileLogger.shared.log("      ⚠️ Error checking object match: \(error)")
                }
                
                // ✅ STRATEGY 2: Keyword-based matching (PRIMARY METHOD)
                let existingKeywordSet = Set(existingKeywords.map { $0.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) })
                let queryKeywordSet = Set(keywords.map { $0.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) })
                
                let keywordOverlap = existingKeywordSet.intersection(queryKeywordSet)
                
                // Calculate keyword similarity (Jaccard similarity)
                let union = existingKeywordSet.union(queryKeywordSet)
                let keywordSimilarity = !union.isEmpty ? Double(keywordOverlap.count) / Double(union.count) : 0.0
                
                FileLogger.shared.log("      Keyword overlap: \(keywordOverlap.count) keywords")
                FileLogger.shared.log("      Keywords matched: \(Array(keywordOverlap).joined(separator: ", "))")
                FileLogger.shared.log("      Keyword similarity: \(String(format: "%.2f", keywordSimilarity))")
                
                // ✅ STRATEGY 3: Name similarity (SECONDARY METHOD)
                let nameSimilarity = calculateStringSimilarity(normalizedTopicName, normalizedExistingName)
                FileLogger.shared.log("      Name similarity: \(String(format: "%.2f", nameSimilarity))")
                
                // ✅ MATCHING LOGIC (Updated for better accuracy):
                var matchScore: Double = 0.0
                var matchReason = ""
                
                if keywordOverlap.count >= 1 {
                    // At least 1 keyword matches - strong signal!
                    matchScore = max(keywordSimilarity * 0.7 + nameSimilarity * 0.3, keywordSimilarity)
                    matchReason = "Keyword overlap (\(keywordOverlap.count) keywords)"
                    
                    FileLogger.shared.log("      ✅ KEYWORD MATCH! Reason: \(matchReason)")
                    FileLogger.shared.log("      Match score: \(String(format: "%.2f", matchScore))")
                    
                    // Track best match
                    if bestMatch == nil || matchScore > bestMatch!.score {
                        bestMatch = (existingTopicId, matchScore)
                    }
                    
                } else if nameSimilarity >= 0.8 {
                    // High name similarity as fallback
                    matchScore = nameSimilarity
                    matchReason = "High name similarity"
                    
                    FileLogger.shared.log("      ⚠️ NAME MATCH (no keyword overlap)")
                    FileLogger.shared.log("      Match score: \(String(format: "%.2f", matchScore))")
                    
                    if bestMatch == nil || matchScore > bestMatch!.score {
                        bestMatch = (existingTopicId, matchScore)
                    }
                }
            }
        }
        
        // Return best match if found
        if let match = bestMatch, match.score >= 1.5{
            FileLogger.shared.log("\n   ✅ BEST MATCH FOUND with score: \(String(format: "%.2f", match.score))")
            return TopicMatchResult(
                exists: true,
                topicId: match.id,
                score: match.score
            )
        }
        
        FileLogger.shared.log("\n   ❌ No matching topic found in domain '\(domain)'")
        return TopicMatchResult(exists: false, topicId: nil, score: 0.0)
    }    // MARK: - String Similarity
    
    private func calculateStringSimilarity(_ str1: String, _ str2: String) -> Double {
        let s1 = str1.lowercased()
        let s2 = str2.lowercased()
        
        if s1 == s2 { return 1.0 }
        if s1.contains(s2) || s2.contains(s1) { return 0.9 }
        
        let words1 = Set(s1.components(separatedBy: " "))
        let words2 = Set(s2.components(separatedBy: " "))
        
        let intersection = words1.intersection(words2).count
        let union = words1.union(words2).count
        
        return union > 0 ? Double(intersection) / Double(union) : 0.0
    }
    
    // MARK: - Check Triplet Sufficiency
    
    private func checkTripletSufficiency(
        query: String,
        triplets: [Triplet]
    ) async -> (isSufficient: Bool, reason: String) {
        
        FileLogger.shared.log("\n🔍 Checking triplet sufficiency using LLM...")
        
        let tripletList = triplets.enumerated().map { index, triplet in
            "\(index + 1). (\(triplet.subject)) --[\(triplet.relation)]--> (\(triplet.object))"
        }.joined(separator: "\n")
        
        let prompt = """
        You are a knowledge sufficiency evaluator. Given a user query and a set of knowledge triplets, determine if the triplets contain SUFFICIENT information to answer the query comprehensively.
        
        User Query: "\(query)"
        
        Available Knowledge Triplets:
        \(tripletList)
        
        Your task:
        1. Analyze if the triplets collectively provide enough information to answer the query
        2. Consider:
           - Does it cover the main concept?
           - Are key relationships explained?
           - Is there enough detail for a complete answer?
        
        3. Return STRICT JSON only:
        {
          "sufficient": true/false,
          "reason": "Brief explanation"
        }
        """
        
        do {
            let response = try await geminiService.sendMessage(prompt)
            
            let cleanJSON = response
                .replacingOccurrences(of: "```json", with: "")
                .replacingOccurrences(of: "```", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            
            guard let jsonData = cleanJSON.data(using: .utf8) else {
                return (false, "Failed to parse response")
            }
            
            let decoder = JSONDecoder()
            let sufficiencyResult = try decoder.decode(SufficiencyResponse.self, from: jsonData)
            
            FileLogger.shared.log("   Sufficient: \(sufficiencyResult.sufficient ? "YES ✅" : "NO ❌")")
            FileLogger.shared.log("   Reason: \(sufficiencyResult.reason)")
            
            return (sufficiencyResult.sufficient, sufficiencyResult.reason)
            
        } catch {
            FileLogger.shared.log("❌ Sufficiency check error: \(error.localizedDescription)")
            return (false, "Could not verify sufficiency")
        }
    }

    // MARK: - ENHANCED LOCAL RAG (COMPLETE FLOW)

    private func performLocalRAG(
        query: String,
        topicId: String,
        topicName: String,
        domain: String,
        userClassification: UserClassification,
        keywords: [String],
        preprocessed: PreprocessedQuery
    ) async throws -> (response: String, hierarchy: [(id: String, name: String, keywords: [String])]) {
        
        FileLogger.shared.log("\n🏠 STEP 4: LOCAL RAG (Enhanced Multi-Layer System)")
        
        guard let conn = kuzuManager.connection else {
            throw NSError(domain: "QueryProcessor", code: -1)
        }
        
        // ═══════════════════════════════════════════════════════════
        // STEP 1: IDENTIFY NODE IN LOCAL RAG
        // ═══════════════════════════════════════════════════════════
        
        FileLogger.shared.log("\n📍 STEP 1: IDENTIFY NODE")
        
        let subjects = try searchSubjectsInTopic(
            topicId: topicId,
            query: query,
            keywords: keywords
        )
        
        FileLogger.shared.log("   Subjects Found: \(subjects.count)")
        
        // Get ALL triplets for this topic (from in-memory + database)
        let allTriplets = try retrieveAllTripletsForTopic(topicId: topicId, connection: conn)
        
        FileLogger.shared.log("   Triplets Found: \(allTriplets.count)")
        
        if allTriplets.isEmpty {
            FileLogger.shared.log("   ❌ No triplets → Fallback to GLOBAL RAG")
            return try await performGlobalRAG(
                query: query,
                domain: domain,
                topicInfo: TopicInfo(name: topicName, keywords: keywords, themes: []),
                userClassification: userClassification,
                preprocessed: preprocessed
            )
        }
        
        // ═══════════════════════════════════════════════════════════
        // STEP 2: LABEL KEYWORDS (K1, K2, K3...)
        // ═══════════════════════════════════════════════════════════
        
        FileLogger.shared.log("\n🏷️ STEP 2: LABEL KEYWORDS")
        
        let labeledKeywords = KeywordLabeler.shared.labelKeywords(keywords)
        
        FileLogger.shared.log("   Labeled: \(KeywordLabeler.shared.formatLabeled(labeledKeywords))")
        
        // ═══════════════════════════════════════════════════════════
        // STEP 3: CHECK KEYWORD SUFFICIENCY
        // ═══════════════════════════════════════════════════════════
        
        FileLogger.shared.log("\n📊 STEP 3: CHECK KEYWORD SUFFICIENCY")
        
        let sufficiencyResult = await KeywordSufficiencyChecker.shared.checkSufficiency(
            labeledKeywords: labeledKeywords,
            triplets: allTriplets,
            query: query
        )
        
        // ═══════════════════════════════════════════════════════════
        // BRANCH A: SUFFICIENT → CLASSIFY & FETCH
        // ═══════════════════════════════════════════════════════════
        // ═══════════════════════════════════════════════════════════
        // BRANCH A: SUFFICIENT → CLASSIFY & FETCH + EXPAND
        // ═══════════════════════════════════════════════════════════

        if sufficiencyResult.isSufficient {
            FileLogger.shared.log("\n✅ SUFFICIENCY: YES (Coverage: \(String(format: "%.2f", sufficiencyResult.coverageRatio)))")
            
            // STEP 3A: CLASSIFY FETCHING OPERATION
            FileLogger.shared.log("\n🎯 STEP 3A: CLASSIFY FETCHING OPERATION")
            
            let fetchingOperation = FetchingOperationManager.shared.classifyOperation(
                keywordCoverage: sufficiencyResult.keywordCoverage,
                labeledKeywords: labeledKeywords
            )
            
            FileLogger.shared.log("   Operation: \(fetchingOperation.description)")
            
            // STEP 3B: EXECUTE FETCH
            FileLogger.shared.log("\n🔄 STEP 3B: EXECUTE FETCH")
            
            let fetchResult = FetchingOperationManager.shared.executeFetch(
                operation: fetchingOperation,
                triplets: allTriplets,
                labeledKeywords: labeledKeywords,
                query: query
            )
            
            // INCREMENT COUNTERS
            KeywordUsageTracker.shared.incrementKeywords(keywords)
            
            // ✅ NEW: CHECK IF QUERY ASKS FOR MORE SPECIFIC DETAILS
            let needsExpansion = checkIfNeedsExpansion(query: query, existingTriplets: allTriplets)
            
            if needsExpansion {
                FileLogger.shared.log("\n🌐 QUERY NEEDS EXPANSION - Retrieving additional details")
                
                // Call Gemini for more specific details
                let expansionPrompt = """
                The user asked: "\(query)"
                
                We have basic information about: \(keywords.joined(separator: ", "))
                
                Provide MORE SPECIFIC details, examples, or explanations that go deeper into this topic.
                Keep the response focused and concise (3-4 sentences).
                """
                
                do {
                    let additionalContent = try await geminiService.sendMessage(expansionPrompt)
                    FileLogger.shared.log("   ✅ Retrieved expansion content: \(additionalContent.count) chars")
                    
                    // Extract new triplets
                    let newTriplets = await extractTriplets(
                        from: additionalContent,
                        query: query,
                        mainTopic: topicName
                    )
                    
                    if !newTriplets.isEmpty {
                        FileLogger.shared.log("   ✅ Extracted \(newTriplets.count) expansion triplets")
                        
                        // Store and build hierarchy
                        let queryId = try kuzuManager.insertQueryWithMetadata(
                            queryText: query,
                            keywords: keywords,
                            domain: domain,
                            complexity: 0.5,
                            relatedSubjectId: topicId,
                            relationType: "expands"
                        )
                        
                        try storeTriplets(newTriplets, forQuery: queryId)
                        
                        let newSubjects = try await buildSubjectHierarchy(
                            triplets: newTriplets,
                            underTopic: topicId,
                            queryKeywords: keywords
                        )
                        
                        FileLogger.shared.log("   ✅ Created \(newSubjects.count) expansion subjects")
                    }
                    
                } catch {
                    FileLogger.shared.log("   ⚠️ Error during expansion: \(error)")
                }
            }
            
            if let firstSubject = subjects.first {
                let queryId = try kuzuManager.insertQueryWithMetadata(
                    queryText: query,
                    keywords: keywords,
                    domain: domain,
                    complexity: 0.5,
                    relatedSubjectId: firstSubject.id,
                    relationType: "retrieves_from"
                )
                FileLogger.shared.log("   ✅ Query stored: \(queryId)")
            }
            
            FileLogger.shared.log("\n✅ LOCAL RAG SUCCESS - Returning fetched response")
            
            return (fetchResult.response, subjects)
        }
        // ═══════════════════════════════════════════════════════════
        // BRANCH B: INSUFFICIENT → CHECK AMBIGUITY & RETRIEVE MORE
        // ═══════════════════════════════════════════════════════════
        
        FileLogger.shared.log("\n❌ SUFFICIENCY: NO (Coverage: \(String(format: "%.2f", sufficiencyResult.coverageRatio)))")
        FileLogger.shared.log("   Missing Keywords: \(sufficiencyResult.missingKeywords.joined(separator: ", "))")
        
        // STEP 4: CHECK USER-SPECIFIC AMBIGUITY
        FileLogger.shared.log("\n🔍 STEP 4: CHECK AMBIGUITY (User-Specific)")
        
        let ambiguityResult = await AmbiguityDetector.shared.checkAmbiguity(
            query: query,
            userClassification: userClassification,
            domain: domain
        )
        
        if ambiguityResult.overallAmbiguous {
            FileLogger.shared.log("   ⚠️ AMBIGUOUS QUERY DETECTED")
            FileLogger.shared.log("   Reason: \(ambiguityResult.reason)")
            
            // Could add clarification request here, but for now continue to retrieval
        } else {
            FileLogger.shared.log("   ✅ Query is clear - proceeding to content retrieval")
        }
        
        // STEP 5: RETRIEVE ADDITIONAL CONTENT FROM GEMINI
        FileLogger.shared.log("\n🌐 STEP 5: RETRIEVE ADDITIONAL CONTENT")
        
        // Build a targeted prompt for missing keywords
        let missingKeywordsStr = sufficiencyResult.missingKeywords
            .compactMap { label in
                labeledKeywords.first(where: { $0.label == label })?.keyword
            }
            .joined(separator: ", ")
        
        FileLogger.shared.log("   Missing keyword content needed for: \(missingKeywordsStr)")
        
        let additionalContentPrompt = """
        Provide brief information specifically about: \(missingKeywordsStr)
        
        Context: The user asked "\(query)"
        Domain: \(domain)
        
        Focus ONLY on the missing aspects: \(missingKeywordsStr)
        Keep the response concise (2-3 sentences per keyword).
        """
        
        do {
            let additionalContent = try await geminiService.sendMessage(additionalContentPrompt)
            FileLogger.shared.log("   ✅ Retrieved additional content: \(additionalContent.count) chars")
            
            // Extract new triplets from additional content
            let newTriplets = await extractTriplets(
                from: additionalContent,
                query: query,
                mainTopic: topicName
            )
            
            FileLogger.shared.log("   ✅ Extracted \(newTriplets.count) new triplets")
            
            if !newTriplets.isEmpty {
                // Store new triplets and build hierarchy
                let queryId = try kuzuManager.insertQueryWithMetadata(
                    queryText: query,
                    keywords: keywords,
                    domain: domain,
                    complexity: 0.5,
                    relatedSubjectId: topicId,
                    relationType: "expands"
                )
                
                try storeTriplets(newTriplets, forQuery: queryId)
                
                let newSubjects = try await buildSubjectHierarchy(
                    triplets: newTriplets,
                    underTopic: topicId,
                    queryKeywords: keywords
                )
                
                FileLogger.shared.log("   ✅ Created \(newSubjects.count) new subjects")
                
                // STEP 6: RE-CHECK SUFFICIENCY WITH NEW CONTENT
                FileLogger.shared.log("\n🔄 STEP 6: RE-CHECK SUFFICIENCY")
                
                let combinedTriplets = allTriplets + newTriplets
                
                let newSufficiencyResult = await KeywordSufficiencyChecker.shared.checkSufficiency(
                    labeledKeywords: labeledKeywords,
                    triplets: combinedTriplets,
                    query: query
                )
                
                if newSufficiencyResult.isSufficient {
                    FileLogger.shared.log("   ✅ NOW SUFFICIENT (Coverage: \(String(format: "%.2f", newSufficiencyResult.coverageRatio)))")
                    
                    // Classify and fetch with expanded content
                    let fetchingOperation = FetchingOperationManager.shared.classifyOperation(
                        keywordCoverage: newSufficiencyResult.keywordCoverage,
                        labeledKeywords: labeledKeywords
                    )
                    
                    let fetchResult = FetchingOperationManager.shared.executeFetch(
                        operation: fetchingOperation,
                        triplets: combinedTriplets,
                        labeledKeywords: labeledKeywords,
                        query: query
                    )
                    
                    KeywordUsageTracker.shared.incrementKeywords(keywords)
                    
                    return (fetchResult.response, subjects + newSubjects)
                } else {
                    FileLogger.shared.log("   ❌ STILL INSUFFICIENT (Coverage: \(String(format: "%.2f", newSufficiencyResult.coverageRatio)))")
                    FileLogger.shared.log("   → Fallback to GLOBAL RAG")
                }
            }
            
        } catch {
            FileLogger.shared.log("   ❌ Error retrieving additional content: \(error)")
        }
        
        // ═══════════════════════════════════════════════════════════
        // FALLBACK: GLOBAL RAG
        // ═══════════════════════════════════════════════════════════
        
        FileLogger.shared.log("\n🌍 FALLBACK: GLOBAL RAG")
        
        return try await performGlobalRAG(
            query: query,
            domain: domain,
            topicInfo: TopicInfo(name: topicName, keywords: keywords, themes: []),
            userClassification: userClassification,
            preprocessed: preprocessed
        )
    }
    
    private func checkIfNeedsExpansion(query: String, existingTriplets: [Triplet]) -> Bool {
        let lowercased = query.lowercased()
        
        // Expansion indicators
        let expansionPhrases = [
            "give", "provide", "show", "list", "explain", "describe",
            "tell me about", "tell me more", "more about",
            "examples", "example", "details", "specific",
            "sentences", "information"
        ]
        
        // Check if query contains expansion phrases
        let needsExpansion = expansionPhrases.contains { phrase in
            lowercased.contains(phrase)
        }
        
        // Also check if asking for specific aspect that might need child nodes
        let hasSpecificRequest = lowercased.contains("about") ||
                                lowercased.contains("with") ||
                                lowercased.contains("starts with")
        
        return needsExpansion || hasSpecificRequest
    }
    // MARK: - Search Subjects in Topic
    
    private func searchSubjectsInTopic(
        topicId: String,
        query: String,
        keywords: [String]
    ) throws -> [(id: String, name: String, keywords: [String])] {
        
        guard let conn = kuzuManager.connection else { return [] }
        
        let searchQuery = """
            MATCH (t:Topic {id: '\(topicId)'})-[:CONTAINS]->(s:Subject)
            RETURN s.id, s.name, s.keywords
        """
        
        let result = try conn.query(searchQuery)
        var subjects: [(id: String, name: String, keywords: [String])] = []
        
        while try result.hasNext() {
            if let tuple = try result.getNext() {
                let id = (try? tuple.getValue(0) as? String) ?? ""
                let name = (try? tuple.getValue(1) as? String) ?? ""
                
                var subjectKeywords: [String] = []
                if let keywordsStr = try? tuple.getValue(2) as? String {
                    subjectKeywords = keywordsStr.components(separatedBy: ", ")
                }
                
                subjects.append((id, name, subjectKeywords))
            }
        }
        
        return subjects
    }
    
    
    // MARK: - Retrieve All Triplets for Topic (IN-MEMORY + DATABASE)

    private func retrieveAllTripletsForTopic(topicId: String, connection: Connection) throws -> [Triplet] {
        var allTriplets: [Triplet] = []
        
        // ✅ STEP 1: Get triplets from DATABASE (legacy storage)
        let query = """
            MATCH (t:Topic {id: '\(topicId)'})-[:CONTAINS]->(s:Subject)<-[:SUBJECT_RELATES_TO]-(r:QueryRelationship)<-[:ASKS_ABOUT]-(q:Query)-[:HAS_TRIPLET]->(tr:Triplet)
            RETURN tr.subject, tr.relation, tr.object
        """
        
        let result = try connection.query(query)
        
        while try result.hasNext() {
            if let tuple = try result.getNext() {
                let subject = (try? tuple.getValue(0) as? String) ?? ""
                let relation = (try? tuple.getValue(1) as? String) ?? ""
                let object = (try? tuple.getValue(2) as? String) ?? ""
                
                if !subject.isEmpty && !object.isEmpty {
                    allTriplets.append(Triplet(subject: subject, relation: relation, object: object))
                }
            }
        }
        
        FileLogger.shared.log("   📊 Retrieved \(allTriplets.count) triplets from DATABASE")
        
        // ✅ STEP 2: Get triplets from IN-MEMORY MAPPING
        // Get all subjects under this topic
        let subjectsQuery = """
            MATCH (t:Topic {id: '\(topicId)'})-[:CONTAINS*]->(s:Subject)
            WHERE s.type <> 'summary'
            RETURN s.id, s.name
        """
        
        let subjectsResult = try connection.query(subjectsQuery)
        var memoryTripletsCount = 0
        
        while try subjectsResult.hasNext() {
            if let tuple = try subjectsResult.getNext() {
                let subjectId = (try? tuple.getValue(0) as? String) ?? ""
                let subjectName = (try? tuple.getValue(1) as? String) ?? ""
                
                // Get triplets from memory for this subject
                if let tripletList = Self.subjectTripletMapping[subjectId] {
                    for tripletInfo in tripletList {
                        allTriplets.append(Triplet(
                            subject: subjectName,
                            relation: tripletInfo.relation,
                            object: tripletInfo.object
                        ))
                        memoryTripletsCount += 1
                    }
                }
            }
        }
        
        FileLogger.shared.log("   📊 Retrieved \(memoryTripletsCount) triplets from IN-MEMORY")
        FileLogger.shared.log("   📊 Total: \(allTriplets.count) triplets (DB + Memory)")
        
        return Array(Set(allTriplets))  // Remove duplicates
    }
    
    // MARK: - Build Response from Triplets
    
    private func buildResponseFromTriplets(
        triplets: [Triplet],
        matchType: String
    ) -> String {
        
        guard !triplets.isEmpty else {
            return "I don't have enough information about this topic yet."
        }
        
        var response = "**Based on what I learned before:**\n\n"
        
        // Build natural response
        for (index, triplet) in triplets.prefix(10).enumerated() {
            let naturalRelation = naturalizeRelation(triplet.relation)
            response += "• \(triplet.subject) \(naturalRelation) \(triplet.object)\n"
        }
        
        response += "\n_Retrieved from your knowledge base (Match: \(matchType))_✅"
        
        return response
    }
    
    // MARK: - Naturalize Relation
    
    private func naturalizeRelation(_ relation: String) -> String {
        switch relation.lowercased() {
        case "located_in": return "is located in"
        case "functions_as": return "functions as"
        case "generates": return "generates"
        case "uses": return "uses"
        case "created_by": return "was created by"
        default:
            return relation.replacingOccurrences(of: "_", with: " ")
        }
    }
    private func performGlobalRAG(
        query: String,
        domain: String,
        topicInfo: TopicInfo,
        userClassification: UserClassification,
        preprocessed: PreprocessedQuery
    ) async throws -> (response: String, hierarchy: [(id: String, name: String, keywords: [String])]) {
        
        FileLogger.shared.log("\n🌐 STEP 4: GLOBAL RAG (Calling API)")
        
        let filter = ContextFilterManager.shared.selectFilter(
            userClassification: userClassification,
            queryComplexity: preprocessed.queryComplexity
        )
        
        FileLogger.shared.log("   Selected Filter: \(filter.description)")
        
        // Two-step filtering process
        let filteredResponse = try await ContextFilterManager.shared.generateAndFilterContent(
            query: query,
            filter: filter
        )
        
        let response = filteredResponse.filteredContent
        FileLogger.shared.log("   Final Response: \(response.count) chars")
        
        // Extract triplets
        let triplets = await extractTriplets(from: response, query: query, mainTopic: topicInfo.name)
        
        FileLogger.shared.log("\n   📋 EXTRACTED TRIPLETS: \(triplets.count)")
        
        // Get or create topic
        let topicId = try getOrCreateTopic(
            name: topicInfo.name,
            keywords: topicInfo.keywords,
            themes: topicInfo.themes,
            complexity: preprocessed.queryComplexity,
            domain: domain
        )
        
        // ✅ NEW: Store query and triplets BEFORE building hierarchy
        let queryId = try kuzuManager.insertQueryWithMetadata(
            queryText: query,
            keywords: topicInfo.keywords,
            domain: domain,
            complexity: 0.5,
            relatedSubjectId: topicId,  // Use topicId temporarily
            relationType: "asks_about"
        )
        
        // ✅ Store triplets NOW (before hierarchy building)
        try storeTriplets(triplets, forQuery: queryId)
        FileLogger.shared.log("   ✅ Stored \(triplets.count) triplets in database")
        
        // Build subject hierarchy (NOW summarization can find triplets!)
        let subjectHierarchy = try await buildSubjectHierarchy(
            triplets: triplets,
            underTopic: topicId,
            queryKeywords: topicInfo.keywords
        )
        
        FileLogger.shared.log("   ✅ Created \(subjectHierarchy.count) subjects")
        
        // ✅ Update query with first subject relationship if available
        if let firstSubject = subjectHierarchy.first {
            // Update the query-subject relationship
            try updateQuerySubjectRelationship(
                queryId: queryId,
                subjectId: firstSubject.id
            )
        }
        
        return (response, subjectHierarchy)
    }

    // ✅ Add this helper method to update the relationship
    private func updateQuerySubjectRelationship(queryId: String, subjectId: String) throws {
        guard let conn = kuzuManager.connection else {
            throw NSError(domain: "QueryProcessor", code: -1)
        }
        
        // Remove old relationship and create new one
        let updateQuery = """
            MATCH (q:Query {id: '\(queryId)'})-[r:ASKS_ABOUT]->()
            DELETE r
            WITH q
            MATCH (s:Subject {id: '\(subjectId)'})
            CREATE (q)-[:ASKS_ABOUT]->(s)
        """
        
        _ = try? conn.query(updateQuery)
    }

    // MARK: - Link Subjects Hierarchically

    private func linkSubjectsHierarchically(
        triplets: [Triplet],
        subjects: [(id: String, name: String, keywords: [String])],
        queryId: String
    ) throws {
        
        guard let conn = kuzuManager.connection else { return }
        
        FileLogger.shared.log("\n🔗 LINKING SUBJECTS HIERARCHICALLY")
        
        // Create a map of subject names to IDs for quick lookup
        var subjectMap: [String: String] = [:]
        for subject in subjects {
            subjectMap[subject.name.lowercased()] = subject.id
        }
        
        // For each triplet, check if the object matches a subject
        for triplet in triplets {
            let objectName = triplet.object.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            
            // Check if this object is also a subject
            if let childSubjectId = subjectMap[objectName] {
                // Find the parent subject (the triplet's subject)
                let parentName = triplet.subject.lowercased()
                
                if let parentSubjectId = subjectMap[parentName] {
                    // Create CHILD_OF relationship
                    let linkQuery = """
                        MATCH (parent:Subject {id: '\(parentSubjectId)'}), 
                              (child:Subject {id: '\(childSubjectId)'})
                        CREATE (child)-[:CHILD_OF {
                            via_relation: '\(escapeForCypher(triplet.relation))',
                            query_id: '\(queryId)'
                        }]->(parent)
                    """
                    
                    do {
                        _ = try conn.query(linkQuery)
                        FileLogger.shared.log("   ✅ Linked: \(triplet.subject) --[\(triplet.relation)]--> \(triplet.object)")
                    } catch {
                        FileLogger.shared.log("   ⚠️ Failed to link: \(error)")
                    }
                }
            }
        }
    }
    // MARK: - Get or Create Topic
    
    private func getOrCreateTopic(
        name: String,
        keywords: [String],
        themes: [String],
        complexity: QueryComplexity,
        domain: String
    ) throws -> String {
        
        guard let conn = kuzuManager.connection else {
            throw NSError(domain: "QueryProcessor", code: -1)
        }
        
        try ensureDomainExists(domain: domain)
        
        let checkQuery = """
            MATCH (d:Domain {name: '\(domain)'})-[:HAS_TOPIC]->(t:Topic {name: '\(name)'})
            RETURN t.id
        """
        
        let result = try conn.query(checkQuery)
        
        if try result.hasNext(), let tuple = try result.getNext(),
           let topicId = try? tuple.getValue(0) as? String {
            return topicId
        }
        
        let topicId = "\(Int(Date().timeIntervalSince1970)).\(Int.random(in: 1...999))"
        
        let domainQuery = """
            MATCH (d:Domain {name: '\(domain)'})
            RETURN d.id
        """
        
        let domainResult = try conn.query(domainQuery)
        
        guard try domainResult.hasNext(),
              let domainTuple = try domainResult.getNext(),
              let domainId = try? domainTuple.getValue(0) as? String else {
            
            let newDomainId = String(Int(Date().timeIntervalSince1970))
            try kuzuManager.insertDomain(id: newDomainId, name: domain)
            
            try kuzuManager.insertTopic(
                id: topicId,
                name: name,
                keywords: keywords,
                themes: themes,
                complexity: complexity,
                underDomain: newDomainId
            )
            
            return topicId
        }
        
        try kuzuManager.insertTopic(
            id: topicId,
            name: name,
            keywords: keywords,
            themes: themes,
            complexity: complexity,
            underDomain: domainId
        )
        
        return topicId
    }

    // MARK: - Helper Methods

    private func extractObjectVariations(_ object: String) -> [String] {
        var variations: [String] = []
        
        let mainNormalized = normalizeForComparison(object)
        if !mainNormalized.isEmpty {
            variations.append(mainNormalized)
        }
        
        let pattern = "\\(([^)]+)\\)"
        if let regex = try? NSRegularExpression(pattern: pattern) {
            let nsString = object as NSString
            let matches = regex.matches(in: object, range: NSRange(location: 0, length: nsString.length))
            for match in matches {
                if match.numberOfRanges > 1 {
                    let content = nsString.substring(with: match.range(at: 1))
                    let normalized = normalizeForComparison(content)
                    if !normalized.isEmpty && !variations.contains(normalized) {
                        variations.append(normalized)
                    }
                }
            }
        }
        
        return variations
    }


    // MARK: - Assign Hierarchical Numbers - FINAL VERSION

    private func assignHierarchicalNumbers(
        triplets: [Triplet],
        mainKeyword: String
    ) -> [(triplet: Triplet, number: String, parentNumber: String?)] {
        
        var numbered: [(triplet: Triplet, number: String, parentNumber: String?)] = []
        var objectToNumberMap: [String: String] = [:]
        
        FileLogger.shared.log("\n🔢 ASSIGNING HIERARCHICAL NUMBERS")
        FileLogger.shared.log("   Main keyword: \(mainKeyword)")
        FileLogger.shared.log("   Input triplets count: \(triplets.count)")
        
        guard let conn = kuzuManager.connection else {
            FileLogger.shared.log("   ⚠️ No database connection")
            return []
        }
        
        // Debug
        let debugQuery = """
            MATCH (s:Subject)
            RETURN s.name, s.triplet_object, s.hierarchy_number
            LIMIT 15
        """
        FileLogger.shared.log("   📋 DEBUG - Stored triplet_objects:")
        if let debugResult = try? conn.query(debugQuery) {
            while (try? debugResult.hasNext()) == true {
                if let tuple = try? debugResult.getNext() {
                    let name = (try? tuple.getValue(0) as? String) ?? ""
                    let obj = (try? tuple.getValue(1) as? String) ?? ""
                    let num = (try? tuple.getValue(2) as? String) ?? ""
                    FileLogger.shared.log("      - '\(name)' [\(num)]: '\(obj)'")
                }
            }
        }
        
        // STEP 1: Find parents from database with their TRIPLET POSITION
        var parentMap: [String: (parentId: String, parentNumber: String, parentName: String, tripletPosition: Int)] = [:]

        for triplet in triplets {
            let normalizedSubject = normalizeForComparison(triplet.subject)
            
            if parentMap[normalizedSubject] != nil {
                continue
            }
            
            FileLogger.shared.log("   🔍 Searching parent for: '\(normalizedSubject)'")
            
            do {
                let findParentQuery = """
                    MATCH (s:Subject)
                    WHERE s.triplet_object CONTAINS '\(escapeForCypher(normalizedSubject))'
                    AND s.type <> 'summary'
                    RETURN s.id, s.hierarchy_number, s.triplet_object, s.name
                    ORDER BY size(s.hierarchy_number) DESC
                    LIMIT 1
                """
                
                let result = try conn.query(findParentQuery)
                if try result.hasNext(), let tuple = try result.getNext() {
                    let parentId = (try? tuple.getValue(0) as? String) ?? ""
                    let parentNumber = (try? tuple.getValue(1) as? String) ?? ""
                    let tripletObjectStr = (try? tuple.getValue(2) as? String) ?? ""
                    let parentName = (try? tuple.getValue(3) as? String) ?? ""
                    
                    if !parentId.isEmpty && !parentNumber.isEmpty {
                        // ✅ Find the POSITION of this subject in parent's triplet objects
                        let parentObjects = tripletObjectStr.components(separatedBy: "|")
                        var tripletPosition = 0
                        
                        for (index, obj) in parentObjects.enumerated() {
                            if obj == normalizedSubject {
                                tripletPosition = index + 1  // 1-indexed
                                break
                            }
                        }
                        
                        parentMap[normalizedSubject] = (parentId, parentNumber, parentName, tripletPosition)
                        FileLogger.shared.log("   🔗 Found parent for '\(triplet.subject)' → '\(parentName)' [\(parentNumber)] at position \(tripletPosition)")
                    }
                }
            } catch {
                FileLogger.shared.log("   ⚠️ Error checking parent: \(error)")
            }
        }
        
        // STEP 2: Group triplets by subject
        var subjectGroups: [String: [Triplet]] = [:]
        
        for triplet in triplets {
            let normalizedSubject = normalizeForComparison(triplet.subject)
            
            if subjectGroups[normalizedSubject] == nil {
                subjectGroups[normalizedSubject] = []
            }
            subjectGroups[normalizedSubject]?.append(triplet)
        }
        
        FileLogger.shared.log("\n   📊 Found \(subjectGroups.count) unique subjects in \(triplets.count) triplets")
        
        // STEP 3: No need for existing child counts - we use triplet positions!
        
        // STEP 4: TWO-PASS ASSIGNMENT
        var rootCounter = 1
        var processedSubjects: Set<String> = []
        
        // ✅ FIRST PASS: Assign ROOT subjects only
        for (normalizedSubject, subjectTriplets) in subjectGroups.sorted(by: { $0.key < $1.key }) {
            let firstTriplet = subjectTriplets[0]
            
            // Skip if this subject has a database parent
            if parentMap[normalizedSubject] != nil {
                continue
            }
            
            // Check if this subject appears as an OBJECT in current batch
            var isObjectInBatch = false
            for (_, otherTriplets) in subjectGroups {
                for triplet in otherTriplets {
                    let normalizedObj = normalizeForComparison(triplet.object)
                    if normalizedObj == normalizedSubject {
                        isObjectInBatch = true
                        break
                    }
                }
                if isObjectInBatch { break }
            }
            
            // Skip if it's an object (will be processed as child in second pass)
            if isObjectInBatch {
                continue
            }
            
            // This is a ROOT subject
            if normalizedSubject.contains(mainKeyword.lowercased()) ||
               mainKeyword.lowercased().contains(normalizedSubject) ||
               normalizedSubject == mainKeyword.lowercased() {
                
                let number = "1.\(rootCounter)"
                rootCounter += 1
                
                for (index, triplet) in subjectTriplets.enumerated() {
                    numbered.append((triplet: triplet, number: number, parentNumber: nil))
                    
                    if index == 0 {
                        objectToNumberMap[normalizedSubject] = number
                    }
                    
                    let normalizedObject = normalizeForComparison(triplet.object)
                    // ✅ Store object with its position in parent
                    objectToNumberMap[normalizedObject] = "\(number).\(index + 1)"
                }
                
                processedSubjects.insert(normalizedSubject)
                FileLogger.shared.log("   [\(number)] \(firstTriplet.subject) (ROOT)")
                
            } else {
                // Additional root
                let number = "1.\(rootCounter)"
                rootCounter += 1
                
                for (index, triplet) in subjectTriplets.enumerated() {
                    numbered.append((triplet: triplet, number: number, parentNumber: nil))
                    
                    if index == 0 {
                        objectToNumberMap[normalizedSubject] = number
                    }
                    
                    let normalizedObject = normalizeForComparison(triplet.object)
                    // ✅ Store object with its position in parent
                    objectToNumberMap[normalizedObject] = "\(number).\(index + 1)"
                }
                
                processedSubjects.insert(normalizedSubject)
                FileLogger.shared.log("   [\(number)] \(firstTriplet.subject) (ROOT - no parent)")
            }
        }
        
        // ✅ SECOND PASS: Assign CHILD subjects using TRIPLET POSITION
        for (normalizedSubject, subjectTriplets) in subjectGroups.sorted(by: { $0.key < $1.key }) {
            let firstTriplet = subjectTriplets[0]
            
            // Skip if already processed
            if processedSubjects.contains(normalizedSubject) {
                continue
            }
            
            if let parent = parentMap[normalizedSubject] {
                // ✅ Child of database parent - use TRIPLET POSITION
                let parentNumber = parent.parentNumber
                let tripletPosition = parent.tripletPosition
                
                let childNumber = "\(parentNumber).\(tripletPosition)"
                
                for (index, triplet) in subjectTriplets.enumerated() {
                    numbered.append((triplet: triplet, number: childNumber, parentNumber: parentNumber))
                    
                    if index == 0 {
                        objectToNumberMap[normalizedSubject] = childNumber
                    }
                    
                    let normalizedObject = normalizeForComparison(triplet.object)
                    // ✅ Store object with its position in THIS child
                    objectToNumberMap[normalizedObject] = "\(childNumber).\(index + 1)"
                }
                
                processedSubjects.insert(normalizedSubject)
                FileLogger.shared.log("   [\(childNumber)] \(firstTriplet.subject) (parent: \(parent.parentName) [\(parentNumber)] position: \(tripletPosition))")
                
            } else {
                // Check if this subject appears as an OBJECT in current batch
                var batchParentNumber: String?
                
                for (otherSubject, otherTriplets) in subjectGroups {
                    if otherSubject == normalizedSubject { continue }
                    
                    for (index, triplet) in otherTriplets.enumerated() {
                        let normalizedObj = normalizeForComparison(triplet.object)
                        if normalizedObj == normalizedSubject {
                            // ✅ Use the object's position from objectToNumberMap
                            batchParentNumber = objectToNumberMap[normalizedObj]
                            break
                        }
                    }
                    if batchParentNumber != nil { break }
                }
                
                if let childNumber = batchParentNumber {
                    // Child within current batch - number already correct from objectToNumberMap
                    
                    for (index, triplet) in subjectTriplets.enumerated() {
                        numbered.append((triplet: triplet, number: childNumber, parentNumber: childNumber.components(separatedBy: ".").dropLast().joined(separator: ".")))
                        
                        if index == 0 {
                            objectToNumberMap[normalizedSubject] = childNumber
                        }
                        
                        let normalizedObject = normalizeForComparison(triplet.object)
                        // ✅ Store object with its position
                        objectToNumberMap[normalizedObject] = "\(childNumber).\(index + 1)"
                    }
                    
                    processedSubjects.insert(normalizedSubject)
                    FileLogger.shared.log("   [\(childNumber)] \(firstTriplet.subject) (batch parent)")
                }
            }
        }
        
        FileLogger.shared.log("\n   ✅ Total: \(numbered.count) triplet entries")
        
        return numbered
    }
    
    // MARK: - Build Subject Hierarchy - FINAL VERSION

    private func buildSubjectHierarchy(
        triplets: [Triplet],
        underTopic topicId: String,
        queryKeywords: [String]
    ) async throws -> [(id: String, name: String, keywords: [String])] {
        
        FileLogger.shared.log("\n🏗️ BUILDING SUBJECT HIERARCHY")
        FileLogger.shared.log("   Topic ID: \(topicId)")
        FileLogger.shared.log("   Triplets: \(triplets.count)")
        
        guard !triplets.isEmpty else {
            FileLogger.shared.log("   ⚠️ No triplets to process")
            return []
        }
        
        let mainKeyword = queryKeywords.first ?? triplets.first?.subject ?? "Unknown"
        FileLogger.shared.log("   Main keyword: \(mainKeyword)")
        
        let numberedTriplets = assignHierarchicalNumbers(triplets: triplets, mainKeyword: mainKeyword)
        
        FileLogger.shared.log("\n   📊 HIERARCHICAL STRUCTURE:")
        for (triplet, number, parentNumber) in numberedTriplets {
            if let parent = parentNumber {
                FileLogger.shared.log("      [\(number)] \(triplet.subject) → \(triplet.relation) → \(triplet.object) (parent: \(parent))")
            } else {
                FileLogger.shared.log("      [\(number)] \(triplet.subject) → \(triplet.relation) → \(triplet.object) (ROOT)")
            }
        }
        
        var hierarchy: [(id: String, name: String, keywords: [String])] = []
        var subjectIdMap: [String: String] = [:]
        var subjectTripletMap: [String: [(object: String, relation: String, timestamp: Date)]] = [:]

        var numberToTripletsMap: [String: [Triplet]] = [:]
        for (triplet, number, _) in numberedTriplets {
            if numberToTripletsMap[number] == nil {
                numberToTripletsMap[number] = []
            }
            numberToTripletsMap[number]?.append(triplet)
        }

        FileLogger.shared.log("\n   🏗️ Creating \(numberToTripletsMap.count) unique subject nodes")

        guard let conn = kuzuManager.connection else {
            throw NSError(domain: "QueryProcessor", code: -1)
        }

        for (number, tripletsForNumber) in numberToTripletsMap.sorted(by: { $0.key < $1.key }) {
            guard let firstTriplet = tripletsForNumber.first else { continue }
            
            let subjectName = firstTriplet.subject
            let keywords = extractKeywordsFromTriplet(firstTriplet)
            let parentNumber = numberedTriplets.first(where: { $0.number == number })?.parentNumber
            
            var parentSubjectId: String? = nil
            
            if let parentNum = parentNumber, let parentId = subjectIdMap[parentNum] {
                parentSubjectId = parentId
                
            } else if let parentNum = parentNumber {
                let normalizedSubjectForMatch = normalizeForComparison(subjectName)
                
                let findParentQuery = """
                    MATCH (s:Subject)
                    WHERE s.hierarchy_number = '\(parentNum)'
                    AND s.triplet_object CONTAINS '\(escapeForCypher(normalizedSubjectForMatch))'
                    RETURN s.id
                    LIMIT 1
                """
                
                if let result = try? conn.query(findParentQuery),
                   (try? result.hasNext()) == true,
                   let tuple = try? result.getNext(),
                   let foundParentId = try? tuple.getValue(0) as? String,
                   !foundParentId.isEmpty {
                    parentSubjectId = foundParentId
                } else {
                    let fallbackQuery = """
                        MATCH (s:Subject {hierarchy_number: '\(parentNum)'})
                        RETURN s.id
                        LIMIT 1
                    """
                    if let result = try? conn.query(fallbackQuery),
                       (try? result.hasNext()) == true,
                       let tuple = try? result.getNext(),
                       let foundParentId = try? tuple.getValue(0) as? String {
                        parentSubjectId = foundParentId
                    } else {
                        parentSubjectId = topicId
                    }
                }
            } else {
                parentSubjectId = topicId
            }
            
            let normalizedSubjectName = normalizeSubjectName(subjectName)
            
            let checkQuery = """
                MATCH (s:Subject {parent_id: '\(parentSubjectId ?? topicId)', hierarchy_number: '\(number)'})
                RETURN s.id, s.name
                LIMIT 1
            """
            
            let checkResult = try conn.query(checkQuery)
            if try checkResult.hasNext(), let tuple = try checkResult.getNext(),
               let existingId = try? tuple.getValue(0) as? String,
               let existingName = try? tuple.getValue(1) as? String {
                
                let normalizedExistingName = normalizeSubjectName(existingName)
                
                if normalizedExistingName == normalizedSubjectName {
                    var tripletList: [(object: String, relation: String, timestamp: Date)] = []
                    for triplet in tripletsForNumber {
                        tripletList.append((object: triplet.object, relation: triplet.relation, timestamp: Date()))
                    }

                    if Self.subjectTripletMapping[existingId] == nil {
                        Self.subjectTripletMapping[existingId] = tripletList
                    } else {
                        Self.subjectTripletMapping[existingId]?.append(contentsOf: tripletList)
                    }
                    
                    let totalTriplets = Self.subjectTripletMapping[existingId]?.count ?? 0
                    
                    subjectIdMap[number] = existingId
                    
                    var allObjectVariations: [String] = []
                    for triplet in tripletsForNumber {
                        allObjectVariations.append(contentsOf: extractObjectVariations(triplet.object))
                    }
                    let newObjects = allObjectVariations.joined(separator: "|")
                    
                    let updateObjectsQuery = """
                        MATCH (s:Subject {id: '\(existingId)'})
                        SET s.triplet_object = s.triplet_object + '|\(escapeForCypher(newObjects))'
                    """
                    _ = try? conn.query(updateObjectsQuery)
                    
                    if totalTriplets >= 3 {
                        try await summarizationManager.checkAndSummarize(parentId: existingId)
                    }
                    
                    continue
                }
            }
            
            var allObjectVariations: [String] = []
            for triplet in tripletsForNumber {
                allObjectVariations.append(contentsOf: extractObjectVariations(triplet.object))
            }
            let allObjects = allObjectVariations.joined(separator: "|")
            
            let subjectId = try createSubjectWithParent(
                name: subjectName,
                keywords: keywords,
                parentId: parentSubjectId ?? topicId,
                number: number,
                tripletObject: allObjects
            )
            
            subjectIdMap[number] = subjectId
            
            var tripletList: [(object: String, relation: String, timestamp: Date)] = []
            for triplet in tripletsForNumber {
                tripletList.append((object: triplet.object, relation: triplet.relation, timestamp: Date()))
            }
            subjectTripletMap[subjectId] = tripletList
            
            hierarchy.append((subjectId, subjectName, keywords))
            
            FileLogger.shared.log("      ✅ Created [\(number)] \(subjectName) → \(subjectId)")
        }
        
        for (subjectId, tripletsList) in subjectTripletMap {
            if Self.subjectTripletMapping[subjectId] == nil {
                Self.subjectTripletMapping[subjectId] = tripletsList
            } else {
                Self.subjectTripletMapping[subjectId]?.append(contentsOf: tripletsList)
            }
        }

        for (_, number, parentNumber) in numberedTriplets {
            if let parentNum = parentNumber,
               let childId = subjectIdMap[number],
               let correctParentId = subjectIdMap[parentNum] {
                try updateSubjectParent(subjectId: childId, newParentId: correctParentId)
            }
        }
        
        FileLogger.shared.log("\n✅ Built hierarchy with \(hierarchy.count) subjects")
        
        FileLogger.shared.log("\n🔍 Checking for summarization...")

        for (subjectId, tripletsList) in Self.subjectTripletMapping {
            if tripletsList.count >= 3 {
                let isChild = await isChildSubject(subjectId: subjectId)
                
                if isChild {
                    try await summarizationManager.checkAndSummarize(parentId: subjectId)
                }
            }
        }

        return hierarchy
    }
    // ✅ ADD THIS HELPER METHOD
    private func normalizeSubjectName(_ name: String) -> String {
        var normalized = name.lowercased()
        // Remove leading articles
        normalized = normalized.replacingOccurrences(of: "^(the|a|an)\\s+", with: "", options: .regularExpression)
        return normalized.trimmingCharacters(in: .whitespacesAndNewlines)
    };    private func isChildSubject(subjectId: String) async -> Bool {
        guard let conn = kuzuManager.connection else { return false }
        
        do {
            let query = """
                MATCH (s:Subject {id: '\(subjectId)'})
                RETURN s.parent_id, s.hierarchy_number
            """
            
            let result = try conn.query(query)
            if try result.hasNext(), let tuple = try result.getNext() {
                let hierarchyNumber = (try? tuple.getValue(1) as? String) ?? ""
                
                // Root subjects have format like "1.1", "1.2", "2.1"
                // Child subjects have format like "1.1.1", "1.1.2.1", etc.
                let dotCount = hierarchyNumber.filter { $0 == "." }.count
                
                // If 2+ dots, it's a child (e.g., "1.1.1" has 2 dots)
                return dotCount >= 2
            }
        } catch {
            FileLogger.shared.log("   ⚠️ Error checking if child: \(error)")
        }
        
        return false
    }
    // MARK: - Get Child Count From Database

    private func getChildCountFromDB(parentId: String, connection: Connection) -> Int {
        do {
            let query = """
                MATCH (s:Subject {parent_id: '\(parentId)'})
                WHERE s.type <> 'summary'
                RETURN count(s) as count
            """
            
            let result = try connection.query(query)
            if try result.hasNext(), let tuple = try result.getNext() {
                return Int((try? tuple.getValue(0) as? Int64) ?? 0)
            }
        } catch {
            FileLogger.shared.log("   ⚠️ Error counting children: \(error)")
        }
        return 0
    }
    
    
    
    // MARK: - Get Summary Info

    private struct SummaryInfo {
        let hierarchyNumber: String
        let name: String
        let content: String
    }

    private func getSummaryInfo(subjectId: String, connection: Connection) -> SummaryInfo? {
        do {
            let query = """
                MATCH (summary:Subject {parent_id: '\(subjectId)', type: 'summary'})
                RETURN summary.hierarchy_number, summary.name, summary.summary_content
                ORDER BY summary.hierarchy_number
                LIMIT 1
            """
            
            let result = try connection.query(query)
            if try result.hasNext(), let tuple = try result.getNext() {
                let hierarchyNumber = (try? tuple.getValue(0) as? String) ?? ""
                let name = (try? tuple.getValue(1) as? String) ?? "[SUMMARY]"
                let content = (try? tuple.getValue(2) as? String) ?? ""
                
                if !content.isEmpty {
                    return SummaryInfo(
                        hierarchyNumber: hierarchyNumber,
                        name: name,
                        content: content
                    )
                }
            }
        } catch {
            FileLogger.shared.log("Error getting summary info: \(error)")
        }
        return nil
    }
    // MARK: - Helper Methods

    private func extractKeywordsFromTriplet(_ triplet: Triplet) -> [String] {
        let text = "\(triplet.subject) \(triplet.object)"
        let words = text.components(separatedBy: " ")
            .map { $0.lowercased().trimmingCharacters(in: .punctuationCharacters) }
            .filter { $0.count >= 3 && $0.count <= 15 }
        
        return Array(Set(words)).prefix(10).sorted()
    }

    private func createSubjectWithParent(
        name: String,
        keywords: [String],
        parentId: String,
        number: String,
        tripletObject: String = ""  // ADD THIS PARAMETER
    ) throws -> String {
        guard let conn = kuzuManager.connection else {
            throw NSError(domain: "QueryProcessor", code: -1)
        }
        
        let subjectId = "\(parentId).\(Int(Date().timeIntervalSince1970)).\(Int.random(in: 100...999))"
        let keywordsArray = "[\(keywords.map { "'\(escapeForCypher($0))'" }.joined(separator: ", "))]"
        
        // STORE triplet_object for parent matching!
        let createQuery = """
            CREATE (s:Subject {
                id: '\(subjectId)',
                name: '\(escapeForCypher(name))',
                keywords: \(keywordsArray),
                type: 'subject',
                has_summary: false,
                child_count: 0,
                summary_content: '',
                parent_id: '\(parentId)',
                hierarchy_number: '\(number)',
                triplet_object: '\(escapeForCypher(tripletObject))'
            })
        """
        
        _ = try conn.query(createQuery)
        // Create relationship from parent to child
        let linkQuery = """
            MATCH (parent {id: '\(parentId)'})
            MATCH (child:Subject {id: '\(subjectId)'})
            CREATE (parent)-[:CONTAINS]->(child)
        """
        
        do {
            _ = try conn.query(linkQuery)
            FileLogger.shared.log("         ✅ Linked \(subjectId) to parent \(parentId)")
        } catch {
            FileLogger.shared.log("         ⚠️ Failed to link: \(error)")
        }
        
        // Increment parent's child count if parent is a subject
        let incrementQuery = """
            MATCH (parent:Subject {id: '\(parentId)'})
            SET parent.child_count = parent.child_count + 1
        """
        
        _ = try? conn.query(incrementQuery)
        
        return subjectId
    }
    
    // MARK: - Duplicate Detection

    private func isDuplicateTriplet(
        subject: String,
        relation: String,
        object: String,
        parentId: String,
        connection: Connection
    ) -> Bool {
        // Normalize for comparison
        let normalizedSubject = subject.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedRelation = relation.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedObject = object.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        
        let query = """
            MATCH (s:Subject {parent_id: '\(parentId)'})
            WHERE toLower(s.name) = '\(escapeForCypher(normalizedSubject))'
            AND toLower(s.triplet_relation) = '\(escapeForCypher(normalizedRelation))'
            AND toLower(s.triplet_object) = '\(escapeForCypher(normalizedObject))'
            RETURN count(s) as count
        """
        
        do {
            let result = try connection.query(query)
            if try result.hasNext(), let tuple = try result.getNext() {
                let count = (try? tuple.getValue(0) as? Int64) ?? 0
                if count > 0 {
                    FileLogger.shared.log("         ⏭️ DUPLICATE FOUND: [\(subject)] → [\(relation)] → [\(object)]")
                    return true
                }
            }
        } catch {
            FileLogger.shared.log("         ⚠️ Error checking duplicate: \(error)")
        }
        return false
    }
    private func updateSubjectParent(subjectId: String, newParentId: String) throws {
        guard let conn = kuzuManager.connection else {
            throw NSError(domain: "QueryProcessor", code: -1)
        }
        
        let updateQuery = """
            MATCH (s:Subject {id: '\(subjectId)'})
            SET s.parent_id = '\(newParentId)'
        """
        
        _ = try conn.query(updateQuery)
    }
    // MARK: - Create Child Subject

    private func createChildSubject(
        name: String,
        keywords: [String],
        parentSubjectId: String
    ) throws -> String {
        guard let conn = kuzuManager.connection else {
            throw NSError(domain: "QueryProcessor", code: -1)
        }
        
        let childId = "\(parentSubjectId).\(Int(Date().timeIntervalSince1970)).\(Int.random(in: 100...999))"
        let keywordsArray = "[\(keywords.map { "'\(escapeForCypher($0))'" }.joined(separator: ", "))]"
        
        let createQuery = """
            CREATE (s:Subject {
                id: '\(childId)',
                name: '\(escapeForCypher(name))',
                keywords: \(keywordsArray),
                type: 'subject',
                has_summary: false,
                child_count: 0,
                summary_content: '',
                parent_id: '\(parentSubjectId)'
            })
        """
        
        _ = try conn.query(createQuery)
        
        // Increment parent's child count
        let incrementQuery = """
            MATCH (parent:Subject {id: '\(parentSubjectId)'})
            SET parent.child_count = parent.child_count + 1
        """
        
        _ = try conn.query(incrementQuery)
        
        return childId
    }
    private func extractTriplets(from text: String, query: String, mainTopic: String) async -> [Triplet] {
        let prompt = """
    Extract relational triplets from the following text.

    Your tasks:
    1. Normalize relations into meaningful standard forms only.
       Examples:
         "serve" → "served as"
         "served" → "served as"
         "born" → "born on"
         "work" → "works at"
         "worked" → "worked at"
         "create" → "created by"
         "created" → "created by"
         "lead" → "led by"
         "led" → "led by"
         "fund" → "funded by"
         "funded" → "funded by"

    2. Avoid generic relations like "is", "has", "does", "are".

    3. Ensure each triplet is concise, factual, and directly grounded in the text.

    4. Do NOT hallucinate any relation not present in the text.

    5. Return STRICT JSON only in this format:
    {
      "triplets": [
        {
          "subject": "",
          "relation": "",
          "object": ""
        }
      ]
    }

    Text:
    <<<\(text)>>>
    """
        
        do {
            let response = try await geminiService.sendMessage(prompt)
            
            FileLogger.shared.log("\n📋 RAW TRIPLET EXTRACTION RESPONSE:")
            FileLogger.shared.log(response)
            
            let extractedTriplets = parseTripletsFromJSON(response)
            
            FileLogger.shared.log("\n✅ Extracted \(extractedTriplets.count) triplets")
            
            // Log each triplet
            for (index, triplet) in extractedTriplets.enumerated() {
                FileLogger.shared.log("   Triplet \(index + 1): [\(triplet.subject)] --[\(triplet.relation)]--> [\(triplet.object)]")
            }
            
            return extractedTriplets
            
        } catch {
            FileLogger.shared.log("❌ Triplet extraction error: \(error.localizedDescription)")
            return []
        }
    }
    // MARK: - Parse Triplets from JSON
    
    private func parseTripletsFromJSON(_ jsonString: String) -> [Triplet] {
        
        var cleanJSON = jsonString
            .replacingOccurrences(of: "```json", with: "")
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        
        guard let jsonData = cleanJSON.data(using: .utf8) else {
            return []
        }
        
        do {
            let decoder = JSONDecoder()
            let response = try decoder.decode(TripletResponse.self, from: jsonData)
            
            return response.triplets.map { tripletData in
                Triplet(
                    subject: tripletData.subject,
                    relation: tripletData.relation,
                    object: tripletData.object
                )
            }
            
        } catch {
            return []
        }
    }
    
    // MARK: - Store Triplets
    // MARK: - Store Triplets (FIXED - Links to correct subjects)

    // MARK: - Store Triplets (REVERTED - Keep it simple)

    private func storeTriplets(_ triplets: [Triplet], forQuery queryId: String) throws {
        guard let conn = kuzuManager.connection else { return }
        
        for (index, triplet) in triplets.enumerated() {
            let tripletId = "T_\(Int(Date().timeIntervalSince1970))_\(index)_\(Int.random(in: 1000...9999))"
            
            let insertTriplet = """
                CREATE (t:Triplet {
                    id: '\(tripletId)',
                    subject: '\(escapeForCypher(triplet.subject))',
                    relation: '\(escapeForCypher(triplet.relation))',
                    object: '\(escapeForCypher(triplet.object))'
                })
            """
            
            _ = try conn.query(insertTriplet)
            
            let linkToQuery = """
                MATCH (q:Query {id: '\(queryId)'}), (t:Triplet {id: '\(tripletId)'})
                CREATE (q)-[:HAS_TRIPLET]->(t)
            """
            
            _ = try conn.query(linkToQuery)
        }
    }
    private func escapeForCypher(_ str: String) -> String {
        return str
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
    }
    
    private func getDomainQueryCountDirect(domain: String) -> Int {
        guard let conn = kuzuManager.connection else { return 0 }
        
        do {
            let result = try conn.query("MATCH (q:Query {domain: '\(domain)'}) RETURN count(q)")
            if try result.hasNext(), let tuple = try result.getNext() {
                return (try? tuple.getValue(0) as? Int64).map { Int($0) } ?? 0
            }
        } catch {
            print("❌ Error getting domain query count: \(error)")
        }
        
        return 0
    }
    
    // MARK: - Get Queries and Triplets for Subject

    // MARK: - Get Queries and Triplets for Subject (SIMPLIFIED)
    private func getQueriesAndTripletsForSubject(
        subjectId: String,
        subjectIndex: Int,
        connection: Connection
    ) -> [QueryTripletInfo] {
        do {
            // Get subject name first
            let getSubjectNameQuery = """
                MATCH (s:Subject {id: '\(subjectId)'})
                RETURN s.name
            """
            
            let subjectResult = try connection.query(getSubjectNameQuery)
            var subjectName = ""
            
            if try subjectResult.hasNext(), let tuple = try subjectResult.getNext() {
                subjectName = (try? tuple.getValue(0) as? String) ?? ""
            }
            
            if subjectName.isEmpty {
                FileLogger.shared.log("   ⚠️ Subject name not found for ID: \(subjectId)")
                return []
            }
            
            FileLogger.shared.log("   🔍 Getting queries for subject: '\(subjectName)'")
            
            // Escape the subject name for safe query
            let escapedSubjectName = subjectName
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "'", with: "\\'")
            
            // Get triplets and their queries - FIXED SYNTAX
            let query = """
                MATCH (q:Query)-[:HAS_TRIPLET]->(t:Triplet)
                WHERE t.subject = '\(escapedSubjectName)'
                RETURN q.id, q.query_text, t.id, t.relation, t.object
                ORDER BY q.id
            """
            
            FileLogger.shared.log("   📝 Query: \(query)")
            
            let result = try connection.query(query)
            var items: [QueryTripletInfo] = []
            var tripletCounter = 1
            
            while try result.hasNext() {
                if let tuple = try result.getNext() {
                    let queryId = (try? tuple.getValue(0) as? String) ?? "000000000"
                    let queryText = (try? tuple.getValue(1) as? String) ?? "Unknown query"
                    let tripletId = (try? tuple.getValue(2) as? String) ?? "000000000"
                    let relation = (try? tuple.getValue(3) as? String) ?? "relates_to"
                    let object = (try? tuple.getValue(4) as? String) ?? "Unknown"
                    
                    let timestamp = String(Int(Date().timeIntervalSince1970))
                    let formattedQueryId = "\(timestamp)_\(String(format: "%03d", tripletCounter))"
                    let formattedResponseId = "\(timestamp)_\(String(format: "%03d", tripletCounter))"
                    
                    items.append(QueryTripletInfo(
                        queryId: formattedQueryId,
                        queryText: queryText,
                        responseId: formattedResponseId,
                        relation: relation,
                        object: object
                    ))
                    
                    tripletCounter += 1
                }
            }
            
            FileLogger.shared.log("   ✅ Found \(items.count) query-triplet pairs")
            
            return items
            
        } catch {
            FileLogger.shared.log("❌ Error getting queries: \(error)")
            return []
        }
    }
    // MARK: - Database Stats
    
    private func printDatabaseStatus() {
        guard let conn = kuzuManager.connection else { return }
        
        do {
            FileLogger.shared.log("\n📊 DATABASE STATUS")
            
            let domainResult = try conn.query("MATCH (d:Domain) RETURN count(d)")
            let domains = try domainResult.hasNext() ? ((try? domainResult.getNext()?.getValue(0) as? Int64).map { Int($0) } ?? 0) : 0
            
            let topicResult = try conn.query("MATCH (t:Topic) RETURN count(t)")
            let topics = try topicResult.hasNext() ? ((try? topicResult.getNext()?.getValue(0) as? Int64).map { Int($0) } ?? 0) : 0
            
            let subjectResult = try conn.query("MATCH (s:Subject) RETURN count(s)")
            let subjects = try subjectResult.hasNext() ? ((try? subjectResult.getNext()?.getValue(0) as? Int64).map { Int($0) } ?? 0) : 0
            
            let queryResult = try conn.query("MATCH (q:Query) RETURN count(q)")
            let queries = try queryResult.hasNext() ? ((try? queryResult.getNext()?.getValue(0) as? Int64).map { Int($0) } ?? 0) : 0
            
            FileLogger.shared.log("   Total Domains: \(domains)")
            FileLogger.shared.log("   Total Topics: \(topics)")
            FileLogger.shared.log("   Total Subjects: \(subjects)")
            FileLogger.shared.log("   Total Queries: \(queries)")
        } catch {
            FileLogger.shared.log("   Error getting stats: \(error)")
        }
    }
    // MARK: - Summarization Helpers

    private func getSummaryContent(subjectId: String, connection: Connection) -> String? {
        do {
            let query = """
                MATCH (s:Subject {id: '\(subjectId)'})
                WHERE s.has_summary = true
                MATCH (summary:Subject {parent_id: '\(subjectId)', type: 'summary'})
                RETURN summary.summary_content
            """
            
            let result = try connection.query(query)
            if try result.hasNext(), let tuple = try result.getNext() {
                return try? tuple.getValue(0) as? String
            }
        } catch {
            FileLogger.shared.log("Error getting summary: \(error)")
        }
        return nil
    }

    private func getParentId(from childId: String) -> String? {
        let components = childId.split(separator: ".")
        guard components.count > 2 else { return nil }
        return components.dropLast().joined(separator: ".")
    }
}

