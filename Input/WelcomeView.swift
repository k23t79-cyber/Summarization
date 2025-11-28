// WelcomeView.swift
// Original interface - NO database UI
import SwiftUI

struct WelcomeView: View {
    @StateObject private var dataService = DataCollectionService.shared
    @StateObject private var touchTracker = TouchTracker.shared
    
    @State private var userName: String = ""
    @State private var modelName: String = ""
    @State private var navigateToChat = false
    @State private var showSettings = false
    @State private var showAlert = false
    @State private var alertMessage = ""
    
    // Lavender color palette
    private let lavenderLight = Color(red: 0.9, green: 0.88, blue: 1.0)
    private let lavenderMedium = Color(red: 0.75, green: 0.65, blue: 0.95)
    private let lavenderDark = Color(red: 0.6, green: 0.5, blue: 0.85)
    private let lavenderDeep = Color(red: 0.5, green: 0.4, blue: 0.75)
    
    var body: some View {
        ZStack {
            // Lavender gradient background
            LinearGradient(
                gradient: Gradient(colors: [lavenderLight, lavenderMedium, lavenderDeep]),
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()
            
            VStack(spacing: 25) {
                Spacer()
                
                // App Icon
                ZStack {
                    Circle()
                        .fill(Color.white.opacity(0.2))
                        .frame(width: 120, height: 120)
                        .blur(radius: 20)
                    
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 70))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [.white, lavenderLight],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                }
                .padding(.bottom, 10)
                
                // Title
                VStack(spacing: 8) {
                    Text("UsersData")
                        .font(.system(size: 42, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                    
                    Text("Research Data Collection")
                        .font(.subheadline)
                        .foregroundColor(.white.opacity(0.9))
                        .fontWeight(.medium)
                }
                
                Spacer()
                
                // Input Cards
                VStack(spacing: 16) {
                    // Name Input
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Your Name")
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.9))
                            .padding(.leading, 8)
                        
                        TextField("", text: $userName)
                            .placeholder(when: userName.isEmpty) {
                                Text("Enter your name").foregroundColor(.gray)
                            }
                            .padding()
                            .background(Color.white.opacity(0.95))
                            .cornerRadius(12)
                            .shadow(color: lavenderDeep.opacity(0.3), radius: 5, y: 3)
                            .autocapitalization(.words)
                    }
                    .padding(.horizontal, 40)
                    
                    // Model Input
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Device Model")
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.9))
                            .padding(.leading, 8)
                        
                        TextField("", text: $modelName)
                            .placeholder(when: modelName.isEmpty) {
                                Text("e.g., iPhone 15 Pro").foregroundColor(.gray)
                            }
                            .padding()
                            .background(Color.white.opacity(0.95))
                            .cornerRadius(12)
                            .shadow(color: lavenderDeep.opacity(0.3), radius: 5, y: 3)
                            .autocapitalization(.words)
                    }
                    .padding(.horizontal, 40)
                }
                
                Spacer()
                
                // Start Button
                Button(action: startDataCollection) {
                    HStack(spacing: 12) {
                        Image(systemName: "play.circle.fill")
                            .font(.title3)
                        Text("Start Collection")
                            .fontWeight(.semibold)
                    }
                    .foregroundColor(userName.isEmpty || modelName.isEmpty ? .gray : .white)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(
                        LinearGradient(
                            colors: userName.isEmpty || modelName.isEmpty
                                ? [Color.gray.opacity(0.5), Color.gray.opacity(0.3)]
                                : [lavenderDeep, lavenderDark],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .cornerRadius(16)
                    .shadow(color: lavenderDeep.opacity(0.4), radius: 8, y: 4)
                    .padding(.horizontal, 40)
                }
                .disabled(userName.isEmpty || modelName.isEmpty)
                
                // Settings Button
                Button(action: { showSettings = true }) {
                    HStack(spacing: 8) {
                        Image(systemName: "gearshape.fill")
                        Text("Settings")
                    }
                    .font(.subheadline)
                    .foregroundColor(.white)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                    .background(Color.white.opacity(0.2))
                    .cornerRadius(25)
                }
                .padding(.top, 10)
                .padding(.bottom, 40)
            }
        }
        .navigationDestination(isPresented: $navigateToChat) {
            ChatView()
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
        .alert("Notice", isPresented: $showAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(alertMessage)
        }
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
            loadSavedUserInfo()
        }
    }
    
    private func startDataCollection() {
        let trimmedName = userName.trimmingCharacters(in: .whitespaces)
        let trimmedModel = modelName.trimmingCharacters(in: .whitespaces)
        
        guard !trimmedName.isEmpty, !trimmedModel.isEmpty else {
            alertMessage = "Please enter both your name and device model"
            showAlert = true
            return
        }
        
        print("👤 Starting collection for user: \(trimmedName), device: \(trimmedModel)")
        
        // Save user info
        UserDefaults.standard.set(trimmedName, forKey: "lastUserName")
        UserDefaults.standard.set(trimmedModel, forKey: "lastModelName")
        
        // ✅ ADD THIS LINE: Mark user as logged in
        UserDefaults.standard.set(true, forKey: "isUserLoggedIn")
        
        UserDefaults.standard.synchronize()
        
        if dataService.isCollecting {
            print("⚠️ Collection already active. Restarting cleanly.")
            dataService.stopCollection()
        }
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            DataCollectionService.shared.startContinuousCollection()
            print("✅ Data collection started safely.")
            navigateToChat = true
        }
    }
    private func loadSavedUserInfo() {
        if let savedName = UserDefaults.standard.string(forKey: "lastUserName") {
            userName = savedName
        }
        if let savedModel = UserDefaults.standard.string(forKey: "lastModelName") {
            modelName = savedModel
        }
    }
}

extension View {
    func placeholder<Content: View>(
        when shouldShow: Bool,
        alignment: Alignment = .leading,
        @ViewBuilder placeholder: () -> Content
    ) -> some View {
        ZStack(alignment: alignment) {
            placeholder().opacity(shouldShow ? 1 : 0)
            self
        }
    }
}

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var dataService = DataCollectionService.shared
    
    private let lavenderMedium = Color(red: 0.75, green: 0.65, blue: 0.95)
    
    var body: some View {
        NavigationView {
            List {
                Section("Data Collection") {
                    HStack {
                        Image(systemName: "chart.bar.fill")
                            .foregroundColor(lavenderMedium)
                        Text("Status")
                        Spacer()
                        Text(dataService.isCollecting ? "Active" : "Inactive")
                            .foregroundColor(dataService.isCollecting ? .green : .gray)
                            .fontWeight(.medium)
                    }
                    
                    HStack {
                        Image(systemName: "camera.fill")
                            .foregroundColor(lavenderMedium)
                        Text("Snapshots Collected")
                        Spacer()
                        Text("\(dataService.snapshotCount)")
                            .foregroundColor(.blue)
                            .fontWeight(.medium)
                    }
                    
                    let stats = dataService.getStats()
                    HStack {
                        Image(systemName: "cloud.fill")
                            .foregroundColor(lavenderMedium)
                        Text("Pending Upload")
                        Spacer()
                        Text("\(stats.pending)")
                            .foregroundColor(.orange)
                            .fontWeight(.medium)
                    }
                }
                
                Section("Actions") {
                    Button(action: {
                        dataService.triggerManualSync()
                    }) {
                        HStack {
                            Image(systemName: "arrow.clockwise.circle.fill")
                                .foregroundColor(lavenderMedium)
                            Text("Manual Sync")
                        }
                    }
                    
                    if dataService.isCollecting {
                        Button(action: {
                            dataService.stopCollection()
                        }) {
                            HStack {
                                Image(systemName: "stop.circle.fill")
                                    .foregroundColor(.red)
                                Text("Stop Collection")
                                    .foregroundColor(.red)
                            }
                        }
                    }
                }
                
                Section("Debug") {
                    if let logURL = dataService.getDebugLogURL() {
                        ShareLink(item: logURL) {
                            HStack {
                                Image(systemName: "doc.text.fill")
                                    .foregroundColor(lavenderMedium)
                                Text("Share Debug Log")
                            }
                        }
                    }
                }
                
                Section("App Info") {
                    HStack {
                        Image(systemName: "info.circle.fill")
                            .foregroundColor(lavenderMedium)
                        Text("Version")
                        Spacer()
                        Text("1.0")
                            .foregroundColor(.gray)
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                    .foregroundColor(lavenderMedium)
                }
            }
        }
    }
}

struct TouchTrackingModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        TouchTracker.shared.recordTouch(at: value.location)
                    }
                    .onEnded { value in
                        let direction = TouchTracker.shared.determineSwipeDirection(
                            start: value.startLocation,
                            end: value.location
                        )
                        if direction != "Tap" {
                            TouchTracker.shared.recordSwipe(direction: direction)
                        }
                    }
            )
    }
}

extension View {
    func trackTouches() -> some View {
        self.modifier(TouchTrackingModifier())
    }
}
