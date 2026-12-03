import Foundation
import SwiftUI

@MainActor
final class ChatStore: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var agents: [AgentInfo] = []
    @Published var selectedAgents: Set<String> = []
    @Published var sending = false
    @Published var status = "就绪"
    @Published var mode = "chair"
    @Published var level = "宽松"
    @Published var showSettings = false
    @Published var connected = false

    @Published var baseURL: String = UserDefaults.standard.string(forKey: "baseURL") ?? "" {
        didSet { UserDefaults.standard.set(baseURL, forKey: "baseURL") }
    }

    private var lastRound = 0

    func bootstrap() {
        if baseURL.trimmingCharacters(in: .whitespaces).isEmpty { showSettings = true }
        Task { await loadAgents() }
    }

    func loadAgents() async {
        let trimmed = normalize(baseURL)
        guard !trimmed.isEmpty, let url = URL(string: trimmed + "/api/agents") else {
            connected = false
            return
        }
        do {
            var req = URLRequest(url: url)
            req.timeoutInterval = 8
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let list = try JSONDecoder().decode([AgentInfo].self, from: data)
            agents = list
            if selectedAgents.isEmpty { selectedAgents = Set(list.map { $0.id }) }
            connected = true
            status = "就绪"
        } catch {
            connected = false
            status = "未连接"
        }
    }

    func normalize(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasSuffix("/") { t.removeLast() }
        if !t.lowercased().hasPrefix("http") { t = "http://" + t }
        return t
    }

    func send(_ text: String) async {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty, !sending else { return }
        let base = normalize(baseURL)
        guard let url = URL(string: base + "/api/chat") else { status = "地址无效"; return }

        sending = true
        status = "对话中"
        messages.append(ChatMessage(agentId: nil, name: "我", role: "", colorHex: "#A78BFA", text: body))

        let picked = selectedAgents.isEmpty ? agents.map { $0.id } : Array(selectedAgents)
        let payload: [String: Any] = ["text": body, "mode": mode, "level": level, "agents": picked]

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        req.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        req.timeoutInterval = 600

        do {
            let (bytes, resp) = try await URLSession.shared.bytes(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard code == 200 else {
                messages.append(ChatMessage(agentId: "sys", name: "系统", role: "错误",
                                            colorHex: "#EF4444", text: "服务器返回 HTTP \(code)"))
                finish()
                return
            }
            var event = "message"
            for try await line in bytes.lines {
                if line.hasPrefix("event:") {
                    event = line.dropFirst(6).trimmingCharacters(in: .whitespaces)
                } else if line.hasPrefix("data:") {
                    let json = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                    apply(event: event, json: json)
                }
            }
        } catch {
            messages.append(ChatMessage(agentId: "sys", name: "系统", role: "错误",
                                        colorHex: "#EF4444", text: "连接失败：\(error.localizedDescription)"))
        }
        finish()
    }

    private func finish() {
        for i in messages.indices where messages[i].streaming { messages[i].streaming = false }
        sending = false
        status = connected ? "就绪" : "未连接"
        lastRound = 0
    }

    private func apply(event: String, json: String) {
        guard let data = json.data(using: .utf8),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return }

        switch event {
        case "agent_start":
            let id = obj["id"] as? String ?? ""
            let name = obj["name"] as? String ?? id
            let role = obj["role"] as? String ?? ""
            let color = agents.first(where: { $0.id == id })?.color ?? "#888888"
            messages.append(ChatMessage(agentId: id, name: name, role: role,
                                        colorHex: color, text: "", streaming: true))

        case "delta":
            guard let t = obj["t"] as? String, let i = lastStreamingIndex() else { return }
            messages[i].text += t

        case "agent_end":
            if let i = lastStreamingIndex() { messages[i].streaming = false }

        case "round":
            let r = obj["round"] as? Int ?? 0
            if r > 1 && r != lastRound {
                lastRound = r
                messages.append(ChatMessage(agentId: "div", name: "", role: "",
                                            colorHex: "#888888", text: "第 \(r) 轮", divider: true))
            }

        case "done":
            finish()

        default:
            break
        }
    }

    private func lastStreamingIndex() -> Int? {
        messages.lastIndex(where: { $0.streaming })
    }
}
