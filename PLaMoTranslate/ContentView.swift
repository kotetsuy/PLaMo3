import SwiftUI
import Speech
import AVFoundation
import UniformTypeIdentifiers

struct Turn: Identifiable {
    let id = UUID()
    let source: String
    let translation: String
    let direction: Direction
}

enum Direction: String, CaseIterable, Identifiable {
    case japaneseToEnglish = "日本語 → 英語"
    case englishToJapanese = "英語 → 日本語"
    var id: String { rawValue }
    var locale: String { self == .japaneseToEnglish ? "ja-JP" : "en-US" }
    var outputLocale: String { self == .japaneseToEnglish ? "en-US" : "ja-JP" }
}

protocol TranslationEngine {
    func translate(_ text: String, direction: Direction) async throws -> String
}

enum AppError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case let .message(message) = self { return message }; return nil }
}

@MainActor
final class AppModel: ObservableObject {
    @Published var input = ""
    @Published var output = ""
    @Published var direction: Direction = .japaneseToEnglish
    @Published var history: [Turn] = []
    @Published var status = "モデルを取り込んでください"
    @Published var listening = false
    @Published var requestingAudioPermission = false
    @Published var importing = false
    @Published var busy = false
    @Published var modelInstalled = FileManager.default.fileExists(atPath: LlamaEngine.modelURL.path)
    private let engine: any TranslationEngine = LlamaEngine()
    private let audioEngine = AVAudioEngine()
    private let synthesizer = AVSpeechSynthesizer()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var translationTask: Task<Void, Never>?
    private var generation = UUID()
    private var tapInstalled = false
    private var audioStartID = UUID()
    private var outputDirection: Direction = .japaneseToEnglish

    func install(_ url: URL) {
        guard !busy else { return }
        busy = true; status = "モデルを検証して取り込んでいます"
        Task {
            do {
                try await Task.detached(priority: .userInitiated) { try LlamaEngine.install(from: url) }.value
                modelInstalled = true; status = "モデルを取り込みました"
            } catch { status = "モデルを取り込めません: \(error.localizedDescription)" }
            busy = false
        }
    }

    func translate() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !busy, !listening else { return }
        let selectedDirection = direction
        let id = UUID(); generation = id; busy = true; status = "翻訳中"
        translationTask = Task {
            do {
                let result = try await engine.translate(text, direction: selectedDirection)
                guard !Task.isCancelled, generation == id else { return }
                output = result
                outputDirection = selectedDirection
                history.append(Turn(source: text, translation: result, direction: selectedDirection))
                status = "翻訳が完了しました"
            } catch {
                guard !Task.isCancelled, generation == id else { return }
                status = error.localizedDescription
            }
            if generation == id { busy = false }
        }
    }

    func cancel() {
        generation = UUID(); audioStartID = UUID(); translationTask?.cancel(); translationTask = nil; busy = false
        stopListening(cancel: true); synthesizer.stopSpeaking(at: .immediate)
        status = "中止しました"
    }

    func startListening() async {
        guard !busy, !listening, !requestingAudioPermission else { return }
        requestingAudioPermission = true
        let startID = UUID(); audioStartID = startID
        defer { requestingAudioPermission = false }
        stopListening(cancel: true)
        synthesizer.stopSpeaking(at: .immediate)
        let speechStatus = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
        guard audioStartID == startID else { return }
        guard speechStatus == .authorized else { status = "音声認識の権限を設定で許可してください。"; return }
        let microphone = await AVAudioApplication.requestRecordPermission()
        guard audioStartID == startID else { return }
        guard microphone else { status = "マイクの権限を設定で許可してください。"; return }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: direction.locale)),
              recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else {
            status = "この言語の端末内音声認識を利用できません。音声リソースと設定を確認してください。"; return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true)
            let newRequest = SFSpeechAudioBufferRecognitionRequest()
            newRequest.requiresOnDeviceRecognition = true
            newRequest.shouldReportPartialResults = true
            request = newRequest
            let node = audioEngine.inputNode
            let format = node.outputFormat(forBus: 0)
            node.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in newRequest.append(buffer) }
            tapInstalled = true
            audioEngine.prepare(); try audioEngine.start(); listening = true; status = "録音中。停止後に認識文を確認してください。"
            recognitionTask = recognizer.recognitionTask(with: newRequest) { [weak self] result, error in
                Task { @MainActor [weak self] in
                    guard let self, self.request === newRequest else { return }
                    if let result { self.input = result.bestTranscription.formattedString }
                    if let error { self.stopListening(cancel: true); self.status = "認識できませんでした: \(error.localizedDescription)" }
                    else if result?.isFinal == true { self.stopListening(cancel: false); self.status = self.input.isEmpty ? "音声を認識できませんでした。" : "認識文を確認・修正してください。" }
                }
            }
        } catch { stopListening(cancel: true); status = "録音を開始できませんでした: \(error.localizedDescription)" }
    }

    func stopListening(cancel: Bool = false) {
        if audioEngine.isRunning { audioEngine.stop() }
        if tapInstalled { audioEngine.inputNode.removeTap(onBus: 0); tapInstalled = false }
        request?.endAudio()
        if cancel { recognitionTask?.cancel(); recognitionTask = nil; request = nil }
        listening = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        if !cancel { status = "認識結果を待っています。" }
    }

    func speak() {
        guard !output.isEmpty, !listening, !busy else { return }
        guard let voice = AVSpeechSynthesisVoice(language: outputDirection.outputLocale) else { status = "読み上げ音声を利用できません。"; return }
        let utterance = AVSpeechUtterance(string: output); utterance.voice = voice
        synthesizer.stopSpeaking(at: .immediate); synthesizer.speak(utterance)
    }
}

struct ContentView: View {
    @StateObject private var model = AppModel()
    @Environment(\.scenePhase) private var phase
    var body: some View {
        NavigationStack {
            Form {
                Section("準備状況") {
                    Text(model.status).foregroundStyle(.secondary)
                    Text(model.modelInstalled ? "モデル導入済み" : "モデル未導入")
                    Button("モデルを取り込む") { model.importing = true }.disabled(model.busy || model.listening)
                }
                Section("翻訳") {
                    Picker("方向", selection: $model.direction) {
                        ForEach(Direction.allCases) { Text($0.rawValue).tag($0) }
                    }.disabled(model.listening || model.busy)
                    TextEditor(text: $model.input).frame(minHeight: 110).accessibilityLabel("原文")
                    HStack {
                        Button(model.listening ? "録音を停止" : "録音開始") {
                            if model.listening { model.stopListening() } else { Task { await model.startListening() } }
                        }.disabled(model.busy || model.requestingAudioPermission)
                        Button("翻訳") { model.translate() }.disabled(model.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.busy || model.listening)
                        if model.busy || model.listening { Button("中止") { model.cancel() } }
                    }.buttonStyle(.borderless)
                    if !model.output.isEmpty {
                        Text(model.output).textSelection(.enabled)
                        HStack {
                            Button("コピー") { UIPasteboard.general.string = model.output }
                            Button("読み上げ") { model.speak() }
                        }.buttonStyle(.borderless)
                    }
                }
                Section("会話履歴（終了時に消去）") {
                    ForEach(model.history) { turn in
                        VStack(alignment: .leading) { Text(turn.direction.rawValue).font(.caption); Text(turn.source); Text(turn.translation) }
                    }
                    Button("履歴を消去", role: .destructive) { model.history.removeAll() }.disabled(model.history.isEmpty)
                }
                Section { Text("翻訳結果には誤りが含まれる場合があります。重要な判断には内容を確認してください。 ").font(.footnote) }
            }.navigationTitle("日英翻訳")
        }.fileImporter(isPresented: $model.importing, allowedContentTypes: [.item]) { result in
            switch result { case .success(let url): model.install(url); case .failure(let error): model.status = error.localizedDescription }
        }.onChange(of: phase) { _, newPhase in if newPhase == .background { model.cancel() } }
    }
}
