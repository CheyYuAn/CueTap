import Foundation

/// Everything the menu and its hints say. A command-line tool has no bundle to keep string tables
/// in, so the translations are here. The command line itself stays English: agents and scripts read it.
enum MenuText: CaseIterable {
    case settings, back, demo, configuration
    case allowInputMonitoring, allowAccessibility, addEnglishInput, restart
    case pressToStart, stopDemo, nextSegment, click
    case openFolder, noConfigurations, stopToSwitch, cannotRead, cannotSelect, cannotSetLogin
    case keyboardFailure, inputSourceFailure
    case arrowHints, launchAtLogin, version, developer, on, off, quit
    case hintSetup, hintStart
    case running, runningSegment, step, currentStep, selected, expand, collapse

    enum Language: CaseIterable { case english, simplified, traditional }

    /// The first of the user's languages that CueTap speaks.
    static func language(for preferred: [String]) -> Language {
        for name in preferred.map({ $0.lowercased() }) {
            if name.hasPrefix("en") { return .english }
            guard name.hasPrefix("zh") || name.hasPrefix("yue") else { continue }
            if name.contains("hans") { return .simplified }
            return ["hant", "-tw", "-hk", "-mo"].contains(where: name.contains) ? .traditional : .simplified
        }
        return .english
    }

    static var current = language(for: Locale.preferredLanguages)

    var text: String { text(in: Self.current) }

    /// The same with its %@ filled in, in order.
    func text(_ values: String...) -> String {
        values.reduce(text) { text, value in
            guard let place = text.range(of: "%@") else { return text }
            return text.replacingCharacters(in: place, with: value)
        }
    }

    func text(in language: Language) -> String {
        let (english, simplified, traditional) = translations
        switch language {
        case .english: return english
        case .simplified: return simplified
        case .traditional: return traditional
        }
    }

    private var translations: (String, String, String) {
        switch self {
        case .settings: return ("Settings", "设置", "設定")
        case .back: return ("Back", "返回", "返回")
        case .demo: return ("Demo", "演示", "演示")
        case .configuration: return ("Configuration", "配置", "設定檔")
        case .allowInputMonitoring: return ("Allow Input Monitoring", "允许输入监控", "允許輸入監控")
        case .allowAccessibility: return ("Allow Accessibility", "允许无障碍", "允許輔助使用")
        case .addEnglishInput: return ("Add ABC Input Source", "添加 ABC 输入法", "加入 ABC 輸入方式")
        case .restart: return ("Restart CueTap", "重新启动 CueTap", "重新啟動 CueTap")
        case .pressToStart: return ("Press to Start", "按快捷键开始", "按快速鍵開始")
        case .stopDemo: return ("Stop Demo", "停止演示", "停止演示")
        case .nextSegment: return ("Next Segment", "继续下一段", "繼續下一段")
        case .click: return ("Click", "点按", "點按")
        case .openFolder: return ("Open Folder", "打开配置文件夹", "打開設定檔資料夾")
        case .noConfigurations: return ("No configurations", "没有配置", "沒有設定檔")
        case .stopToSwitch: return ("Stop the demo to switch", "停止演示后才能切换", "停止演示後才能切換")
        case .cannotRead: return ("Cannot read the configurations", "无法读取配置", "無法讀取設定檔")
        case .cannotSelect: return ("Cannot use this configuration", "无法使用这份配置", "無法使用這份設定檔")
        case .cannotSetLogin: return ("Cannot change Launch at Login", "无法更改开机自动启动", "無法更改開機自動啟動")
        case .keyboardFailure: return ("Keyboard access was interrupted. Restart CueTap.", "键盘监听已中断，请重新启动", "鍵盤監聽已中斷，請重新啟動")
        case .inputSourceFailure: return ("The input source did not switch. Restart CueTap.", "输入法切换失败，请重新启动", "輸入方式切換失敗，請重新啟動")
        case .arrowHints: return ("Arrow Hints", "箭头提示", "箭頭提示")
        case .launchAtLogin: return ("Launch at Login", "开机自动启动", "開機自動啟動")
        case .version: return ("Version", "版本", "版本")
        case .developer: return ("Developer", "开发者", "開發者")
        case .on: return ("On", "开", "開")
        case .off: return ("Off", "关", "關")
        case .quit: return ("Quit CueTap", "退出 CueTap", "結束 CueTap")
        case .hintSetup: return ("Complete the setup in order", "请按顺序完成初始化", "請按順序完成初始化")
        case .hintStart: return ("Place the cursor in your editor, then press the shortcut", "将光标放在编辑器中，再按快捷键开始", "將游標放在編輯器中，再按快速鍵開始")
        case .running: return ("Demo running", "正在演示", "正在演示")
        case .runningSegment: return ("Demo running, segment %@ of %@", "正在演示，第 %@ 段，共 %@ 段", "正在演示，第 %@ 段，共 %@ 段")
        case .step: return ("Step %@, %@", "第 %@ 步，%@", "第 %@ 步，%@")
        case .currentStep: return ("Step %@, %@, current step", "第 %@ 步，%@，当前步骤", "第 %@ 步，%@，目前步驟")
        case .selected: return ("%@, selected", "%@，已选中", "%@，已選取")
        case .expand: return ("Show configurations", "展开配置列表", "展開設定檔列表")
        case .collapse: return ("Hide configurations", "收起配置列表", "收合設定檔列表")
        }
    }
}
