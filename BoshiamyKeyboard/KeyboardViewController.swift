import UIKit
import AudioToolbox

final class KeyboardViewController: UIInputViewController, UIInputViewAudioFeedback {

    var enableInputClicksWhenVisible: Bool { true }

    private enum Mode { case chinese, english, numbers }
    private var mode: Mode = .chinese
    private var capsOn = false
    private var altPage = false
    private var composing = ""
    private var lastCommitted: String?
    private var homophoneItems: [String]?
    private var homophoneReplacing = false
    private var hasMarkedText = false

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
    private var keyScale: CGFloat { 1.25 }
    private var soundOn: Bool {
        defaults?.object(forKey: "soundOn") as? Bool ?? true
    }

    private let candidateScroll = UIScrollView()
    private let candidateStack = UIStackView()
    private let composingLabel = UILabel()
    private let keysStack = UIStackView()
    private var heightConstraint: NSLayoutConstraint?

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        _ = BoshiamyTable.shared
        buildLayout()
        rebuildKeys()
        updateCandidates()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        rebuildKeys()
        updateCandidates()
    }

    // MARK: - Layout

    private func buildLayout() {
        view.backgroundColor = UIColor(red: 0.11, green: 0.15, blue: 0.20, alpha: 1)

        composingLabel.font = UIFont.systemFont(ofSize: 15)
        composingLabel.textColor = UIColor(white: 0.75, alpha: 1)
        composingLabel.textAlignment = .center
        composingLabel.translatesAutoresizingMaskIntoConstraints = false
        composingLabel.widthAnchor.constraint(equalToConstant: 36).isActive = true

        candidateStack.axis = .horizontal
        candidateStack.spacing = 2
        candidateStack.alignment = .fill
        candidateStack.translatesAutoresizingMaskIntoConstraints = false
        candidateScroll.showsHorizontalScrollIndicator = false
        candidateScroll.translatesAutoresizingMaskIntoConstraints = false
        candidateScroll.addSubview(candidateStack)

        let topBar = UIStackView(arrangedSubviews: [composingLabel, candidateScroll])
        topBar.axis = .horizontal
        topBar.spacing = 4
        topBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(topBar)

        keysStack.axis = .vertical
        keysStack.spacing = 2
        keysStack.distribution = .fillEqually
        keysStack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(keysStack)

        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: view.topAnchor, constant: 4),
            topBar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 4),
            topBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -4),
            topBar.heightAnchor.constraint(equalToConstant: 40),
            candidateStack.topAnchor.constraint(equalTo: candidateScroll.topAnchor),
            candidateStack.bottomAnchor.constraint(equalTo: candidateScroll.bottomAnchor),
            candidateStack.leadingAnchor.constraint(equalTo: candidateScroll.leadingAnchor),
            candidateStack.trailingAnchor.constraint(equalTo: candidateScroll.trailingAnchor),
            candidateStack.heightAnchor.constraint(equalTo: candidateScroll.heightAnchor),
            keysStack.topAnchor.constraint(equalTo: topBar.bottomAnchor, constant: 4),
            keysStack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 4),
            keysStack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -4),
            keysStack.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -6)
        ])
        updateHeight()
    }

    private func updateHeight() {
        let rowHeight: CGFloat = 48 * keyScale
        let total = 40 + 4 + rowHeight * 4 + 2 * 3 + 8
        if let existing = heightConstraint {
            existing.constant = total
        } else {
            let c = view.heightAnchor.constraint(equalToConstant: total)
            c.priority = .defaultHigh
            c.isActive = true
            heightConstraint = c
        }
    }

    // MARK: - Keys

    private func makeKey(_ title: String, fontSize: CGFloat = 20, special: Bool = false) -> UIButton {
        let button = UIButton(type: .custom)
        button.setTitle(title, for: .normal)
        button.titleLabel?.font = UIFont.systemFont(ofSize: fontSize * keyScale)
        button.setTitleColor(.white, for: .normal)
        button.backgroundColor = .clear
        button.layer.cornerRadius = 6
        button.layer.contentsScale = UIScreen.main.scale
        button.titleLabel?.layer.contentsScale = UIScreen.main.scale
        return button
    }

    private func row(_ keys: [UIButton], weights: [CGFloat]? = nil) -> UIStackView {
        let stack = UIStackView(arrangedSubviews: keys)
        stack.axis = .horizontal
        stack.spacing = 5
        stack.distribution = .fill
        if let weights = weights, weights.count == keys.count, let first = keys.first {
            for (i, key) in keys.enumerated() where i > 0 {
                key.widthAnchor.constraint(equalTo: first.widthAnchor, multiplier: weights[i] / weights[0]).isActive = true
            }
        } else if let first = keys.first {
            for key in keys.dropFirst() {
                key.widthAnchor.constraint(equalTo: first.widthAnchor).isActive = true
            }
        }
        return stack
    }

    private func letterKey(_ letter: String) -> UIButton {
        let title = (mode == .chinese || capsOn) ? letter.uppercased() : letter
        let button = makeKey(title)
        let topRow = Array("qwertyuiop")
        if let idx = topRow.firstIndex(of: Character(letter)) {
            let hint = UILabel()
            hint.text = "\((idx + 1) % 10)"
            hint.font = UIFont.systemFont(ofSize: 9)
            hint.textColor = UIColor(white: 0.65, alpha: 1)
            hint.translatesAutoresizingMaskIntoConstraints = false
            button.addSubview(hint)
            NSLayoutConstraint.activate([
                hint.topAnchor.constraint(equalTo: button.topAnchor, constant: 1),
                hint.centerXAnchor.constraint(equalTo: button.centerXAnchor)
            ])
        }
        button.addTarget(self, action: #selector(letterTapped(_:)), for: .touchUpInside)
        button.accessibilityIdentifier = letter
        return button
    }

    private func offsetRow(_ letters: String) -> UIStackView {
        let left = UIView()
        let right = UIView()
        var keys: [UIView] = [left]
        keys += letters.map { letterKey(String($0)) }
        keys.append(right)
        let stack = UIStackView(arrangedSubviews: keys)
        stack.axis = .horizontal
        stack.spacing = 5
        stack.distribution = .fill
        if let firstLetter = keys.dropFirst().first {
            left.widthAnchor.constraint(equalTo: firstLetter.widthAnchor, multiplier: 0.4).isActive = true
            right.widthAnchor.constraint(equalTo: firstLetter.widthAnchor, multiplier: 0.4).isActive = true
            for key in keys.dropFirst(2).dropLast() {
                key.widthAnchor.constraint(equalTo: firstLetter.widthAnchor).isActive = true
            }
        }
        return stack
    }

    private func rebuildKeys() {
        updateHeight()
        for sub in keysStack.arrangedSubviews {
            keysStack.removeArrangedSubview(sub)
            sub.removeFromSuperview()
        }

        switch mode {
        case .chinese:
            keysStack.addArrangedSubview(row("qwertyuiop".map { letterKey(String($0)) }))
            keysStack.addArrangedSubview(offsetRow("asdfghjkl"))
            let tongyin = makeKey("同音", fontSize: 15)
            tongyin.addTarget(self, action: #selector(tongyinTapped), for: .touchUpInside)
            var third: [UIButton] = [tongyin]
            third += "zxcvbnm".map { letterKey(String($0)) }
            third.append(backspaceKey())
            keysStack.addArrangedSubview(row(third, weights: [1.4] + Array(repeating: 1.0, count: 7) + [1.4]))
        case .english:
            keysStack.addArrangedSubview(row("qwertyuiop".map { letterKey(String($0)) }))
            keysStack.addArrangedSubview(offsetRow("asdfghjkl"))
            let shift = makeKey(capsOn ? "⬆︎" : "⇧", special: capsOn)
            shift.addTarget(self, action: #selector(shiftTapped), for: .touchUpInside)
            var third: [UIButton] = [shift]
            third += "zxcvbnm".map { letterKey(String($0)) }
            third.append(backspaceKey())
            keysStack.addArrangedSubview(row(third, weights: [1.4] + Array(repeating: 1.0, count: 7) + [1.4]))
        case .numbers:
            if altPage {
                keysStack.addArrangedSubview(row(["~", "`", "|", "•", "√", "π", "÷", "×", "{", "}"].map { symbolKey($0) }))
                keysStack.addArrangedSubview(row(["£", "¢", "€", "°", "^", "_", "=", "[", "]", ","].map { symbolKey($0) }))
                var third: [UIButton] = [altKey()]
                third += ["™", "®", "©", "¶", "\\", "<", ">"].map { symbolKey($0) }
                third.append(backspaceKey())
                keysStack.addArrangedSubview(row(third, weights: [1.4] + Array(repeating: 1.0, count: 7) + [1.4]))
            } else {
                keysStack.addArrangedSubview(row("1234567890".map { symbolKey(String($0)) }))
                keysStack.addArrangedSubview(row(["@", "#", "$", "%", "&", "*", "-", "+", "(", ")"].map { symbolKey($0) }))
                var third: [UIButton] = [altKey()]
                third += ["!", "\"", "'", ":", ";", "/", "?"].map { symbolKey($0) }
                third.append(backspaceKey())
                keysStack.addArrangedSubview(row(third, weights: [1.4] + Array(repeating: 1.0, count: 7) + [1.4]))
            }
        }

        // Bottom row (Android order: En ?123 , space . enter)
        var bottom: [UIButton] = []
        var weights: [CGFloat] = []
        if needsInputModeSwitchKey {
            let globe = makeKey("🌐", fontSize: 15, special: true)
            globe.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
            bottom.append(globe); weights.append(0.9)
        }
        let langKey = makeKey(mode == .chinese ? "En" : "中", fontSize: 15, special: true)
        langKey.addTarget(self, action: #selector(languageTapped), for: .touchUpInside)
        bottom.append(langKey); weights.append(0.8)

        let modeKey = makeKey(mode == .numbers ? "ABC" : "?123", fontSize: 14, special: true)
        modeKey.addTarget(self, action: #selector(numbersTapped), for: .touchUpInside)
        bottom.append(modeKey); weights.append(0.9)

        let space = makeKey(mode == .chinese ? "嘸蝦米" : "English", fontSize: 14)
        space.backgroundColor = UIColor(white: 0.30, alpha: 1)
        space.layer.cornerRadius = 6
        space.addTarget(self, action: #selector(spaceTapped), for: .touchUpInside)
        bottom.append(space); weights.append(4.8)

        let period = makeKey(".", fontSize: 16)
        period.accessibilityIdentifier = "."
        period.addTarget(self, action: #selector(punctuationTapped(_:)), for: .touchUpInside)
        bottom.append(period); weights.append(0.6)

        let ret = makeKey("↵", fontSize: 18, special: true)
        ret.backgroundColor = UIColor(red: 0.22, green: 0.72, blue: 0.68, alpha: 1)
        ret.layer.cornerRadius = 24
        ret.addTarget(self, action: #selector(returnTapped), for: .touchUpInside)
        bottom.append(ret); weights.append(1.0)

        keysStack.addArrangedSubview(row(bottom, weights: weights))
    }

    private func altKey() -> UIButton {
        let button = makeKey("ALT", fontSize: 13)
        button.addTarget(self, action: #selector(altTapped), for: .touchUpInside)
        return button
    }

    @objc private func altTapped() {
        click()
        altPage.toggle()
        rebuildKeys()
    }

    private func backspaceKey() -> UIButton {
        let button = makeKey("⌫", fontSize: 18, special: true)
        button.addTarget(self, action: #selector(backspaceTapped), for: .touchUpInside)
        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(backspaceLongPressed(_:)))
        longPress.minimumPressDuration = 0.4
        button.addGestureRecognizer(longPress)
        return button
    }

    private func symbolKey(_ symbol: String) -> UIButton {
        let button = makeKey(symbol, fontSize: 18)
        button.accessibilityIdentifier = symbol
        button.addTarget(self, action: #selector(symbolTapped(_:)), for: .touchUpInside)
        return button
    }

    // MARK: - Candidates

    private func updateCandidates() {
        for sub in candidateStack.arrangedSubviews {
            candidateStack.removeArrangedSubview(sub)
            sub.removeFromSuperview()
        }
        composingLabel.text = composing
        if !composing.isEmpty {
            textDocumentProxy.setMarkedText(composing, selectedRange: NSRange(location: composing.count, length: 0))
            hasMarkedText = true
        } else if hasMarkedText {
            textDocumentProxy.unmarkText()
            hasMarkedText = false
        }

        var items: [String] = []
        var isAssociation = false
        if let homophones = homophoneItems {
            items = homophones
        } else if !composing.isEmpty {
            items = BoshiamyTable.shared.candidates(for: composing)
        } else if mode == .chinese, let last = lastCommitted {
            items = Bigram.suggestions(after: last)
            isAssociation = true
        }

        for item in items.prefix(40) {
            let label = UILabel()
            label.text = item
            label.font = UIFont.systemFont(ofSize: 21)
            label.textColor = isAssociation ? UIColor(white: 0.7, alpha: 1) : .white
            label.textAlignment = .center
            label.isUserInteractionEnabled = true
            label.accessibilityIdentifier = item
            label.layer.contentsScale = UIScreen.main.scale
            label.widthAnchor.constraint(equalToConstant: 48).isActive = true
            label.heightAnchor.constraint(equalToConstant: 40).isActive = true
            let tap = UITapGestureRecognizer(target: self, action: #selector(candidateLabelTapped(_:)))
            label.addGestureRecognizer(tap)
            candidateStack.addArrangedSubview(label)
        }
        candidateScroll.setContentOffset(.zero, animated: false)
    }

    private func commit(_ text: String) {
        if homophoneReplacing {
            textDocumentProxy.deleteBackward()
            homophoneReplacing = false
        }
        if let prev = lastCommitted, text.count == 1 {
            Bigram.learn(previous: prev, next: text)
        }
        composing = ""
        hasMarkedText = false
        textDocumentProxy.insertText(text)
        if text.count == 1 {
            lastCommitted = text
        }
        homophoneItems = nil
        updateCandidates()
    }

    // MARK: - Actions

    private func click() {
        UIDevice.current.playInputClick()
        AudioServicesPlaySystemSound(1104)
    }

    @objc private func tongyinTapped() {
        click()
        let base: String?
        if !composing.isEmpty {
            base = BoshiamyTable.shared.candidates(for: composing).first
        } else {
            base = lastCommitted
        }
        guard let target = base else { return }
        let list = BoshiamyTable.shared.homophones(of: target)
        homophoneItems = list.isEmpty ? nil : list
        homophoneReplacing = composing.isEmpty && !list.isEmpty
        composingLabel.text = "同音"
        updateCandidates()
    }

    @objc private func letterTapped(_ sender: UIButton) {
        click()
        guard let letter = sender.accessibilityIdentifier else { return }
        if mode == .chinese {
            if composing.count < 5 {
                composing += letter
                homophoneItems = nil
                updateCandidates()
            }
        } else {
            let text = capsOn ? letter.uppercased() : letter
            textDocumentProxy.insertText(text)
            lastCommitted = nil
            updateCandidates()
        }
    }

    @objc private func punctuationTapped(_ sender: UIButton) {
        click()
        guard let mark = sender.accessibilityIdentifier else { return }
        if !composing.isEmpty {
            // , and . are Boshiamy code components while composing.
            if composing.count < 5 {
                composing += mark
                updateCandidates()
            }
        } else {
            commit(mark == "," ? "，" : "。")
        }
    }

    @objc private func symbolTapped(_ sender: UIButton) {
        click()
        guard let symbol = sender.accessibilityIdentifier else { return }
        textDocumentProxy.insertText(symbol)
        lastCommitted = nil
        updateCandidates()
    }

    @objc private func candidateTapped(_ sender: UIButton) {
        click()
        guard let text = sender.accessibilityIdentifier else { return }
        commit(text)
    }

    @objc private func candidateLabelTapped(_ gesture: UITapGestureRecognizer) {
        click()
        guard let text = gesture.view?.accessibilityIdentifier else { return }
        commit(text)
    }

    @objc private func spaceTapped() {
        click()
        if mode == .chinese && !composing.isEmpty {
            if let first = BoshiamyTable.shared.candidates(for: composing).first {
                commit(first)
            } else {
                composing = ""
                updateCandidates()
            }
        } else {
            textDocumentProxy.insertText(" ")
            lastCommitted = nil
            updateCandidates()
        }
    }

    @objc private func backspaceTapped() {
        click()
        if !composing.isEmpty {
            composing.removeLast()
            updateCandidates()
        } else {
            textDocumentProxy.deleteBackward()
            lastCommitted = nil
            updateCandidates()
        }
    }

    @objc private func backspaceLongPressed(_ gesture: UILongPressGestureRecognizer) {
        if gesture.state == .began {
            if !composing.isEmpty {
                composing = ""
                updateCandidates()
            } else {
                for _ in 0..<10 { textDocumentProxy.deleteBackward() }
            }
        }
    }

    @objc private func returnTapped() {
        click()
        if !composing.isEmpty {
            textDocumentProxy.unmarkText()
            hasMarkedText = false
            composing = ""
            lastCommitted = nil
            updateCandidates()
        } else {
            textDocumentProxy.insertText("\n")
            lastCommitted = nil
            updateCandidates()
        }
    }

    @objc private func shiftTapped() {
        click()
        capsOn.toggle()
        rebuildKeys()
    }

    @objc private func languageTapped() {
        click()
        if !composing.isEmpty {
            textDocumentProxy.unmarkText()
            hasMarkedText = false
            composing = ""
            lastCommitted = nil
        }
        mode = (mode == .chinese) ? .english : .chinese
        rebuildKeys()
        updateCandidates()
    }

    @objc private func numbersTapped() {
        click()
        composing = ""
        mode = (mode == .numbers) ? .chinese : .numbers
        rebuildKeys()
        updateCandidates()
    }
}
