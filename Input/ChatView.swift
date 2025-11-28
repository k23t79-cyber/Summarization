// ChatView.swift
// Lavender-themed chat interface with typing tracking and Kuzu hierarchical storage
import SwiftUI

struct ChatView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var touchTracker = TouchTracker.shared
    @StateObject private var dataService = DataCollectionService.shared
    @StateObject private var typingTracker = TypingTracker.shared
    
    @State private var messageText: String = ""
    @State private var previousText: String = ""
    @State private var messages: [ChatMessage] = []
    @FocusState private var isTextFieldFocused: Bool
    
    // Lavender color palette
    private let lavenderLight = Color(red: 0.9, green: 0.88, blue: 1.0)
    private let lavenderMedium = Color(red: 0.75, green: 0.65, blue: 0.95)
    private let lavenderDark = Color(red: 0.6, green: 0.5, blue: 0.85)
    private let lavenderDeep = Color(red: 0.5, green: 0.4, blue: 0.75)
    
    struct ChatMessage: Identifiable {
        let id = UUID()
        let text: String
        let isUser: Bool
        let timestamp: Date
    }
    
    var body: some View {
        ZStack {
            // Lavender gradient background
            LinearGradient(
                gradient: Gradient(colors: [lavenderLight, lavenderMedium]),
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
            
            VStack(spacing: 0) {
                // Header
                headerView
                
                // Messages ScrollView
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            ForEach(messages) { message in
                                MessageBubble(
                                    message: message,
                                    lavenderDeep: lavenderDeep
                                )
                                .id(message.id)
                            }
                        }
                        .padding()
                    }
                    .onChange(of: messages.count) { _, _ in
                        if let lastMessage = messages.last {
                            withAnimation {
                                proxy.scrollTo(lastMessage.id, anchor: .bottom)
                            }
                        }
                    }
                }
                
                // Input Area
                inputArea
            }
        }
        .navigationBarHidden(true)
        .trackTouches()
        .gesture(
            MagnificationGesture(minimumScaleDelta: 0.01)
                .onChanged { scale in
                    touchTracker.recordMagnification(scale: scale)
                }
                .onEnded { _ in
                    touchTracker.endMagnification()
                }
        )
        .onAppear {
            addWelcomeMessage()
        }
    }
    
    // MARK: - Header View
    
    private var headerView: some View {
        HStack {
            Button(action: {
                UserDefaults.standard.set(false, forKey: "isUserLoggedIn")
                            dataService.stopCollection()
                            dismiss()
                dataService.stopCollection()
                dismiss()
            }) {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.left.circle.fill")
                        .font(.title3)
                    Text("Logout")
                        .fontWeight(.medium)
                }
                .foregroundColor(.white)
            }
            
            Spacer()
            
            VStack(spacing: 2) {
                Text("Chat")
                    .font(.headline)
                    .foregroundColor(.white)
                
                Text("WPM: \(typingTracker.currentWPM)")
                    .font(.caption2)
                    .foregroundColor(.white.opacity(0.8))
            }
            
            Spacer()
            
            // Status indicator
            HStack(spacing: 6) {
                Circle()
                    .fill(dataService.isCollecting ? Color.green : Color.gray)
                    .frame(width: 10, height: 10)
                
                Text("\(dataService.snapshotCount)")
                    .font(.caption)
                    .foregroundColor(.white)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.white.opacity(0.2))
            .cornerRadius(20)
        }
        .padding()
        .background(lavenderDeep.opacity(0.5))
    }
    
    // MARK: - Input Area
    
    private var inputArea: some View {
        HStack(spacing: 12) {
            TextField("Type a message...", text: $messageText)
                .padding()
                .background(Color.white)
                .cornerRadius(25)
                .focused($isTextFieldFocused)
                .onChange(of: messageText) { oldValue, newValue in
                    // Track typing
                    typingTracker.trackTyping(newValue: newValue, oldValue: oldValue)
                    
                    // Debug logging
                    if newValue.count > oldValue.count {
                        print("⌨️ Character typed! Total chars: \(newValue.count)")
                        print("⌨️ Current WPM: \(typingTracker.currentWPM)")
                    } else if newValue.count < oldValue.count {
                        print("⌨️ Character deleted")
                    }
                }
            
            Button(action: sendMessage) {
                Image(systemName: "paperplane.fill")
                    .font(.title3)
                    .foregroundColor(.white)
                    .frame(width: 44, height: 44)
                    .background(
                        Circle()
                            .fill(messageText.isEmpty ? Color.gray : lavenderDeep)
                    )
            }
            .disabled(messageText.isEmpty)
        }
        .padding()
        .background(Color.white.opacity(0.3))
    }
    
    // MARK: - Helper Methods

    private func sendMessage() {
        let trimmed = messageText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        
        // 1. Add user's message to chat
        let userMessage = ChatMessage(
            text: trimmed,
            isUser: true,
            timestamp: Date()
        )
        messages.append(userMessage)
        
        // 2. Store query text and clear input
        let query = trimmed
        messageText = ""
        
        // 3. Show typing indicator
        let typingIndicator = ChatMessage(
            text: "...",
            isUser: false,
            timestamp: Date()
        )
        messages.append(typingIndicator)
        
        // 4. Process query asynchronously
        Task {
            do {
                // ✅ Use QueryProcessor with complete data layer flow
                let response = try await QueryProcessor.shared.processQuery(query)
                
                // 5. Update UI on main thread
                await MainActor.run {
                    // Remove typing indicator
                    if let lastMessage = messages.last, lastMessage.text == "..." {
                        messages.removeLast()
                    }
                    
                    // Add bot response
                    let botMessage = ChatMessage(
                        text: response,
                        isUser: false,
                        timestamp: Date()
                    )
                    messages.append(botMessage)
                }
                
            } catch {
                // 6. Handle errors gracefully
                print("❌ Query processing error: \(error.localizedDescription)")
                
                await MainActor.run {
                    // Remove typing indicator
                    if let lastMessage = messages.last, lastMessage.text == "..." {
                        messages.removeLast()
                    }
                    
                    // Add error message
                    let errorMessage = ChatMessage(
                        text: "I encountered an error processing your question. Please try again.",
                        isUser: false,
                        timestamp: Date()
                    )
                    messages.append(errorMessage)
                }
            }
        }
    }
    private func addWelcomeMessage() {
        let welcome = ChatMessage(
            text: "Hi! 👋 Start typing to test the data collection. Your queries will be stored in a hierarchical knowledge graph!",
            isUser: false,
            timestamp: Date()
        )
        messages.append(welcome)
    }
    
    /// Extract keywords from query (dummy implementation)
    private func extractKeywords(from query: String) -> [String] {
        // Simple keyword extraction - remove common words
        let commonWords = Set(["what", "is", "the", "how", "does", "can", "do", "a", "an", "to", "in", "for", "of", "with", "on", "at", "by", "are", "was", "were", "about", "explain", "tell", "me"])
        
        let words = query.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count > 2 && !commonWords.contains($0) }
        
        // Return unique keywords, max 5
        return Array(Set(words)).prefix(5).map { String($0) }
    }
    
    /// Determine domain based on query content
    private func determineDomain(from query: String) -> String {
        let lowerQuery = query.lowercased()
        
        // Machine Learning keywords
        let mlKeywords = ["machine learning", "ml", "model", "train", "algorithm", "neural", "network", "supervised", "unsupervised", "classification", "regression", "svm", "decision tree", "random forest", "clustering", "deep learning", "cnn", "rnn", "transformer", "kernel", "hyperplane"]
        
        // Web Development keywords
        let webKeywords = ["web", "html", "css", "javascript", "react", "vue", "angular", "frontend", "backend", "api", "rest", "graphql", "node", "express", "database", "mongodb", "sql"]
        
        // Check for domain
        for keyword in mlKeywords {
            if lowerQuery.contains(keyword) {
                return "Machine Learning"
            }
        }
        
        for keyword in webKeywords {
            if lowerQuery.contains(keyword) {
                return "Web Development"
            }
        }
        
        // Default to Machine Learning for testing
        return "Machine Learning"
    }
    
    /// Calculate query complexity (dummy implementation)
    private func calculateComplexity(from query: String) -> Double {
        // Simple complexity score based on:
        // - Query length
        // - Number of technical terms
        // - Question complexity
        
        let wordCount = query.components(separatedBy: .whitespaces).count
        let technicalTerms = ["algorithm", "model", "neural", "network", "supervised", "classification", "regression", "optimization", "gradient", "loss", "kernel", "hyperplane"]
        
        var complexityScore = 0.3 // Base score
        
        // Length factor
        if wordCount > 15 {
            complexityScore += 0.2
        } else if wordCount > 8 {
            complexityScore += 0.1
        }
        
        // Technical terms factor
        let lowerQuery = query.lowercased()
        let techTermCount = technicalTerms.filter { lowerQuery.contains($0) }.count
        complexityScore += Double(techTermCount) * 0.15
        
        // Question type factor
        if lowerQuery.contains("how") || lowerQuery.contains("why") {
            complexityScore += 0.1
        }
        
        // Cap at 1.0
        return min(complexityScore, 1.0)
    }
    
    /// Determine which concept ID to link the query to
    private func determineConceptId(from query: String) -> String {
        let lowerQuery = query.lowercased()
        
        // Check for specific concepts in hierarchy (most specific first)
        
        // Level 5 - RBF Kernel
        if lowerQuery.contains("rbf") || lowerQuery.contains("radial basis") {
            return "1.1.2.1.2.1.1"
        }
        
        // Level 4 - Kernel Trick & Hyperplane
        if lowerQuery.contains("kernel trick") || lowerQuery.contains("kernel method") {
            return "1.1.2.1.2.1"
        }
        
        if lowerQuery.contains("hyperplane") {
            return "1.1.2.1.2.2"
        }
        
        // Level 3 - SVM, Decision Trees, Linear Regression
        if lowerQuery.contains("svm") || lowerQuery.contains("support vector") {
            return "1.1.2.1.2"
        }
        
        if lowerQuery.contains("decision tree") {
            return "1.1.2.1.1"
        }
        
        if lowerQuery.contains("linear regression") {
            return "1.1.2.2.1"
        }
        
        // Level 2 - Classification & Regression
        if lowerQuery.contains("classification") || lowerQuery.contains("classify") {
            return "1.1.2.1"
        }
        
        if lowerQuery.contains("regression") || lowerQuery.contains("predict") {
            return "1.1.2.2"
        }
        
        // Level 1 - Learning types
        if lowerQuery.contains("supervised") {
            return "1.1.2"
        }
        
        if lowerQuery.contains("unsupervised") || lowerQuery.contains("clustering") || lowerQuery.contains("kmeans") {
            return "1.1.3"
        }
        
        if lowerQuery.contains("reinforcement") || lowerQuery.contains("agent") || lowerQuery.contains("reward") {
            return "1.1.4"
        }
        
        if lowerQuery.contains("algorithm") {
            return "1.1.1"
        }
        
        // Default to Machine Learning Fundamentals
        return "1.1.1"
    }
    
    /// Determine relationship type based on query
    private func determineRelationType(from query: String) -> String {
        let lowerQuery = query.lowercased()
        
        // Check query patterns
        if lowerQuery.contains("what is") || lowerQuery.contains("define") || lowerQuery.contains("meaning") {
            return "defines"
        }
        
        if lowerQuery.contains("how does") || lowerQuery.contains("how to") || lowerQuery.contains("work") {
            return "employs"
        }
        
        if lowerQuery.contains("example") || lowerQuery.contains("use case") {
            return "uses"
        }
        
        if lowerQuery.contains("type") || lowerQuery.contains("kind") || lowerQuery.contains("category") {
            return "includes"
        }
        
        if lowerQuery.contains("compare") || lowerQuery.contains("difference") || lowerQuery.contains("versus") {
            return "relates_to"
        }
        
        if lowerQuery.contains("perform") || lowerQuery.contains("apply") {
            return "performs"
        }
        
        // Default relation
        return "employs"
    }
}

// MARK: - Message Bubble

struct MessageBubble: View {
    let message: ChatView.ChatMessage
    let lavenderDeep: Color
    
    var body: some View {
        HStack {
            if message.isUser { Spacer(minLength: 60) }
            
            VStack(alignment: message.isUser ? .trailing : .leading, spacing: 4) {
                Text(message.text)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(
                        message.isUser
                            ? LinearGradient(
                                colors: [lavenderDeep, lavenderDeep.opacity(0.8)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                            : LinearGradient(
                                colors: [Color.white, Color.white.opacity(0.95)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                    )
                    .foregroundColor(message.isUser ? .white : .black)
                    .cornerRadius(20)
                    .shadow(color: .black.opacity(0.1), radius: 3, y: 2)
                
                Text(message.timestamp, style: .time)
                    .font(.caption2)
                    .foregroundColor(.white.opacity(0.7))
            }
            
            if !message.isUser { Spacer(minLength: 60) }
        }
    }
}

// MARK: - Preview

struct ChatView_Previews: PreviewProvider {
    static var previews: some View {
        NavigationStack {
            ChatView()
        }
    }
}
