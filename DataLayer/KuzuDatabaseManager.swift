//
//  KuzuDatabaseManager.swift
//  UsersData
//
//  Updated Schema: Domain → Topic → Subject → Query → Triplet
//

import Foundation
import Kuzu

class KuzuDatabaseManager {
    static let shared = KuzuDatabaseManager()
    
    private var database: Database?
    var connection: Connection?
    var isReady = false
    
    private init() {}
    
    // MARK: - Initialize Database
    
    func initialize() {
        do {
            guard let documentsPath = FileManager.default.urls(
                for: .documentDirectory,
                in: .userDomainMask
            ).first else {
                print("❌ Could not find documents directory")
                return
            }
            
            let dbPath = documentsPath.appendingPathComponent("usersdata_db")
            print("📁 Database path: \(dbPath.path)")
            
            database = try Database(dbPath.path)
            connection = try Connection(database!)
            
            try setupSchema()
            
            isReady = true
            print("✅ Kuzu database initialized successfully")
            
        } catch {
            print("❌ Database initialization error: \(error)")
            isReady = false
        }
    }
    
    // MARK: - Setup Schema (NEW STRUCTURE)
    
    private func setupSchema() throws {
        guard let conn = connection else {
            throw NSError(domain: "KuzuDatabaseManager", code: -1)
        }
        
        print("📊 Setting up Kuzu schema...")
        
        // ====================================
        // CRITICAL: DROP OLD TABLES FIRST
        // ====================================
        
        print("🗑️ Dropping old schema if exists...")
        
        // Drop old relationships first (to avoid foreign key issues)
        do {
            try conn.query("DROP TABLE IF EXISTS CONCEPT_RELATES_TO")
            print("   ✅ Dropped CONCEPT_RELATES_TO")
        } catch {
            print("   ℹ️ CONCEPT_RELATES_TO didn't exist")
        }
        
        // Drop old Concept table
        do {
            try conn.query("DROP TABLE IF EXISTS Concept")
            print("   ✅ Dropped Concept table")
        } catch {
            print("   ℹ️ Concept table didn't exist")
        }
        
        // Drop other relationships that might reference old schema
        do {
            try conn.query("DROP TABLE IF EXISTS HAS_TRIPLET")
            try conn.query("DROP TABLE IF EXISTS ASKS_ABOUT")
            try conn.query("DROP TABLE IF EXISTS CONTAINS")
            try conn.query("DROP TABLE IF EXISTS HAS_TOPIC")
            print("   ✅ Dropped all relationships")
        } catch {
            print("   ℹ️ Some relationships didn't exist")
        }
        
        // Drop all node tables
        do {
            try conn.query("DROP TABLE IF EXISTS Triplet")
            try conn.query("DROP TABLE IF EXISTS QueryRelationship")
            try conn.query("DROP TABLE IF EXISTS Query")
            try conn.query("DROP TABLE IF EXISTS Subject")
            try conn.query("DROP TABLE IF EXISTS Topic")
            try conn.query("DROP TABLE IF EXISTS Domain")
            print("   ✅ Dropped all node tables")
        } catch {
            print("   ℹ️ Some node tables didn't exist")
        }
        
        print("✅ Old schema cleaned")
        
        // ====================================
        // CREATE NEW SCHEMA
        // ====================================
        
        print("🏗️ Creating new schema...")
        
        // 1. Domain Node
        try conn.query("""
            CREATE NODE TABLE Domain(
                id STRING,
                name STRING,
                PRIMARY KEY(id)
            )
        """)
        print("   ✅ Created Domain table")
        
        // 2. Topic Node (WITH keywords & themes)
        try conn.query("""
            CREATE NODE TABLE Topic(
                id STRING,
                name STRING,
                keywords STRING[],
                themes STRING[],
                complexity DOUBLE,
                PRIMARY KEY(id)
            )
        """)
        print("   ✅ Created Topic table")
        
   
        // 3. Subject Node (NEW - replaces Concept) WITH SUMMARIZATION FIELDS
        try conn.query("""
            CREATE NODE TABLE Subject(
                id STRING,
                name STRING,
                keywords STRING[],
                type STRING DEFAULT 'subject',
                has_summary BOOLEAN DEFAULT false,
                child_count INT64 DEFAULT 0,
                summary_content STRING,
                parent_id STRING,
                triplet_object STRING DEFAULT '',
                triplet_relation STRING DEFAULT '',
                hierarchy_number STRING DEFAULT '',
                PRIMARY KEY(id)
            )
        """)
        print("   ✅ Created Subject table")
        
        // 4. Query Node
        try conn.query("""
            CREATE NODE TABLE Query(
                id STRING,
                query_text STRING,
                keywords STRING[],
                domain STRING,
                complexity DOUBLE,
                timestamp INT64,
                PRIMARY KEY(id)
            )
        """)
        print("   ✅ Created Query table")
        
        // 5. Triplet Node
        try conn.query("""
            CREATE NODE TABLE Triplet(
                id STRING,
                subject STRING,
                relation STRING,
                object STRING,
                PRIMARY KEY(id)
            )
        """)
        print("   ✅ Created Triplet table")
        
        // 6. QueryRelationship Node
        try conn.query("""
            CREATE NODE TABLE QueryRelationship(
                id STRING,
                relation_type STRING,
                PRIMARY KEY(id)
            )
        """)
        print("   ✅ Created QueryRelationship table")
        
        print("✅ Node tables created")
        
        // ====================================
        // RELATIONSHIP TABLES
        // ====================================
        
        // Domain → Topic
        try conn.query("""
            CREATE REL TABLE HAS_TOPIC(
                FROM Domain TO Topic
            )
        """)
        print("   ✅ Created HAS_TOPIC relationship")
        
        // Topic → Subject (NOT Concept!)
        try conn.query("""
            CREATE REL TABLE CONTAINS(
                FROM Topic TO Subject
            )
        """)
        print("   ✅ Created CONTAINS relationship")
        
        // Query → QueryRelationship
        try conn.query("""
            CREATE REL TABLE ASKS_ABOUT(
                FROM Query TO QueryRelationship
            )
        """)
        print("   ✅ Created ASKS_ABOUT relationship")
        
        // QueryRelationship → Subject (NOT Concept!)
        try conn.query("""
            CREATE REL TABLE SUBJECT_RELATES_TO(
                FROM QueryRelationship TO Subject
            )
        """)
        print("   ✅ Created SUBJECT_RELATES_TO relationship")
        
        // Query → Triplet
        try conn.query("""
            CREATE REL TABLE HAS_TRIPLET(
                FROM Query TO Triplet
            )
        """)
        print("   ✅ Created HAS_TRIPLET relationship")
        
        print("✅ Relationship tables created")
        print("✅ Schema setup complete")
    }
   
    // MARK: - Insert Domain
    
    func insertDomain(id: String, name: String) throws {
        guard let conn = connection else {
            throw NSError(domain: "KuzuDatabaseManager", code: -1)
        }
        
        let query = """
            CREATE (d:Domain {
                id: '\(id)',
                name: '\(name)'
            })
        """
        
        _ = try conn.query(query)
        print("✅ Inserted Domain: \(name) [\(id)]")
    }
    
    // MARK: - Insert Topic (WITH keywords & themes)
    
    func insertTopic(
        id: String,
        name: String,
        keywords: [String],
        themes: [String],
        complexity: QueryComplexity,
        underDomain domainId: String
    ) throws {
        guard let conn = connection else {
            throw NSError(domain: "KuzuDatabaseManager", code: -1)
        }
        
        let complexityValue: Double
        switch complexity {
        case .simple: complexityValue = 0.3
        case .medium: complexityValue = 0.6
        case .complex: complexityValue = 0.9
        }
        
        let keywordsArray = "[\(keywords.map { "'\(escapeForCypher($0))'" }.joined(separator: ", "))]"
        let themesArray = "[\(themes.map { "'\(escapeForCypher($0))'" }.joined(separator: ", "))]"
        
        let createTopicQuery = """
            CREATE (t:Topic {
                id: '\(id)',
                name: '\(escapeForCypher(name))',
                keywords: \(keywordsArray),
                themes: \(themesArray),
                complexity: \(complexityValue)
            })
        """
        
        _ = try conn.query(createTopicQuery)
        
        let linkQuery = """
            MATCH (d:Domain {id: '\(domainId)'}), (t:Topic {id: '\(id)'})
            CREATE (d)-[:HAS_TOPIC]->(t)
        """
        
        _ = try conn.query(linkQuery)
        
        print("✅ Inserted Topic: \(name) [\(id)] under Domain [\(domainId)]")
    }
    
    // MARK: - Insert Subject (FLAT under Topic)
    
    func insertSubject(
        id: String,
        name: String,
        keywords: [String],
        underTopic topicId: String
    ) throws {
        guard let conn = connection else {
            throw NSError(domain: "KuzuDatabaseManager", code: -1)
        }
        
        let keywordsArray = "[\(keywords.map { "'\(escapeForCypher($0))'" }.joined(separator: ", "))]"
        
        let createSubjectQuery = """
            CREATE (s:Subject {
                id: '\(id)',
                name: '\(escapeForCypher(name))',
                keywords: \(keywordsArray),
                type: 'subject',
                has_summary: false,
                child_count: 0,
                summary_content: '',
                parent_id: '\(topicId)'
            })
        """
        _ = try conn.query(createSubjectQuery)
        
        let linkToTopicQuery = """
            MATCH (t:Topic {id: '\(topicId)'}), (s:Subject {id: '\(id)'})
            CREATE (t)-[:CONTAINS]->(s)
        """
        
        _ = try conn.query(linkToTopicQuery)
        
        print("✅ Inserted Subject: \(name) [\(id)] under Topic [\(topicId)]")
    }
    
    // MARK: - Find or Create Subject with Keyword Similarity
    
    func findOrCreateSubject(
        name: String,
        keywords: [String],
        underTopic topicId: String,
        similarityThreshold: Double = 0.7
    ) throws -> String {
        guard let conn = connection else {
            throw NSError(domain: "KuzuDatabaseManager", code: -1)
        }
        
        // Get all subjects under this topic
        let searchQuery = """
            MATCH (t:Topic {id: '\(topicId)'})-[:CONTAINS]->(s:Subject)
            RETURN s.id, s.name, s.keywords
        """
        
        let result = try conn.query(searchQuery)
        
        while try result.hasNext() {
            if let tuple = try result.getNext() {
                let existingId = (try? tuple.getValue(0) as? String) ?? ""
                let existingName = (try? tuple.getValue(1) as? String) ?? ""
                
                // Get existing keywords (handle both string and array types)
                var existingKeywords: [String] = []
                if let keywordsStr = try? tuple.getValue(2) as? String {
                    existingKeywords = keywordsStr.components(separatedBy: ", ")
                }
                
                // Calculate keyword similarity
                let similarity = calculateKeywordSimilarity(
                    keywords1: keywords,
                    keywords2: existingKeywords
                )
                
                // If similarity above threshold, return existing subject
                if similarity >= similarityThreshold {
                    print("✅ Found similar subject: \(existingName) (similarity: \(String(format: "%.2f", similarity)))")
                    return existingId
                }
            }
        }
        
        // No similar subject found, create new one
        let newSubjectId = "\(topicId).\(Int(Date().timeIntervalSince1970)).\(Int.random(in: 100...999))"
        
        try insertSubject(
            id: newSubjectId,
            name: name,
            keywords: keywords,
            underTopic: topicId
        )
        
        return newSubjectId
    }
    
    // MARK: - Calculate Keyword Similarity
    
    private func calculateKeywordSimilarity(keywords1: [String], keywords2: [String]) -> Double {
        let set1 = Set(keywords1.map { $0.lowercased() })
        let set2 = Set(keywords2.map { $0.lowercased() })
        
        let intersection = set1.intersection(set2).count
        let union = set1.union(set2).count
        
        return union > 0 ? Double(intersection) / Double(union) : 0.0
    }
    
    // MARK: - Insert Query with Metadata
    
    func insertQueryWithMetadata(
        queryText: String,
        keywords: [String],
        domain: String,
        complexity: Double,
        relatedSubjectId: String,
        relationType: String
    ) throws -> String {
        guard let conn = connection else {
            throw NSError(domain: "KuzuDatabaseManager", code: -1)
        }
        
        let queryId = "Q_\(Int(Date().timeIntervalSince1970))_\(Int.random(in: 1000...9999))"
        let relationshipId = "R_\(Int(Date().timeIntervalSince1970))_\(Int.random(in: 1000...9999))"
        let timestamp = Int(Date().timeIntervalSince1970)
        
        let keywordsArray = "[\(keywords.map { "'\(escapeForCypher($0))'" }.joined(separator: ", "))]"
        
        // Create Query node
        let createQueryQuery = """
            CREATE (q:Query {
                id: '\(queryId)',
                query_text: '\(escapeForCypher(queryText))',
                keywords: \(keywordsArray),
                domain: '\(domain)',
                complexity: \(complexity),
                timestamp: \(timestamp)
            })
        """
        
        _ = try conn.query(createQueryQuery)
        
        // Create QueryRelationship node
        let createRelQuery = """
            CREATE (r:QueryRelationship {
                id: '\(relationshipId)',
                relation_type: '\(relationType)'
            })
        """
        
        _ = try conn.query(createRelQuery)
        
        // Link Query → QueryRelationship
        let linkQueryToRelQuery = """
            MATCH (q:Query {id: '\(queryId)'}), (r:QueryRelationship {id: '\(relationshipId)'})
            CREATE (q)-[:ASKS_ABOUT]->(r)
        """
        
        _ = try conn.query(linkQueryToRelQuery)
        
        // Link QueryRelationship → Subject
        let linkRelToSubjectQuery = """
            MATCH (r:QueryRelationship {id: '\(relationshipId)'}), (s:Subject {id: '\(relatedSubjectId)'})
            CREATE (r)-[:SUBJECT_RELATES_TO]->(s)
        """
        
        _ = try conn.query(linkRelToSubjectQuery)
        
        print("✅ Inserted Query: \(queryId)")
        
        return queryId
    }
    
    // MARK: - Get Topic with Keywords and Themes
    
    func getTopicDetails(topicId: String) throws -> (keywords: [String], themes: [String])? {
        guard let conn = connection else { return nil }
        
        let query = """
            MATCH (t:Topic {id: '\(topicId)'})
            RETURN t.keywords, t.themes
        """
        
        let result = try conn.query(query)
        
        if try result.hasNext(), let tuple = try result.getNext() {
            var keywords: [String] = []
            var themes: [String] = []
            
            // Handle keywords array
            if let keywordsStr = try? tuple.getValue(0) as? String {
                keywords = keywordsStr.components(separatedBy: ", ")
            }
            
            // Handle themes array
            if let themesStr = try? tuple.getValue(1) as? String {
                themes = themesStr.components(separatedBy: ", ")
            }
            
            return (keywords, themes)
        }
        
        return nil
    }
    
    // MARK: - Escape for Cypher
    
    private func escapeForCypher(_ str: String) -> String {
        return str
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
    }
}
