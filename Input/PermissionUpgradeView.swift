//
//  PermissionUpgradeView.swift
//  UsersData
//
//  Created by Ri on 12/11/25.
//


// PermissionUpgradeView.swift
import SwiftUI
import CoreLocation

struct PermissionUpgradeView: View {
    @Environment(\.openURL) var openURL
    
    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "location.fill.viewfinder")
                .font(.system(size: 60))
                .foregroundColor(.red)
            
            Text("⚠️ Background Tracking Disabled")
                .font(.title2)
                .bold()
            
            Text("You have \"While Using App\" permission")
                .foregroundColor(.orange)
            
            Text("For continuous data collection, you MUST enable \"Always Allow\" location access.")
                .multilineTextAlignment(.center)
                .padding()
            
            VStack(alignment: .leading, spacing: 15) {
                Text("How to Fix:")
                    .font(.headline)
                
                HStack(alignment: .top) {
                    Text("1.")
                        .bold()
                    Text("Tap \"Open Settings\" below")
                }
                
                HStack(alignment: .top) {
                    Text("2.")
                        .bold()
                    Text("Tap \"Location\"")
                }
                
                HStack(alignment: .top) {
                    Text("3.")
                        .bold()
                    Text("Select \"Always\"")
                        .bold()
                        .foregroundColor(.green)
                }
                
                HStack(alignment: .top) {
                    Text("4.")
                        .bold()
                    Text("Return to app")
                }
            }
            .padding()
            .background(Color.blue.opacity(0.1))
            .cornerRadius(10)
            
            Button(action: {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    openURL(url)
                }
            }) {
                HStack {
                    Image(systemName: "gear")
                    Text("Open Settings")
                }
                .frame(maxWidth: .infinity)
                .padding()
                .background(Color.blue)
                .foregroundColor(.white)
                .cornerRadius(10)
            }
            
            Spacer()
        }
        .padding()
    }
}