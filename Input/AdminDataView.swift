// AdminDataView.swift
import SwiftUI
import RealmSwift

struct AdminDataView: View {
    @ObservedResults(DataSnapshot.self, sortDescriptor: SortDescriptor(keyPath: "timestamp", ascending: false)) var snapshots
    
    @State private var uploadMessage = ""
    
    var uploadedCount: Int {
        snapshots.filter { $0.uploaded }.count
    }
    
    var pendingCount: Int {
        snapshots.filter { !$0.uploaded }.count
    }
    
    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                // Header Stats
                statsHeader
                
                // Snapshots List or Empty State
                if snapshots.isEmpty {
                    emptyState
                } else {
                    snapshotsList
                }
                
                // Manual Upload Button (if needed)
                if pendingCount > 0 {
                    uploadButton
                }
            }
            .navigationTitle("Data Management")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    NavigationLink(destination: DebugDataView()) {
                        Image(systemName: "bug.fill")
                            .foregroundColor(.purple)
                    }
                }
            }
        }
    }
    
    // MARK: - Stats Header
    
    private var statsHeader: some View {
        VStack(spacing: 16) {
            HStack(spacing: 16) {
                AdminStatCard(
                    title: "Total Snapshots",
                    value: "\(snapshots.count)",
                    icon: "chart.bar.fill",
                    color: .blue
                )
                AdminStatCard(
                    title: "Uploaded",
                    value: "\(uploadedCount)",
                    icon: "checkmark.circle.fill",
                    color: .green
                )
                AdminStatCard(
                    title: "Pending",
                    value: "\(pendingCount)",
                    icon: "clock.fill",
                    color: .orange
                )
            }
            .padding(.horizontal)
            
            if !uploadMessage.isEmpty {
                Text(uploadMessage)
                    .font(.caption)
                    .foregroundColor(uploadMessage.contains("✅") ? .green : .red)
                    .padding(8)
                    .background(Color.gray.opacity(0.1))
                    .cornerRadius(8)
            }
            
            // Auto-sync status
            HStack {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .foregroundColor(.green)
                Text("Auto-sync every 1 minute")
                    .font(.caption)
                    .foregroundColor(.gray)
            }
            .padding(.vertical, 8)
        }
        .padding(.vertical)
        .background(Color(UIColor.systemGroupedBackground))
    }
    
    // MARK: - Empty State
    
    private var emptyState: some View {
        VStack(spacing: 20) {
            Image(systemName: "tray")
                .font(.system(size: 60))
                .foregroundColor(.gray.opacity(0.5))
            Text("No data collected yet")
                .font(.title3)
                .foregroundColor(.gray)
            Text("Data collection starts automatically when app opens")
                .font(.caption)
                .foregroundColor(.gray.opacity(0.8))
                .multilineTextAlignment(.center)
                .padding(.horizontal)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    
    // MARK: - Snapshots List
    
    private var snapshotsList: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                // ✅ FIXED: Convert to Array first
                ForEach(Array(snapshots.prefix(100))) { snapshot in
                    SnapshotCardView(snapshot: snapshot)
                }
                
                if snapshots.count > 100 {
                    Text("Showing first 100 of \(snapshots.count) snapshots")
                        .font(.caption)
                        .foregroundColor(.gray)
                        .padding()
                }
            }
            .padding()
        }
    }
    
    // MARK: - Upload Button
    
    private var uploadButton: some View {
        VStack(spacing: 0) {
            Divider()
            
            Button(action: manualUpload) {
                HStack {
                    Image(systemName: "icloud.and.arrow.up")
                        .font(.system(size: 18))
                    
                    Text("Trigger Manual Upload")
                        .font(.system(size: 16, weight: .semibold))
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(
                    LinearGradient(
                        colors: [Color.orange, Color.orange.opacity(0.8)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .cornerRadius(12)
            }
            .padding()
            .background(Color.white)
        }
    }
    
    // MARK: - Actions
    
    private func manualUpload() {
        uploadMessage = "Manual upload triggered (next auto-sync will upload pending data)"
        
        // Trigger the auto-sync in DataCollectionService
        DataCollectionService.shared.triggerManualSync()
    }
}

// MARK: - Snapshot Card View

struct SnapshotCardView: View {
    let snapshot: DataSnapshot
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Snapshot #\(snapshot.id)")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.primary)
                    
                    Text(snapshot.timestamp.formatted())
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
                
                Spacer()
                
                Image(systemName: snapshot.uploaded ? "checkmark.circle.fill" : "clock.fill")
                    .foregroundColor(snapshot.uploaded ? .green : .orange)
                    .font(.system(size: 20))
            }
            
            Divider()
            
            VStack(alignment: .leading, spacing: 4) {
                InfoRow(label: "Location", value: snapshot.locationString.isEmpty ? "No GPS" : snapshot.locationString)
                InfoRow(label: "Touch Count", value: "\(snapshot.touchCount)")
                InfoRow(label: "Direction", value: snapshot.direction)
                InfoRow(label: "Network", value: snapshot.network)
            }
            .font(.system(size: 10))
        }
        .padding()
        .background(Color.white)
        .cornerRadius(12)
        .shadow(color: Color.black.opacity(0.05), radius: 4, x: 0, y: 2)
    }
}

// MARK: - Info Row

struct InfoRow: View {
    let label: String
    let value: String
    
    var body: some View {
        HStack {
            Text(label)
                .foregroundColor(.gray)
            Spacer()
            Text(value)
                .foregroundColor(.primary)
        }
    }
}

// MARK: - Admin Stat Card

struct AdminStatCard: View {
    let title: String
    let value: String
    let icon: String
    let color: Color
    
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 24))
                .foregroundColor(color)
            
            Text(value)
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(.primary)
            
            Text(title)
                .font(.system(size: 10))
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .background(Color.white)
        .cornerRadius(12)
        .shadow(color: color.opacity(0.2), radius: 6, x: 0, y: 2)
    }
}
