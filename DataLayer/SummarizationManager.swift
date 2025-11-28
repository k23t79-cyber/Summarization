import Foundation
import Kuzu

class SummarizationManager {
    private let geminiService: GeminiAPIService
    private let kuzuManager: KuzuDatabaseManager
    private let CHILD_THRESHOLD = 3  // Trigger at 3+ triplets
    
    init(geminiService: GeminiAPIService, kuzuManager: KuzuDatabaseManager) {
        self.geminiService = geminiService
        self.kuzuManager = kuzuManager
    }
    
    // MARK: - Main Entry Point
    
    func checkAndSummarize(parentId: String) async throws {
        guard let conn = kuzuManager.connection else {
            throw NSError(domain: "Kuzu", code: -1)
        }
        
        FileLogger.shared.log("\n[Summarization] 🔍 Checking parent: \(parentId)")
        
        // Get unsummarized triplets count
        let unsummarizedTriplets = getUnsummarizedTriplets(forSubjectId: parentId, connection: conn)
        
        FileLogger.shared.log("[Summarization] Found \(unsummarizedTriplets.count) unsummarized triplets")
        
        if unsummarizedTriplets.count >= CHILD_THRESHOLD {
            FileLogger.shared.log("[Summarization] ⚡ TRIGGER! \(unsummarizedTriplets.count) >= \(CHILD_THRESHOLD)")
            
            // Check if summary already exists
            let existingSummaryVersion = try getCurrentSummaryVersion(parentId: parentId, connection: conn)
            
            if existingSummaryVersion > 0 {
                // Update existing summary
                try await updateExistingSummary(
                    parentId: parentId,
                    triplets: unsummarizedTriplets,
                    currentVersion: existingSummaryVersion,
                    connection: conn
                )
            } else {
                // Create new summary
                try await performSummarization(
                    parentId: parentId,
                    triplets: unsummarizedTriplets,
                    connection: conn
                )
            }
        } else {
            FileLogger.shared.log("[Summarization] No action needed (\(unsummarizedTriplets.count) < \(CHILD_THRESHOLD))")
        }
    }
    
    // MARK: - Get Unsummarized Triplets

    private func getUnsummarizedTriplets(forSubjectId subjectId: String, connection: Connection) -> [(object: String, relation: String, index: Int)] {
        guard let allTriplets = QueryProcessor.shared.getStoredTriplets(forSubjectId: subjectId) else {
            return []
        }
        
        var unsummarized: [(object: String, relation: String, index: Int)] = []
        for (index, triplet) in allTriplets.enumerated() {
            // ✅ Extract object and relation, ignore timestamp for summarization
            unsummarized.append((object: triplet.object, relation: triplet.relation, index: index))
        }
        
        return unsummarized
    }
    
    
    // MARK: - Update Existing Summary
    
    private func updateExistingSummary(
        parentId: String,
        triplets: [(object: String, relation: String, index: Int)],  // ✅ Correct order
        currentVersion: Int,
        connection: Connection
    ) async throws {
        
        FileLogger.shared.log("\n[Summarization] 🔄 Updating existing summary to version \(currentVersion + 1)")
        
        let newVersion = currentVersion + 1
        
        // Get parent info
        let parentName = try getSubjectName(subjectId: parentId, connection: connection)
        let parentNumber = try getSubjectHierarchyNumber(subjectId: parentId, connection: connection)
        
        FileLogger.shared.log("[Summarization] Parent subject: '\(parentName)' [\(parentNumber)]")
        
        // Take only CHILD_THRESHOLD triplets for this batch
        let tripletsToSummarize = Array(triplets.prefix(CHILD_THRESHOLD))
        
        // Get existing summary content
        let existingSummary = try getExistingSummaryContent(parentId: parentId, connection: connection)
        
        // Convert new triplets to format for summary generation
        let newTripletData = tripletsToSummarize.map { triplet in
            (subject: parentName, relation: triplet.relation, object: triplet.object)
        }
        
        FileLogger.shared.log("[Summarization] ✅ Merging \(tripletsToSummarize.count) new triplets with existing summary")
        
        // Log which triplets are being added
        for (i, triplet) in tripletsToSummarize.enumerated() {
            let tripletNumber = "\(parentNumber).\(triplet.index + 1)"
            FileLogger.shared.log("[Summarization]    [\(tripletNumber)] \(triplet.relation) → \(triplet.object)")
        }
        
        // Generate updated summary by merging with existing
        let updatedSummaryContent = try await generateMergedSummary(
            existingSummary: existingSummary,
            newTriplets: newTripletData,
            parentName: parentName
        )
        
        FileLogger.shared.log("[Summarization] ✅ Generated merged summary (\(updatedSummaryContent.count) chars)")
        
        // Update the existing summary node (always at [parent].1)
        let summaryNumber = "\(parentNumber).1"
        
        try updateSummaryNode(
            parentId: parentId,
            summaryContent: updatedSummaryContent,
            version: newVersion,
            hierarchyNumber: summaryNumber,
            connection: connection
        )
        
        // ✅ DELETE newly summarized triplets from mapping using helper method
        QueryProcessor.shared.removeSummarizedTriplets(forSubjectId: parentId, count: CHILD_THRESHOLD)
        
        FileLogger.shared.log("[Summarization] ✅ Updated [\(summaryNumber)] [SUMMARY \(newVersion)]")
        
        // Check if there are more triplets to summarize
        let remainingTriplets = Array(triplets.dropFirst(CHILD_THRESHOLD))
        if remainingTriplets.count >= CHILD_THRESHOLD {
            FileLogger.shared.log("[Summarization] 🔄 More triplets available, triggering next summary...")
            try await updateExistingSummary(
                parentId: parentId,
                triplets: remainingTriplets,
                currentVersion: newVersion,
                connection: connection
            )
        } else if !remainingTriplets.isEmpty {
            FileLogger.shared.log("[Summarization] 📋 \(remainingTriplets.count) triplets waiting for next batch")
        }
    }
    
    // MARK: - Perform Summarization (First Time)
    
    private func performSummarization(
        parentId: String,
        triplets: [(object: String, relation: String, index: Int)],  // ✅ Correct order
        connection: Connection
    ) async throws {
        FileLogger.shared.log("\n[Summarization] 📝 Creating first summary for parent: \(parentId)")
        
        // Get parent info
        let parentName = try getSubjectName(subjectId: parentId, connection: connection)
        let parentNumber = try getSubjectHierarchyNumber(subjectId: parentId, connection: connection)
        
        FileLogger.shared.log("[Summarization] Parent subject: '\(parentName)' [\(parentNumber)]")
        
        // Take only CHILD_THRESHOLD triplets for this summary
        let tripletsToSummarize = Array(triplets.prefix(CHILD_THRESHOLD))
        
        // Convert to format for summary generation
        let tripletData = tripletsToSummarize.map { triplet in
            (subject: parentName, relation: triplet.relation, object: triplet.object)
        }
        
        FileLogger.shared.log("[Summarization] ✅ Summarizing \(tripletsToSummarize.count) triplets")
        
        // Log which triplets are being summarized
        for (i, triplet) in tripletsToSummarize.enumerated() {
            let tripletNumber = "\(parentNumber).\(triplet.index + 1)"
            FileLogger.shared.log("[Summarization]    [\(tripletNumber)] \(triplet.relation) → \(triplet.object)")
        }
        
        // Generate summary
        let summaryContent = try await generateSummary(
            from: tripletData,
            parentName: parentName
        )
        
        FileLogger.shared.log("[Summarization] ✅ Generated summary (\(summaryContent.count) chars)")
        
        // Create summary node with correct numbering
        // Summary always at [parent].1 (e.g., 2.2.2.1 for parent 2.2.2)
        let summaryNumber = "\(parentNumber).1"
        
        try createSummaryNode(
            parentId: parentId,
            summaryContent: summaryContent,
            version: 1,
            hierarchyNumber: summaryNumber,
            connection: connection
        )
        
        // Mark parent as having summary
        let markQuery = """
            MATCH (s:Subject {id: '\(parentId)'})
            SET s.has_summary = true
        """
        _ = try? connection.query(markQuery)
        
        // ✅ DELETE summarized triplets from mapping using helper method
        QueryProcessor.shared.removeSummarizedTriplets(forSubjectId: parentId, count: CHILD_THRESHOLD)
        
        FileLogger.shared.log("[Summarization] ✅ Completed! Created [\(summaryNumber)] [SUMMARY 1]")
        
        // Check if there are more triplets to summarize (for next batch)
        let remainingTriplets = Array(triplets.dropFirst(CHILD_THRESHOLD))
        if remainingTriplets.count >= CHILD_THRESHOLD {
            FileLogger.shared.log("[Summarization] 🔄 More triplets available, triggering next summary...")
            try await updateExistingSummary(
                parentId: parentId,
                triplets: remainingTriplets,
                currentVersion: 1,
                connection: connection
            )
        } else if !remainingTriplets.isEmpty {
            FileLogger.shared.log("[Summarization] 📋 \(remainingTriplets.count) triplets waiting for next batch")
        }
    }
    
    // MARK: - Get Current Summary Version
    
    private func getCurrentSummaryVersion(parentId: String, connection: Connection) throws -> Int {
        let query = """
            MATCH (s:Subject {parent_id: '\(parentId)', type: 'summary'})
            RETURN s.name
            LIMIT 1
        """
        
        let result = try connection.query(query)
        if try result.hasNext(), let tuple = try result.getNext() {
            let name = (try? tuple.getValue(0) as? String) ?? ""
            // Extract version from "[SUMMARY X]"
            if let range = name.range(of: "\\d+", options: .regularExpression) {
                let versionStr = String(name[range])
                return Int(versionStr) ?? 0
            }
        }
        return 0
    }
    
    // MARK: - Get Existing Summary Content
    
    private func getExistingSummaryContent(parentId: String, connection: Connection) throws -> String {
        let query = """
            MATCH (s:Subject {parent_id: '\(parentId)', type: 'summary'})
            RETURN s.summary_content
            LIMIT 1
        """
        
        let result = try connection.query(query)
        if try result.hasNext(), let tuple = try result.getNext() {
            return (try? tuple.getValue(0) as? String) ?? ""
        }
        return ""
    }
    
    // MARK: - Get Subject Name
    
    private func getSubjectName(subjectId: String, connection: Connection) throws -> String {
        let query = """
            MATCH (s:Subject {id: '\(subjectId)'})
            RETURN s.name
        """
        
        let result = try connection.query(query)
        if try result.hasNext(), let tuple = try result.getNext() {
            return (try? tuple.getValue(0) as? String) ?? "Unknown"
        }
        return "Unknown"
    }
    
    // MARK: - Get Subject Hierarchy Number
    
    private func getSubjectHierarchyNumber(subjectId: String, connection: Connection) throws -> String {
        let query = """
            MATCH (s:Subject {id: '\(subjectId)'})
            RETURN s.hierarchy_number
        """
        
        let result = try connection.query(query)
        if try result.hasNext(), let tuple = try result.getNext() {
            return (try? tuple.getValue(0) as? String) ?? "1.1"
        }
        return "1.1"
    }
    
    // MARK: - Generate Summary
    
    private func generateSummary(
        from triplets: [(subject: String, relation: String, object: String)],
        parentName: String
    ) async throws -> String {
        
        let tripletList = triplets.enumerated().map { index, triplet in
            "\(index + 1). (\(triplet.subject)) --[\(triplet.relation)]--> (\(triplet.object))"
        }.joined(separator: "\n")
        
        let prompt = """
You are given a list of subject–relation–object triplets about "\(parentName)".

Summarize them into a short paragraph (2-3 sentences) while preserving meaning.
Do NOT add new information. Merge ideas logically.

Triplets:
\(tripletList)

Produce the summary:
"""
        
        FileLogger.shared.log("[Summarization] 🌐 Calling Gemini API...")
        let response = try await geminiService.sendMessage(prompt)
        
        return response
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
    
    // MARK: - Generate Merged Summary
    
    private func generateMergedSummary(
        existingSummary: String,
        newTriplets: [(subject: String, relation: String, object: String)],
        parentName: String
    ) async throws -> String {
        
        let tripletList = newTriplets.enumerated().map { index, triplet in
            "\(index + 1). (\(triplet.subject)) --[\(triplet.relation)]--> (\(triplet.object))"
        }.joined(separator: "\n")
        
        let prompt = """
You have an existing summary about "\(parentName)":

EXISTING SUMMARY:
\(existingSummary)

Now you need to merge it with new information from these triplets:

NEW TRIPLETS:
\(tripletList)

Create a MERGED summary that:
1. Preserves all important information from the existing summary
2. Integrates the new triplet information
3. Remains concise (2-4 sentences)
4. Does NOT add any information beyond what's given

Produce the merged summary:
"""
        
        FileLogger.shared.log("[Summarization] 🌐 Calling Gemini API for merge...")
        let response = try await geminiService.sendMessage(prompt)
        
        return response
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
    
    // MARK: - Create Summary Node
    
    private func createSummaryNode(
        parentId: String,
        summaryContent: String,
        version: Int,
        hierarchyNumber: String,
        connection: Connection
    ) throws {
        let summaryId = "\(parentId).summary.\(Int(Date().timeIntervalSince1970))"
        
        let escapedContent = summaryContent
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: " ")
        
        let createQuery = """
            CREATE (s:Subject {
                id: '\(summaryId)',
                name: '[SUMMARY \(version)]',
                keywords: [],
                type: 'summary',
                has_summary: false,
                child_count: 0,
                summary_content: '\(escapedContent)',
                parent_id: '\(parentId)',
                triplet_object: '',
                triplet_relation: 'summarizes',
                hierarchy_number: '\(hierarchyNumber)'
            })
        """
        
        _ = try connection.query(createQuery)
        
        // Link to parent
        let linkQuery = """
            MATCH (parent {id: '\(parentId)'})
            MATCH (summary:Subject {id: '\(summaryId)'})
            CREATE (parent)-[:CONTAINS]->(summary)
        """
        _ = try? connection.query(linkQuery)
        
        FileLogger.shared.log("[Summarization] ✅ Created [\(hierarchyNumber)] [SUMMARY \(version)]")
    }
    
    // MARK: - Update Summary Node
    
    private func updateSummaryNode(
        parentId: String,
        summaryContent: String,
        version: Int,
        hierarchyNumber: String,
        connection: Connection
    ) throws {
        let escapedContent = summaryContent
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: " ")
        
        let updateQuery = """
            MATCH (s:Subject {parent_id: '\(parentId)', type: 'summary'})
            SET s.summary_content = '\(escapedContent)',
                s.name = '[SUMMARY \(version)]'
        """
        
        _ = try connection.query(updateQuery)
        
        FileLogger.shared.log("[Summarization] ✅ Updated [\(hierarchyNumber)] [SUMMARY \(version)]")
    }
}
