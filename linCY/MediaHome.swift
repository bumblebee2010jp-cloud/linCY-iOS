import SwiftUI
import AVFoundation

struct MediaHome: View {
    @AppStorage("mediaServerAddress") private var saved = ""
    @State private var draft = ""
    @State private var destination: URL?
    @State private var message = ""
    @State private var restored = false
    @State private var showInitialSettings = false
    var body: some View {
        ZStack {
            if let destination {
                MediaScreen(url: destination) {
                    draft = saved
                    message = ""
                    self.destination = nil
                }
                    .statusBarHidden(true)
            } else {
                NavigationStack {
                    Form {
                        Section("linCY 媒体服务") {
                            TextField("http://192.168.1.10:8080", text: $draft)
                                .keyboardType(.URL).textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            Button("打开媒体库") { connect() }
                            if !message.isEmpty { Text(message).foregroundStyle(.red) }
                        }
                        Section {
                            Text("填写电脑上的媒体服务地址（通常为 8080），服务端需保持运行。私密库通过媒体库中的 ♥ 进入。")
                        }
                    }.navigationTitle("linCY 媒体播放")
                }
            }
        }.alert("多路播放连接", isPresented: $showInitialSettings) {
            TextField("http://192.168.1.10:8080", text: $draft)
                .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("连接") { connect() }
            Button("稍后设置", role: .cancel) {}
        } message: { Text("填写媒体服务地址。此连接仅用于多路播放，可在播放页面的悬浮菜单中修改。") }
        .onAppear {
            guard !restored else { return }
            restored = true; draft = saved
            if !saved.isEmpty { connect() } else { showInitialSettings = true }
        }
    }
    private func connect() {
        let raw = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var parts = URLComponents(string: raw.contains("://") ? raw : "http://" + raw),
              ["http", "https"].contains(parts.scheme?.lowercased() ?? ""),
              parts.host?.isEmpty == false, parts.user == nil, parts.password == nil,
              parts.path.isEmpty || parts.path == "/", parts.query == nil, parts.fragment == nil
        else { message = "请输入媒体服务根地址，例如 http://192.168.1.10:8080"; return }
        parts.path = "/"
        guard let url = parts.url else { message = "地址无效"; return }
        saved = url.absoluteString; destination = url; message = ""
    }
}
