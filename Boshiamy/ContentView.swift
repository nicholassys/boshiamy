import SwiftUI

let appVersion = "v1.7 2026-12-31"

struct ContentView: View {
    private let defaults: UserDefaults? = {
        let configured = "group.com.linlin.boshiamy"
        var candidates = [configured]
        if let alt = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] {
            candidates += alt.filter { $0.hasPrefix(configured) }
        }
        if let bundleID = Bundle.main.bundleIdentifier, let team = bundleID.split(separator: ".").last {
            candidates.append("\(configured).\(team)")
        }
        let resolved = candidates.first {
            FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) != nil
        } ?? configured
        return UserDefaults(suiteName: resolved)
    }()
    @State private var keyScale: Double = 1.0
    @State private var soundOn: Bool = true
    @State private var testText: String = ""

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("鍵盤設定")) {
                    VStack(alignment: .leading) {
                        Text("按鍵大小：\(Int(keyScale * 100))%")
                        Slider(value: $keyScale, in: 0.8...1.3, step: 0.05)
                            .onChange(of: keyScale) { newValue in
                                defaults?.set(newValue, forKey: "keyScale")
                            }
                    }
                    Toggle("按鍵音效（需開啟完整取用）", isOn: $soundOn)
                        .onChange(of: soundOn) { newValue in
                            defaults?.set(newValue, forKey: "soundOn")
                        }
                }
                Section(header: Text("試打")) {
                    TextField("切換到嘸蝦米鍵盤在這裡試打", text: $testText)
                }
                Section(header: Text("安裝步驟")) {
                    Text("1. 設定 → 一般 → 鍵盤 → 鍵盤 → 新增鍵盤 → 嘸蝦米")
                    Text("2. 點「嘸蝦米」→ 開啟「允許完整取用」（按鍵音效與聯想字學習需要）")
                    Text("3. 打字時長按地球圖示或點地球圖示切換鍵盤")
                }
                Section {
                    Text("版本 \(appVersion)")
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("嘸蝦米")
            .onAppear {
                if let d = defaults {
                    let s = d.double(forKey: "keyScale")
                    keyScale = s == 0 ? 1.0 : s
                    soundOn = d.object(forKey: "soundOn") as? Bool ?? true
                }
            }
        }
    }
}
