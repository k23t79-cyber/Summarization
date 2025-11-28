// ContentView.swift - Complete with Permission Check
import SwiftUI
import CoreLocation

struct ContentView: View {
    @StateObject private var dataService = DataCollectionService.shared
    @StateObject private var locationManager = LocationManager.shared
    @State private var showPermissionWarning = false
    
    var body: some View {
        ZStack {
            // Your main content
            WelcomeView()
            
            // Show permission warning overlay if needed
            if showPermissionWarning {
                PermissionUpgradeView()
                    .transition(.move(edge: .bottom))
            }
        }
        .onAppear {
            checkLocationPermission()
        }
        .onChange(of: locationManager.authorizationStatus) { oldValue, newValue in
            checkLocationPermission()
        }
    }
    
    private func checkLocationPermission() {
        let status = locationManager.authorizationStatus
        
        // Show warning if only "When In Use" permission
        if status == .authorizedWhenInUse {
            withAnimation {
                showPermissionWarning = true
            }
        } else if status == .authorizedAlways {
            withAnimation {
                showPermissionWarning = false
            }
        }
    }
}

// MARK: - Permission Upgrade View


#Preview {
    ContentView()
}
