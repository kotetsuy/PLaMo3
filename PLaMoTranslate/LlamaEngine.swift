import Foundation
import CryptoKit
import llama

// This engine accepts only the model whose digest was recorded during setup.
actor LlamaEngine: TranslationEngine {
    static let digest = "70891ec70dc7ab4205745a38307867c2881b99239f20327927633abfe4bc9ec6"
    static let filename = "plamo-3-translate-0.8b-Q4_K_M.gguf"
    static var modelURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(filename)
    }

    static func install(from source: URL) throws {
        let accessed = source.startAccessingSecurityScopedResource()
        defer { if accessed { source.stopAccessingSecurityScopedResource() } }
        let fm = FileManager.default
        let directory = modelURL.deletingLastPathComponent()
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let temporary = directory.appendingPathComponent(UUID().uuidString + ".tmp")
        defer { try? fm.removeItem(at: temporary) }
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        guard fm.createFile(atPath: temporary.path, contents: nil) else { throw AppError.message("一時ファイルを作成できません。") }
        let output = try FileHandle(forWritingTo: temporary)
        defer { try? output.close() }
        var hash = SHA256()
        while let data = try input.read(upToCount: 1024 * 1024), !data.isEmpty {
            try Task.checkCancellation()
            hash.update(data: data)
            try output.write(contentsOf: data)
        }
        let actual = hash.finalize().map { String(format: "%02x", $0) }.joined()
        guard actual == digest else { throw AppError.message("モデルのSHA-256が一致しません。正しいQ4_K_Mファイルを選んでください。") }
        try output.close()
        if fm.fileExists(atPath: modelURL.path) { _ = try fm.replaceItemAt(modelURL, withItemAt: temporary) }
        else { try fm.moveItem(at: temporary, to: modelURL) }
        var url = modelURL
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        try url.setResourceValues(values)
    }

    func translate(_ text: String, direction: Direction) async throws -> String {
        try Task.checkCancellation()
        guard FileManager.default.fileExists(atPath: Self.modelURL.path) else { throw AppError.message("先にモデルを取り込んでください。") }
        guard !text.contains("<|plamo:") else { throw AppError.message("入力に制御トークンに似た文字列が含まれています。") }
        let source = direction == .japaneseToEnglish ? "ja" : "en"
        let target = direction == .japaneseToEnglish ? "en" : "ja"
        let prompt = "<|plamo:tag|>dataset<|plamo:msg|>translation<|plamo:tag|>input<|plamo:key|>lang<|plamo:val|>\(source)<|plamo:msg|>\(text)<|plamo:tag|>output<|plamo:key|>lang<|plamo:val|>\(target)<|plamo:msg|>"
        llama_backend_init()
        var mp = llama_model_default_params(); mp.n_gpu_layers = 99
        guard let model = llama_model_load_from_file(Self.modelURL.path, mp) else { throw AppError.message("モデルを読み込めませんでした。") }
        defer { llama_model_free(model) }
        guard let vocab = llama_model_get_vocab(model) else { throw AppError.message("語彙を読み込めませんでした。") }
        var cp = llama_context_default_params(); cp.n_ctx = 1024; cp.n_batch = 1024; cp.n_threads = 4; cp.n_threads_batch = 4
        guard let context = llama_init_from_model(model, cp) else { throw AppError.message("推論を初期化できませんでした。メモリ不足の可能性があります。") }
        defer { llama_free(context) }
        let bytes = Array(prompt.utf8)
        var tokens = [llama_token](repeating: 0, count: bytes.count + 32)
        let n = prompt.withCString { llama_tokenize(vocab, $0, Int32(bytes.count), &tokens, Int32(tokens.count), true, true) }
        guard n > 0 else { throw AppError.message("入力をトークン化できませんでした。") }
        tokens = Array(tokens.prefix(Int(n)))
        let maxOutput = 256
        guard tokens.count + maxOutput <= 1024 else { throw AppError.message("入力が長すぎます。短く分けてください。") }
        try Task.checkCancellation()
        guard llama_decode(context, llama_batch_get_one(&tokens, Int32(tokens.count))) == 0 else { throw AppError.message("入力の推論に失敗しました。") }
        guard let sampler = llama_sampler_init_greedy() else { throw AppError.message("推論を初期化できませんでした。") }
        defer { llama_sampler_free(sampler) }
        var result = [UInt8]()
        for _ in 0..<maxOutput {
            try Task.checkCancellation()
            let token = llama_sampler_sample(sampler, context, -1)
            if llama_vocab_is_eog(vocab, token) { return String(decoding: result, as: UTF8.self) }
            var piece = [CChar](repeating: 0, count: 1024)
            let length = llama_token_to_piece(vocab, token, &piece, Int32(piece.count), 0, true)
            guard length >= 0 else { throw AppError.message("翻訳結果を読み取れませんでした。") }
            let part = piece.prefix(Int(length)).map { UInt8(bitPattern: $0) }
            result.append(contentsOf: part)
            if let string = String(bytes: result, encoding: .utf8), let stop = ["<|plamo:tag|>", "<|plamo:bos|>"].compactMap({ string.range(of: $0) }).min(by: { $0.lowerBound < $1.lowerBound }) { return String(string[..<stop.lowerBound]) }
            var next = token
            guard llama_decode(context, llama_batch_get_one(&next, 1)) == 0 else { throw AppError.message("翻訳の生成に失敗しました。") }
        }
        throw AppError.message("出力上限に達しました。入力を短く分けてください。")
    }
}
