//
//  Message.swift
//  UsersData
//
//  Created by Ri on 28/10/25.
//


import Foundation

struct Message: Identifiable {
    let id = UUID()
    let text: String
    let isUser: Bool
    let timestamp: Date
}
