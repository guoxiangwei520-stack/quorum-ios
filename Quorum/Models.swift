import Foundation
import SwiftUI

struct AgentInfo: Identifiable, Decodable, Equatable {
    let id: String
    let name: String
    let role: String
    let color: String
}

struct ChatMessage: Identifiable, Equatable {
    let id = UUID()
    var agentId: String? = nil
    var name: String
    var role: String
    var colorHex: String
    var text: String
    var streaming: Bool = false
    var divider: Bool = false

    var isMe: Bool { agentId == nil }
}

extension Color {
    init(hex: String) {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")).uppercased()
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        let r, g, b: Double
        if s.count == 6 {
            r = Double((v & 0xFF0000) >> 16) / 255
            g = Double((v & 0x00FF00) >> 8) / 255
            b = Double(v & 0x0000FF) / 255
        } else {
            r = 0.6; g = 0.6; b = 0.7
        }
        self.init(red: r, green: g, blue: b)
    }
}
