import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var store: ChatStore
    @Environment(\.dismiss) private var dismiss
    @State private var addr: String = ""
    @State private var testing = false
    @State private var result: String = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("http://192.168.1.10:8787", text: $addr)
                        .keyboardType(.URL)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                        .onAppear { addr = store.baseURL }
                } header: {
                    Text("后端地址")
                } footer: {
                    Text("填运行 server.py 那台机器的地址。同一局域网用内网 IP；外网要能访问到该端口。")
                }

                Section {
                    Button {
                        testing = true
                        result = ""
                        store.baseURL = store.normalize(addr)
                        Task {
                            await store.loadAgents()
                            result = store.connected
                                ? "连接成功，发现 \(store.agents.count) 个 Agent"
                                : "连不上，检查地址、端口和服务器是否在跑"
                            testing = false
                        }
                    } label: {
                        HStack {
                            Text(testing ? "测试中…" : "测试并保存")
                            Spacer()
                            if testing { ProgressView() }
                        }
                    }
                    .disabled(addr.trimmingCharacters(in: .whitespaces).isEmpty || testing)

                    if !result.isEmpty {
                        Text(result)
                            .font(.system(size: 13))
                            .foregroundColor(store.connected ? .green : .orange)
                    }
                }

                Section("服务端怎么起") {
                    Text("""
                    python3 server.py

                    # 指定端口
                    PORT=8787 python3 server.py

                    需要先改 config.json 里各成员的
                    base_url / model / api_key_env，
                    并把 mock 改成 false。
                    """)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(.gray)
                }

                Section {
                    Text("模型调用由手机发到你的服务器，服务器再转发给各家 API。API Key 只存在服务器上，不进 App。")
                        .font(.system(size: 12))
                        .foregroundColor(.gray)
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        store.baseURL = store.normalize(addr)
                        Task { await store.loadAgents() }
                        dismiss()
                    }
                }
            }
        }
    }
}
