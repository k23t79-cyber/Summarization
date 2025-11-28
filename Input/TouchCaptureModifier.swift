//
//  TouchCaptureModifier.swift
//  UsersData
//
//  Created by Ri on 30/10/25.
//


// TouchCaptureModifier.swift
// Captures both touch and zoom gestures
import SwiftUI

struct TouchCaptureModifier: ViewModifier {
    @StateObject private var touchTracker = TouchTracker.shared
    @State private var currentZoomScale: CGFloat = 1.0
    
    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle()) // Makes entire view tappable
            .simultaneousGesture(
                // Capture all touches (taps, drags, swipes)
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        touchTracker.recordTouch(at: value.location)
                    }
            )
            .simultaneousGesture(
                // Capture pinch zoom gestures
                MagnificationGesture()
                    .onChanged { scale in
                        touchTracker.recordMagnification(scale: scale)
                        currentZoomScale = scale
                    }
                    .onEnded { finalScale in
                        touchTracker.endMagnification()
                        currentZoomScale = 1.0
                    }
            )
    }
}

