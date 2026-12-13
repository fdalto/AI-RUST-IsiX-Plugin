import Foundation
import Darwin

struct PluginFailure: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct SegmentationModel: Decodable, Sendable {
    let key: String
    let title: String
    let group: String
    let profiles: Bool
    let downloadBytes: Int64
    let classes: Int
    /// Absent in the catalog of an engine from before 1.8.
    let halfPrecision: Bool?

    var ready: Bool { downloadBytes == 0 }
    var runsInHalfPrecision: Bool { halfPrecision == true }
}

enum AnatomicalProfile: String, CaseIterable, Encodable, Sendable {
    case full, head, abdomen, thorax, spine

    var title: String {
        switch self {
        case .full: "Completo"
        case .head: "Crânio"
        case .abdomen: "Abdome / pelve"
        case .thorax: "Tórax"
        case .spine: "Coluna"
        }
    }

    static func suggest(series: String?, study: String?) -> Self {
        let matches = matching(series).union(matching(study))
        return matches.count == 1 ? matches.first ?? .full : .full
    }

    private static func matching(_ description: String?) -> Set<Self> {
        guard let description else { return [] }
        let words = Set(description.folding(options: [.diacriticInsensitive, .caseInsensitive],
                                             locale: Locale(identifier: "pt_BR"))
            .lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init))
        var matches: Set<Self> = []
        if !words.isDisjoint(with: ["cranio", "craniana", "craniano", "cranium", "cranial", "head", "cerebro", "encefalo", "brain", "skull"]) {
            matches.insert(.head)
        }
        if !words.isDisjoint(with: ["abdomem", "abdome", "abdomen", "abdominal", "abdominopelvica", "abdominopelvico",
                                   "pelve", "pelvis", "pelvica", "pelvico", "toracoabdominal", "thoracoabdominal"]) {
            matches.insert(.abdomen)
        }
        let spine = !words.isDisjoint(with: ["coluna", "spine", "vertebra", "vertebras", "lombar", "lombossacra", "lumbar"])
            || (words.contains("cervical") && words.isDisjoint(with: ["pescoco", "neck"]))
        if spine { matches.insert(.spine) }
        if !words.isDisjoint(with: ["torax", "thorax", "chest", "toraco", "thoraco", "toracoabdominal", "thoracoabdominal"])
            || (!spine && !words.isDisjoint(with: ["toracica", "toracico", "thoracic"])) {
            matches.insert(.thorax)
        }
        return matches
    }
}

struct SeriesManifest: Encodable, Sendable {
    struct Instance: Encodable, Sendable {
        let uid: String
        let path: String
    }

    let contract = 1
    let model: String
    let profile: AnatomicalProfile
    let study: String
    let series: String
    let instances: [Instance]
}

struct EngineResult: Decodable, Sendable {
    let contract: Int
    let study: String
    let series: String
    let segSeries: String
    let model: String
    let profile: String?
    let submodels: [String]?
    let backend: String
    let precision: String?
    let loadSeconds: Double
    let inferenceSeconds: Double
    let exportSeconds: Double
    let preview: String?
    let previewSeries: String?
    let previewDescription: String?
    let dimensions: [Int]?
    let orderedSOPs: [String]?
    let orientation: [Double]?
    let spacing: [Double]?
    let positions: [[Double]]?
}

struct RustEngineRunner: Sendable {
    private struct ModelCatalog: Decodable {
        let contract: Int
        let models: [SegmentationModel]
    }

    private let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appending(path: "TotalSegmentator-IsiX")
    private var binary: URL { root.appending(path: "engine/isix_engine") }
    private var weights: URL { root.appending(path: "models") }

    func modelCatalog() async throws -> [SegmentationModel] {
        let files = FileManager.default
        let directory = files.temporaryDirectory.appending(path: "totalsegmentator-catalog-\(UUID().uuidString)")
        try files.createDirectory(at: directory, withIntermediateDirectories: false,
                                  attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: directory) }
        let output = directory.appending(path: "catalog.json")
        try await execute(["catalog", weights.path, output.path])
        let catalog = try JSONDecoder().decode(ModelCatalog.self, from: Data(contentsOf: output))
        guard catalog.contract == 1, !catalog.models.isEmpty else {
            throw PluginFailure("Catálogo de modelos incompatível.")
        }
        return catalog.models
    }

    func installWeights(for model: SegmentationModel) async throws {
        try await execute(["provision", weights.path, model.key], operation: "a instalação dos pesos")
    }

    /// Runs the model once on a synthetic volume so that the GPU kernel
    /// measurements of the first use can be done before segmenting.
    /// `device` is `gpu`, or `gpu-half` for the half-precision kernels.
    func warmUp(for model: SegmentationModel, device: String) async throws {
        try await execute(["warmup", weights.path, device, model.key], operation: "o ajuste da GPU")
    }

    func segment(_ manifest: SeriesManifest, backend: String, preview: Bool, in directory: URL,
                 cancelled: @Sendable () -> Bool,
                 report: @Sendable (String) async -> Void) async throws -> EngineResult {
        let input = directory.appending(path: "input.json")
        try JSONEncoder().encode(manifest).write(to: input, options: .atomic)
        if preview { try Data().write(to: directory.appending(path: "preview.request")) }
        try await execute(["segment", weights.path, backend, input.path, directory.path],
                          progressFile: directory.appending(path: "progress.txt"), cancelled: cancelled, report: report)
        let output = directory.appending(path: "result.json")
        let result = try JSONDecoder().decode(EngineResult.self, from: Data(contentsOf: output))
        guard result.contract == manifest.contract, result.model == manifest.model, result.profile == manifest.profile.rawValue,
              result.study == manifest.study, result.series == manifest.series,
              !result.segSeries.isEmpty, !result.backend.isEmpty,
              FileManager.default.isReadableFile(atPath: directory.appending(path: "seg.dcm").path) else {
            throw PluginFailure("O resultado do motor não corresponde à série selecionada.")
        }
        return result
    }

    private func execute(_ arguments: [String], operation: String = "a execução", progressFile: URL? = nil,
                         cancelled: @Sendable () -> Bool = { false },
                         report: @Sendable (String) async -> Void = { _ in }) async throws {
        guard FileManager.default.isExecutableFile(atPath: binary.path) else {
            throw PluginFailure("Instale o motor Rust para continuar.")
        }
        try Task.checkCancellation()
        if cancelled() { throw CancellationError() }
        let process = Process()
        process.executableURL = binary
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            throw PluginFailure("O IsiX não conseguiu iniciar o motor Rust.")
        }
        var lastMessage: String?
        var nextProgressCheck = ContinuousClock.now
        while process.isRunning {
            if cancelled() || Task.isCancelled {
                process.terminate()
                let deadline = ContinuousClock.now + .seconds(2)
                while process.isRunning && ContinuousClock.now < deadline {
                    // This wait must continue even if the caller is already cancelled.
                    await Task.detached { try? await Task.sleep(for: .milliseconds(50)) }.value
                }
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
                process.waitUntilExit()
                throw CancellationError()
            }
            if let progressFile, ContinuousClock.now >= nextProgressCheck {
                nextProgressCheck = .now + .seconds(1)
                if let message = try? String(contentsOf: progressFile, encoding: .utf8),
                   !message.isEmpty, message != lastMessage {
                    lastMessage = message
                    await report(message)
                }
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        if cancelled() || Task.isCancelled { throw CancellationError() }
        guard process.terminationReason == .exit else {
            throw PluginFailure("O motor foi encerrado durante \(operation). Verifique a memória disponível.")
        }
        switch process.terminationStatus {
        case 0: return
        case 3: throw PluginFailure("Pesos locais ausentes ou indisponíveis.")
        case 4: throw PluginFailure("A série não corresponde a uma TC de cortes individuais legíveis.")
        case 5: throw PluginFailure("A geometria dos cortes não corresponde ao volume do motor.")
        case 6: throw PluginFailure("A inferência falhou no backend selecionado.")
        case 7: throw PluginFailure("O modelo não encontrou estruturas nesta série.")
        case 8: throw PluginFailure("Falha ao gerar o DICOM SEG.")
        default: throw PluginFailure("O motor Rust retornou um erro.")
        }
    }
}
