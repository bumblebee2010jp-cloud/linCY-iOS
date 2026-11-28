import SwiftUI

struct MirrorHome: View {
    @State private var showing = false
    @State private var entered = false
    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                Image(systemName: "iphone.and.arrow.forward").font(.largeTitle)
                Text("手机投屏") .font(.title2)
                Text("进入后使用悬浮菜单设置服务器地址、切换方向和控制按键。")
                    .multilineTextAlignment(.center)
                Button("进入手机投屏") { showing = true }.buttonStyle(.borderedProminent)
            }.padding().navigationTitle("手机投屏")
        }
        .onAppear { if !entered { entered = true; showing = true } }
        .fullScreenCover(isPresented: $showing) {
            MirrorScreen(onExit: { showing = false }).ignoresSafeArea().statusBarHidden(true)
        }
    }
}

private struct MirrorScreen: UIViewControllerRepresentable {
    let onExit: () -> Void
    func makeUIViewController(context: Context) -> MirrorViewController {
        let controller = MirrorViewController()
        controller.onExit = onExit
        return controller
    }
    func updateUIViewController(_ controller: MirrorViewController, context: Context) {}
}
