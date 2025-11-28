// DebugDataView.swift - FIXED TYPE-CHECK ERROR
import SwiftUI
import RealmSwift

struct DebugDataView: View {
    @ObservedResults(DataSnapshot.self) var snapshots
    @State private var expandedId: Int? = nil
    
    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                // Stats Header
                statsHeader
                
                Divider()
                
                // Snapshots List
                snapshotsList
            }
            .navigationTitle("Debug Data")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
    
    // MARK: - Stats Header
    
    private var statsHeader: some View {
        VStack(spacing: 12) {
            HStack(spacing: 20) {
                StatBox(
                    title: "Total",
                    value: "\(snapshots.count)",
                    color: .blue
                )
                
                StatBox(
                    title: "Uploaded",
                    value: "\(snapshots.filter { $0.uploaded }.count)",
                    color: .green
                )
                
                StatBox(
                    title: "Pending",
                    value: "\(snapshots.filter { !$0.uploaded }.count)",
                    color: .orange
                )
            }
            .padding(.horizontal)
            .padding(.top, 12)
            
            if snapshots.isEmpty {
                emptyState
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
    }
    
    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "tray")
                .font(.system(size: 48))
                .foregroundColor(.gray)
            
            Text("No snapshots yet")
                .font(.headline)
                .foregroundColor(.secondary)
            
            Text("Start data collection to see snapshots")
                .font(.subheadline)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }
    
    // MARK: - Snapshots List (✅ FIXED)
    
    private var snapshotsList: some View {
        // ✅ Materialize the array OUTSIDE the List to help type inference
        let reversedArray = Array(snapshots).reversed()
        
        // ✅ Return List separately
        return List {
            ForEach(Array(reversedArray), id: \.id) { snapshot in
                SnapshotRow(
                    snapshot: snapshot,
                    isExpanded: expandedId == snapshot.id,
                    onTap: {
                        withAnimation {
                            expandedId = (expandedId == snapshot.id) ? nil : snapshot.id
                        }
                    }
                )
            }
        }
        .listStyle(.plain)
    }
}

// MARK: - Stat Box

struct StatBox: View {
    let title: String
    let value: String
    let color: Color
    
    var body: some View {
        VStack(spacing: 8) {
            Text(value)
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .foregroundColor(color)
            
            Text(title)
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(Color(.systemBackground))
        .cornerRadius(12)
        .shadow(color: Color.black.opacity(0.05), radius: 4, x: 0, y: 2)
    }
}

// MARK: - Snapshot Row

struct SnapshotRow: View {
    let snapshot: DataSnapshot
    let isExpanded: Bool
    let onTap: () -> Void
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Snapshot #\(snapshot.id)")
                        .font(.headline)
                    
                    Text(snapshot.timestamp.formatted())
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                
                Spacer()
                
                // Status Badge
                statusBadge
                
                // Expand Icon
                Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            
            // Expanded Details
            if isExpanded {
                detailsView
                    .transition(.opacity)
            }
        }
        .padding()
        .background(Color(.systemBackground))
        .cornerRadius(8)
        .onTapGesture {
            onTap()
        }
    }
    
    private var statusBadge: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(snapshot.uploaded ? Color.green : Color.orange)
                .frame(width: 8, height: 8)
            
            Text(snapshot.uploaded ? "Uploaded" : "Pending")
                .font(.caption2)
                .foregroundColor(snapshot.uploaded ? .green : .orange)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            (snapshot.uploaded ? Color.green : Color.orange)
                .opacity(0.1)
        )
        .cornerRadius(8)
    }
    
    private var detailsView: some View {
        VStack(alignment: .leading, spacing: 12) {
            Divider()
            
            // Activity
            DetailRow(label: "Activity", value: snapshot.activity)
            DetailRow(label: "Confidence", value: "\(snapshot.activityConfidence)%")
            
            // Location
            if snapshot.latitude != 0 && snapshot.longitude != 0 {
                DetailRow(
                    label: "Location",
                    value: String(format: "%.6f, %.6f (±%dm)",
                                snapshot.latitude,
                                snapshot.longitude,
                                Int(snapshot.accuracy))
                )
            } else {
                DetailRow(label: "Location", value: "No GPS")
            }
            
            // Motion
            DetailRow(
                label: "Acceleration",
                value: String(format: "X:%.2f Y:%.2f Z:%.2f",
                            snapshot.accelX,
                            snapshot.accelY,
                            snapshot.accelZ)
            )
            DetailRow(label: "Magnitude", value: String(format: "%.2f", snapshot.magnitude))
            
            // Touch
            if snapshot.touchCount > 0 {
                DetailRow(label: "Touches", value: "\(snapshot.touchCount)")
                DetailRow(label: "Direction", value: snapshot.direction)
            }
            
            // Network
            DetailRow(label: "Network", value: snapshot.network)
            
            // Device
            DetailRow(label: "Device", value: snapshot.deviceModel)
            DetailRow(label: "User", value: snapshot.userName)
        }
        .padding(.top, 4)
    }
}

// MARK: - Detail Row

struct DetailRow: View {
    let label: String
    let value: String
    
    var body: some View {
        HStack(alignment: .top) {
            Text(label)
                .font(.caption)
                .foregroundColor(.secondary)
                .frame(width: 100, alignment: .leading)
            
            Text(value)
                .font(.caption)
                .foregroundColor(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Preview

struct DebugDataView_Previews: PreviewProvider {
    static var previews: some View {
        DebugDataView()
    }
}
