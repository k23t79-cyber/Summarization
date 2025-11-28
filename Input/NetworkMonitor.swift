// NetworkMonitor.swift
// Enhanced network monitoring with state change detection
import Foundation
import Network
import Combine

class NetworkMonitor: ObservableObject {
    static let shared = NetworkMonitor()
    
    @Published var isConnected: Bool = false
    @Published var connectionType: NWInterface.InterfaceType?
    
    // ✅ NEW: Network state change notification
    let networkStatusChanged = PassthroughSubject<Bool, Never>()
    
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "NetworkMonitor")
    private var previousStatus: Bool = false
    
    private init() {
        print("🌐 NetworkMonitor initialized")
    }
    
    func startMonitoring() {
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self = self else { return }
            
            let newStatus = path.status == .satisfied
            let newConnectionType = path.availableInterfaces.first?.type
            
            DispatchQueue.main.async {
                // Update published properties
                self.isConnected = newStatus
                self.connectionType = newConnectionType
                
                // ✅ NEW: Detect network state CHANGE
                if self.previousStatus != newStatus {
                    print("\n🔄 ========== NETWORK STATE CHANGED ==========")
                    print("⏰ Time: \(Date().formatted())")
                    print("📡 Previous: \(self.previousStatus ? "CONNECTED" : "DISCONNECTED")")
                    print("📡 Current: \(newStatus ? "CONNECTED" : "DISCONNECTED")")
                    
                    if newStatus {
                        print("✅ Network is now ONLINE!")
                        print("🚀 Triggering immediate sync of pending data...")
                        
                        // Notify observers that network is back
                        self.networkStatusChanged.send(true)
                    } else {
                        print("❌ Network is now OFFLINE!")
                        print("📦 Data will accumulate in local database")
                        
                        // Notify observers that network is lost
                        self.networkStatusChanged.send(false)
                    }
                    print("=============================================\n")
                    
                    self.previousStatus = newStatus
                }
            }
        }
        
        monitor.start(queue: queue)
        print("✅ Network monitoring started")
    }
    
    func stopMonitoring() {
        monitor.cancel()
        print("❌ Network monitoring stopped")
    }
    
    // ✅ NEW: Check if network is available before upload
    func isNetworkAvailable() -> Bool {
        return isConnected
    }
    
    // ✅ NEW: Get connection type string
    func getConnectionTypeString() -> String {
        guard let type = connectionType else {
            return "No Connection"
        }
        
        switch type {
        case .wifi:
            return "WiFi"
        case .cellular:
            return "Cellular"
        case .wiredEthernet:
            return "Ethernet"
        case .loopback:
            return "Loopback"
        case .other:
            return "Other"
        @unknown default:
            return "Unknown"
        }
    }
}
