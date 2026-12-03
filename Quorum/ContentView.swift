import SwiftUI

struct ContentView: View {
    @EnvironmentObject var store: ChatStore
    @State private var input: String = ""
    @FocusState private var focused: Bool

    var body: some View {
        ZStack {
            background
            VStack(spacing: 0) {
                header
                modeBar
                chatList
                composer
            }
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .sheet(isPresented: $store.showSettings) {
            SettingsView().environmentObject(store)
        }
    }

    private var background: some View {
        ZStack {
            Color(hex: "#08080F")
            RadialGradient(colors: [Color(hex: "#1B1030").opacity(0.9), .clear],
                           center: .topLeading, startRadius: 10, endRadius: 420)
            RadialGradient(colors: [Color(hex: "#0D1C33").opacity(0.9), .clear],
                           center: .topTrailing, startRadius: 10, endRadius: 380)
        }
        .ignoresSafeArea()
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Quorum").font(.system(size: 20, weight: .semibold))
                HStack(spacing: 4) {
                    Circle().fill(store.connected ? Color.green : Color.orange).frame(width: 6, height: 6)
                    Text("多 Agent 群聊 · 云端 \(store.agents.count) 个")
                        .font(.system(size: 11)).foregroundColor(.gray)
                }
            }
            Spacer()
            Text(store.status)
                .font(.system(size: 11))
                .foregroundColor(.gray)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Capsule().fill(Color.white.opacity(0.06)))
            Button {
                store.showSettings = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 15))
                    .foregroundColor(.gray)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(Color.white.opacity(0.06)))
            }
            .padding(.leading, 6)
        }
        .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 6)
    }

    private var modeBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                pill("执行", active: store.mode == "chair") { store.mode = "chair" }
                pill("自动", active: store.mode == "auto") { store.mode = "auto" }
                Rectangle().fill(Color.white.opacity(0.10)).frame(width: 1, height: 18).padding(.horizontal, 2)
                ForEach(["宽松", "温和", "中等", "严格"], id: \.self) { lv in
                    pill(lv, active: store.level == lv) { store.level = lv }
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 8)
        }
    }

    private func pill(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: active ? .semibold : .regular))
                .foregroundColor(active ? Color(hex: "#CDBAFF") : Color.gray)
                .padding(.horizontal, 13).padding(.vertical, 6)
                .background(
                    Capsule().fill(active ? Color(hex: "#8B5CF6").opacity(0.22) : Color.white.opacity(0.06))
                )
                .overlay(
                    Capsule().stroke(active ? Color(hex: "#8B5CF6").opacity(0.6) : Color.white.opacity(0.10),
                                     lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }

    private var chatList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 14) {
                    if store.messages.isEmpty {
                        emptyHint
                    }
                    ForEach(store.messages) { msg in
                        if msg.divider {
                            Text("— \(msg.text) —")
                                .font(.system(size: 11)).foregroundColor(.gray)
                                .padding(.vertical, 4)
                        } else {
                            MessageRow(msg: msg).id(msg.id)
                        }
                    }
                    Color.clear.frame(height: 1).id("BOTTOM")
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
            }
            .onChange(of: store.messages.count) { _ in
                withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo("BOTTOM", anchor: .bottom) }
            }
            .onChange(of: store.messages.last?.text) { _ in
                proxy.scrollTo("BOTTOM", anchor: .bottom)
            }
        }
    }

    private var emptyHint: some View {
        VStack(spacing: 12) {
            Text("开始你的第一条对话").font(.system(size: 13)).foregroundColor(.gray)
            Text("＋ 邀请成员：在下方切换参与的 Agent")
                .font(.system(size: 12)).foregroundColor(Color.gray.opacity(0.7))
        }
        .padding(.top, 90)
    }

    private var composer: some View {
        VStack(spacing: 8) {
            HStack(alignment: .bottom, spacing: 8) {
                TextField("说点什么", text: $input, axis: .vertical)
                    .lineLimit(1...5)
                    .focused($focused)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 20)
                            .fill(Color.white.opacity(0.06))
                            .overlay(RoundedRectangle(cornerRadius: 20)
                                .stroke(Color.white.opacity(0.10), lineWidth: 1))
                    )

                Button {
                    let text = input
                    input = ""
                    Task { await store.send(text) }
                } label: {
                    Image(systemName: store.sending ? "stop.fill" : "arrow.up")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 40, height: 40)
                        .background(
                            Circle().fill(LinearGradient(colors: [Color(hex: "#A78BFA"), Color(hex: "#7C3AED")],
                                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                        )
                }
                .disabled(store.sending || input.trimmingCharacters(in: .whitespaces).isEmpty)
                .opacity(store.sending ? 0.5 : 1)
            }
            .padding(.horizontal, 12)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(store.agents) { a in
                        let on = store.selectedAgents.contains(a.id)
                        Button {
                            if on { store.selectedAgents.remove(a.id) } else { store.selectedAgents.insert(a.id) }
                        } label: {
                            Text("\(a.name)·\(a.role)")
                                .font(.system(size: 11))
                                .foregroundColor(on ? Color(hex: a.color) : .gray)
                                .padding(.horizontal, 10).padding(.vertical, 4)
                                .background(
                                    Capsule().fill(on ? Color(hex: a.color).opacity(0.15) : Color.white.opacity(0.04))
                                )
                                .overlay(
                                    Capsule().stroke(on ? Color(hex: a.color).opacity(0.5) : Color.clear, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                    if store.agents.isEmpty {
                        Text("未连接到服务器，点右上角设置地址")
                            .font(.system(size: 11)).foregroundColor(.gray)
                    }
                }
                .padding(.horizontal, 14)
            }
        }
        .padding(.top, 8).padding(.bottom, 8)
        .background(
            Color(hex: "#0A0A12").opacity(0.85)
                .overlay(Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1), alignment: .top)
        )
    }
}

struct MessageRow: View {
    let msg: ChatMessage

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            if msg.isMe { Spacer(minLength: 40) }

            if !msg.isMe {
                ZStack {
                    Circle().fill(Color(hex: msg.colorHex).opacity(0.9)).frame(width: 30, height: 30)
                    Text(String(msg.name.prefix(2)))
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(Color(hex: "#0B0B12"))
                }
            }

            VStack(alignment: msg.isMe ? .trailing : .leading, spacing: 4) {
                HStack(spacing: 6) {
                    if msg.isMe {
                        Text("我").font(.system(size: 12, weight: .semibold)).foregroundColor(.white)
                    } else {
                        Text(msg.name).font(.system(size: 13, weight: .semibold)).foregroundColor(Color(hex: msg.colorHex))
                        if !msg.role.isEmpty {
                            Text(msg.role)
                                .font(.system(size: 10)).foregroundColor(.gray)
                                .padding(.horizontal, 6).padding(.vertical, 1)
                                .background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.07)))
                        }
                    }
                }
                Text(msg.text + (msg.streaming ? " ▍" : ""))
                    .font(.system(size: 15))
                    .foregroundColor(Color(hex: "#E8E8F0"))
                    .multilineTextAlignment(.leading)
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .background(
                        RoundedRectangle(cornerRadius: 14)
                            .fill(msg.isMe ? Color(hex: "#8B5CF6").opacity(0.22) : Color.white.opacity(0.06))
                            .overlay(RoundedRectangle(cornerRadius: 14)
                                .stroke(msg.isMe ? Color(hex: "#8B5CF6").opacity(0.45) : Color.white.opacity(0.09),
                                        lineWidth: 1))
                    )
            }

            if !msg.isMe { Spacer(minLength: 30) }
        }
    }
}
