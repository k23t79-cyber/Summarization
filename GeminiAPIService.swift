import Foundation

class GeminiAPIService {
    private let apiKey = "AIzaSyAnqZCvbX-iJ2evpv7FwpS6K6h498uPb2g"
    private let apiURL = "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent"
    
    struct GeminiRequest: Codable {
        let contents: [Content]
        
        struct Content: Codable {
            let parts: [Part]
            
            struct Part: Codable {
                let text: String
            }
        }
    }
    
    struct GeminiResponse: Codable {
        let candidates: [Candidate]?
        let error: ErrorResponse?
        
        struct Candidate: Codable {
            let content: Content
            
            struct Content: Codable {
                let parts: [Part]
                
                struct Part: Codable {
                    let text: String
                }
            }
        }
        
        struct ErrorResponse: Codable {
            let code: Int
            let message: String
            let status: String
        }
    }
    
    func sendMessage(_ message: String) async throws -> String {
        // Build URL with API key
        guard let url = URL(string: "\(apiURL)?key=\(apiKey)") else {
            throw APIError.invalidURL
        }
        
        print("🌐 URL: \(url.absoluteString)")
        
        // Create request body
        let requestBody = GeminiRequest(
            contents: [
                GeminiRequest.Content(
                    parts: [GeminiRequest.Content.Part(text: message)]
                )
            ]
        )
        
        // Configure request
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        
        // Encode body
        let encoder = JSONEncoder()
        request.httpBody = try encoder.encode(requestBody)
        
        print("📤 Sending request...")
        
        // Make request
        let (data, response) = try await URLSession.shared.data(for: request)
        
        // Check response
        guard let httpResponse = response as? HTTPURLResponse else {
            throw APIError.invalidResponse
        }
        
        print("📊 Status: \(httpResponse.statusCode)")
        
        // Print response for debugging
        if let responseString = String(data: data, encoding: .utf8) {
            print("📥 Response: \(responseString)")
        }
        
        guard httpResponse.statusCode == 200 else {
            if let errorResponse = try? JSONDecoder().decode(GeminiResponse.self, from: data),
               let error = errorResponse.error {
                throw APIError.serverError(code: error.code, message: error.message)
            }
            throw APIError.httpError(statusCode: httpResponse.statusCode)
        }
        
        // Decode response
        let decoder = JSONDecoder()
        let geminiResponse = try decoder.decode(GeminiResponse.self, from: data)
        
        guard let candidate = geminiResponse.candidates?.first,
              let part = candidate.content.parts.first else {
            throw APIError.noContent
        }
        
        return part.text
    }
    
    enum APIError: LocalizedError {
        case invalidURL
        case invalidResponse
        case noContent
        case httpError(statusCode: Int)
        case serverError(code: Int, message: String)
        
        var errorDescription: String? {
            switch self {
            case .invalidURL:
                return "Invalid API URL"
            case .invalidResponse:
                return "Invalid response from server"
            case .noContent:
                return "No content in response"
            case .httpError(let statusCode):
                return "HTTP Error: \(statusCode)"
            case .serverError(let code, let message):
                return "Server Error (\(code)): \(message)"
            }
        }
    }
}
