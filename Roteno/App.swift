import UIKit
import CoreText
import UniformTypeIdentifiers

/// 字体注册：把包内的 Roboto Condensed 注册到进程（数字/英文窄体字形）
enum Fonts {
    static var registered = false
    static func registerAll() {
        if registered { return }
        registered = true
        for name in ["RobotoCondensed-Bold", "RobotoCondensed-Regular"] {
            let url = Bundle.main.url(forResource: name, withExtension: "ttf", subdirectory: "fonts")
                ?? Bundle.main.url(forResource: name, withExtension: "ttf")
            if let url = url {
                _ = CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
    }
}

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        Fonts.registerAll()
        return true
    }

    func application(_ application: UIApplication,
                     configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        return UISceneConfiguration(name: "Default Configuration", sessionRole: connectingSceneSession.role)
    }

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        return .landscape
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let ws = scene as? UIWindowScene else { return }
        let w = UIWindow(windowScene: ws)
        w.rootViewController = RootViewController()
        w.makeKeyAndVisible()
        window = w
    }

    func sceneWillResignActive(_ scene: UIScene) {
        (window?.rootViewController as? RootViewController)?.appWillResignActive()
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        (window?.rootViewController as? RootViewController)?.appDidBecomeActive()
    }
}

/// 应用入口控制器：选曲 ↔ 游玩 两个界面的容器（对应 Android MainActivity）
final class RootViewController: UIViewController, SongSelectHost, GameplayListener, UIDocumentPickerDelegate {

    private let settings = Settings()
    private let records = Records()
    private let library = SongLibrary()

    private var selectView: SongSelectView!
    private var gameplayView: GameplayView?

    private var toastLabel: UILabel?
    private var toastHideWork: DispatchWorkItem?

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .landscape }
    override var preferredInterfaceOrientationForPresentation: UIInterfaceOrientation { .landscapeRight }

    override func viewDidLoad() {
        super.viewDidLoad()
        Fonts.registerAll()
        view.backgroundColor = uiColor(Ui.BG0)
        Sfx.initSfx()
        Sfx.setEnabled(settings.sfxEnabled())

        selectView = SongSelectView(host: self, library: library, records: records, settings: settings)
        selectView.frame = view.bounds
        selectView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(selectView)
    }

    // MARK: - Host

    func startGame(_ song: SongEntry, _ diff: Int, _ practiceCfg: PracticeConfig?) {
        guard let chart = song.loadChart(diff), !chart.notes.isEmpty else {
            showToast("谱面加载失败")
            return
        }
        selectView.stopPreview()
        gameplayView?.removeFromSuperview()
        gameplayView = nil
        let gv = GameplayView(frame: view.bounds, song: song, diff: diff, chart: chart,
                              settings: settings, records: records, listener: self, practiceCfg: practiceCfg)
        gv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        gv.alpha = 0
        gameplayView = gv
        view.addSubview(gv)
        UIView.animate(withDuration: 0.32) { gv.alpha = 1 }
    }

    func requestChartFile() {
        var types: [UTType] = []
        if let rot = UTType(filenameExtension: "rot") { types.append(rot) }
        types.append(contentsOf: [.json, .plainText, .data, .item])
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        picker.delegate = self
        picker.allowsMultipleSelection = false
        present(picker, animated: true)
    }

    func onExitToSelect(_ song: SongEntry, _ diff: Int) {
        let gv = gameplayView
        gameplayView = nil
        selectView.reload()
        if let gv = gv {
            UIView.animate(withDuration: 0.2, animations: {
                gv.alpha = 0
            }, completion: { _ in
                gv.removeFromSuperview()
                UIApplication.shared.isIdleTimerDisabled = false
            })
        } else {
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    // MARK: - 文件选择

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let name = url.lastPathComponent
        var size: Int64 = 0
        var json: String? = nil
        if let data = try? Data(contentsOf: url) {
            size = Int64(data.count)
            json = String(data: data, encoding: .utf8)
        }
        selectView.onFilePicked(name, size, json)
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        // 保持导入面板现状
    }

    // MARK: - 生命周期

    func appWillResignActive() {
        gameplayView?.onHostPause()
        selectView.stopPreview()
    }

    func appDidBecomeActive() {
        gameplayView?.onHostResume()
    }

    // MARK: - Toast

    func showToast(_ msg: String) {
        toastHideWork?.cancel()
        toastLabel?.removeFromSuperview()
        let lbl = UILabel()
        lbl.text = msg
        lbl.font = Ui.tf(Ui.dp(13), medium: true)
        lbl.textColor = uiColor(Ui.TEXT)
        lbl.backgroundColor = uiColor(0xFF2A2A2E, alpha: 0.95)
        lbl.textAlignment = .center
        lbl.numberOfLines = 1
        lbl.layer.cornerRadius = Ui.dp(17)
        lbl.layer.masksToBounds = true
        let tw = Ui.textWidth(msg, font: lbl.font ?? Ui.tf(Ui.dp(13)))
        let w = tw + Ui.dp(36), h = Ui.dp(34)
        lbl.frame = CGRect(x: (view.bounds.width - w) / 2, y: view.bounds.height - Ui.dp(120), width: w, height: h)
        lbl.autoresizingMask = [.flexibleLeftMargin, .flexibleRightMargin, .flexibleTopMargin]
        lbl.alpha = 0
        view.addSubview(lbl)
        toastLabel = lbl
        UIView.animate(withDuration: 0.15) { lbl.alpha = 1 }
        let work = DispatchWorkItem { [weak self, weak lbl] in
            UIView.animate(withDuration: 0.25, animations: { lbl?.alpha = 0 }, completion: { _ in lbl?.removeFromSuperview() })
            if self?.toastLabel === lbl { self?.toastLabel = nil }
        }
        toastHideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: work)
    }
}
