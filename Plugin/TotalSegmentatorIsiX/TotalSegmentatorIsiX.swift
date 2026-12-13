import AppKit
import CryptoKit
import IsiXPluginKit

public final class TotalSegmentatorIsiX: IsiXPlugin {
    private var context: IsiXPluginContext?
    private var panel: SegmentationWindow?
    private var task: IsiXTask?
    private var reviewShortcut: IsiXObservation?
    private var reviewsBySource: [String: String] = [:]
    private var setup: Task<Void, Never>?
    private var modelOperation: Task<Void, Never>?
    private let engine = RustEngineRunner()

    public init() {}

    public func activate(with context: IsiXPluginContext) throws {
        self.context = context
        try context.register(IsiXCommand(id: "totalsegmentator", title: "AI-RUST-IsiX-Plugin",
                                         placement: .other, requirement: .viewer)) { [weak self] invocation in
            guard let self, let viewer = invocation.viewer, viewer.isOpen else { return }
            try self.show(viewer)
        }
        reviewShortcut = try? context.interceptInput(.keyDown) { [weak self] input in
            self?.handleReviewShortcut(input) ?? false
        }
    }

    public func deactivate() {
        reviewShortcut?.invalidate()
        reviewShortcut = nil
        reviewsBySource.removeAll()
        let window = panel
        closePanel()
        window?.close()
        context = nil
    }

    private func handleReviewShortcut(_ input: IsiXViewerInput) -> Bool {
        let modifiers: NSEvent.ModifierFlags = [.control, .shift, .option, .command]
        guard input.keyCode == 15, input.modifierFlags.intersection(modifiers) == [.control, .shift],
              let context, let viewer = try? context.viewer(withID: input.viewerID),
              let summary = try? viewer.series(), let source = summary.seriesInstanceUID,
              let review = reviewsBySource[source] else { return false }
        Task { [weak self] in
            guard let self, let context = self.context else { return }
            do {
                guard try context.database().openViewer(forSeries: review) != nil else {
                    throw PluginFailure("A revisão não pôde ser aberta.")
                }
            } catch {
                self.panel?.log("O atalho não abriu a revisão. Procure a série pelo modelo na lista do estudo.")
            }
        }
        return true
    }

    private func show(_ viewer: IsiXViewer) throws {
        if task != nil || modelOperation != nil {
            panel?.showWindow(nil)
            return
        }
        let series = try viewer.series()
        guard series.modality == "CT", series.phaseCount == 1, series.sliceCount >= 2,
              let studyUID = series.studyInstanceUID, let seriesUID = series.seriesInstanceUID else {
            throw PluginFailure("Abra uma série de TC com pelo menos dois cortes e uma única fase.")
        }

        setup?.cancel()
        panel?.close()
        let study = try? context?.database().study(withInstanceUID: studyUID)
        let suggested = AnatomicalProfile.suggest(series: series.seriesDescription, study: study?.studyDescription)
        let window = SegmentationWindow(series: series.seriesDescription ?? "TC selecionada", suggested: suggested) { [weak self] model, profile, backend in
            try self?.start(model: model, profile: profile, studyUID: studyUID, seriesUID: seriesUID, slices: series.sliceCount, backend: backend)
        } install: { [weak self] model, usesGPU in
            let devices: [String] = usesGPU ? (model.runsInHalfPrecision ? ["gpu", "gpu-half"] : ["gpu"]) : []
            self?.runModelOperation(for: model, install: true, devices: devices)
        } tune: { [weak self] model, device in
            self?.runModelOperation(for: model, install: false, devices: [device])
        } cancel: { [weak self] in
            self?.task?.cancel()
            self?.modelOperation?.cancel()
        } onClose: { [weak self] in
            self?.closePanel()
        }
        panel = window
        window.showWindow(nil)
        setup = Task { [weak window, engine] in
            do {
                let catalog = try await engine.modelCatalog()
                try Task.checkCancellation()
                window?.showCatalog(catalog)
            } catch is CancellationError {
            } catch {
                if !Task.isCancelled { window?.showModelError(error.localizedDescription) }
            }
        }
    }

    private func closePanel() {
        setup?.cancel()
        modelOperation?.cancel()
        task?.cancel()
        panel = nil
    }

    private func runModelOperation(for model: SegmentationModel, install: Bool, devices: [String]) {
        guard task == nil, modelOperation == nil, let panel else { return }
        if install {
            panel.showInstalling(model)
        } else {
            panel.beginTuning()
        }
        modelOperation = Task { [weak self, weak panel, engine] in
            defer { self?.modelOperation = nil }
            if install {
                let message: String
                let installed: Bool
                do {
                    try await engine.installWeights(for: model)
                    message = "Pesos instalados para \(model.title)."
                    installed = true
                } catch is CancellationError {
                    message = "Instalação dos pesos cancelada."
                    installed = false
                } catch {
                    message = "Falha ao instalar os pesos. Confira a conexão e o espaço em disco."
                    installed = false
                }

                // Refresh even when provisioning was cancelled after writing weights.
                if let panel, panel === self?.panel {
                    if let catalog = try? await Task.detached(operation: { try await engine.modelCatalog() }).value,
                       panel === self?.panel {
                        panel.showCatalog(catalog)
                    }
                }
                guard panel === self?.panel else { return }
                guard installed, !devices.isEmpty else {
                    let note = installed ? " Se desejar, selecione GPU e clique em Ajustar GPU." : ""
                    panel?.showFinished(message + note)
                    return
                }
                panel?.log(message)
            }

            var tuned: [String] = []
            for device in devices {
                let precision = device == "gpu-half" ? "f16" : "f32"
                let completed = tuned.isEmpty ? "" : " Ajuste concluído em \(tuned.joined(separator: ", "))."
                do {
                    try Task.checkCancellation()
                    panel?.showWarmingUp(model, precision: precision)
                    try await engine.warmUp(for: model, device: device)
                    tuned.append(precision)
                    if panel === self?.panel { panel?.log("GPU ajustada para \(model.title) em \(precision).") }
                } catch is CancellationError {
                    if panel === self?.panel {
                        panel?.showFinished("Ajuste da GPU cancelado em \(precision).\(completed)")
                    }
                    return
                } catch {
                    if panel === self?.panel {
                        panel?.showFinished("Falha ao ajustar a GPU em \(precision).\(completed) Tente novamente em Ajustar GPU.")
                    }
                    return
                }
            }
            if panel === self?.panel {
                panel?.showFinished("Ajuste da GPU concluído para \(model.title) em \(tuned.joined(separator: " e ")).")
            }
        }
    }

    private func start(model: SegmentationModel, profile: AnatomicalProfile, studyUID: String, seriesUID: String, slices: Int, backend: String) throws {
        guard task == nil, modelOperation == nil, let context, let panel else { return }
        let database = try context.database()
        let images = try database.images(inSeries: seriesUID)
        let instances = images.compactMap { image -> SeriesManifest.Instance? in
            guard image.studyInstanceUID == studyUID, image.seriesInstanceUID == seriesUID,
                  image.numberOfFrames <= 1, image.rows > 0, image.columns > 0,
                  let file = image.file, file.isFileURL else { return nil }
            return .init(uid: image.sopInstanceUID, path: file.path)
        }
        guard images.count == slices, instances.count == slices,
              Set(instances.map(\.uid)).count == slices, Set(instances.map(\.path)).count == slices,
              Set(images.map(\.rows)).count == 1, Set(images.map(\.columns)).count == 1 else {
            throw PluginFailure("Os arquivos DICOM disponíveis não correspondem aos cortes da série ativa.")
        }
        let destination = panel.destination
        let wantsPreview = panel.wantsPreview
        let input = SeriesManifest(model: model.key, profile: profile, study: studyUID, series: seriesUID, instances: instances)
        task = try context.startTask(named: "AI-RUST-IsiX-Plugin · \(model.title)") { [weak self, engine] progress in
            let started = ContinuousClock.now
            do {
                let files = FileManager.default
                let directory = files.temporaryDirectory.appending(path: "totalsegmentator-\(UUID().uuidString)")
                try files.createDirectory(at: directory, withIntermediateDirectories: false,
                                          attributes: [.posixPermissions: 0o700])
                defer { try? files.removeItem(at: directory) }
                let result = try await engine.segment(
                    input, backend: backend, preview: wantsPreview, in: directory,
                    cancelled: { progress.isCancelled }
                ) { [weak self] message in
                    await self?.showEngineProgress(message)
                }
                if progress.isCancelled || Task.isCancelled { throw CancellationError() }
                let file = try Self.saveResult(from: directory, study: studyUID, destination: destination)
                await self?.resultSaved(file, result: result)
                try await self?.importResult(directory.appending(path: "seg.dcm"), result: result, database: database,
                                             progress: progress, started: started,
                                             preview: wantsPreview ? input : nil)
            } catch is CancellationError {
                await self?.finish("Segmentação cancelada.")
            } catch let error as PluginFailure {
                await self?.finish(error.message)
            } catch {
                await self?.finish("Falha ao preparar ou ler os arquivos temporários da segmentação.")
            }
        }
        panel.showRunning()
    }

    private nonisolated static func saveResult(from directory: URL, study: String, destination: URL?) throws -> URL {
        let files = FileManager.default
        let scoped = destination?.startAccessingSecurityScopedResource() ?? false
        defer { if scoped { destination?.stopAccessingSecurityScopedResource() } }

        do {
            let root: URL
            if let destination {
                root = destination
            } else {
                let studyKey = SHA256.hash(data: Data(study.utf8))
                    .map { String(format: "%02x", $0) }.joined()
                root = try files.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                     appropriateFor: nil, create: true)
                    .appending(path: "TotalSegmentator-IsiX/Results/\(studyKey)")
                try files.createDirectory(at: root, withIntermediateDirectories: true,
                                          attributes: [.posixPermissions: 0o700])
            }

            let jobName = "TotalSegmentator-\(UUID().uuidString)"
            let staging = root.appending(path: ".\(jobName)")
            let final = root.appending(path: jobName)
            try files.createDirectory(at: staging, withIntermediateDirectories: false,
                                      attributes: [.posixPermissions: 0o700])
            defer { try? files.removeItem(at: staging) }
            for name in ["seg.dcm", "result.json"] {
                try files.copyItem(at: directory.appending(path: name), to: staging.appending(path: name))
            }
            try files.moveItem(at: staging, to: final)
            return final.appending(path: "seg.dcm")
        } catch {
            throw PluginFailure("Falha ao salvar o DICOM SEG na pasta de resultados.")
        }
    }

    private func showEngineProgress(_ message: String) {
        panel?.showEngineProgress(message)
    }

    private func resultSaved(_ file: URL, result: EngineResult) {
        panel?.showSavedFile(file)
        if let submodels = result.submodels, !submodels.isEmpty {
            panel?.log("Submodelos executados: \(submodels.joined(separator: ", ")).")
        }
        let precision = result.precision == "f16" ? ", meia precisão" : ""
        panel?.log(String(format: "Motor concluído em %@%@. Leitura %.2f s, inferência %.2f s, exportação %.2f s.",
                          result.backend, precision, result.loadSeconds, result.inferenceSeconds, result.exportSeconds))
        panel?.log("SEG e metadados salvos. Use Mostrar SEG no Finder.")
    }

    private func importResult(_ file: URL, result: EngineResult, database: IsiXDatabase,
                              progress: IsiXTaskProgress, started: ContinuousClock.Instant,
                              preview: SeriesManifest?) async throws {
        guard context != nil, !progress.isCancelled, !Task.isCancelled else { throw CancellationError() }
        panel?.showImporting()
        do {
            let imported = try await database.importFiles(at: [file])
            panel?.log("Resposta do IsiX: \(imported.importedFiles.count) arquivo(s), \(imported.images.count) imagem(ns), \(imported.failures.count) falha(s).")
            if !imported.failures.isEmpty || !imported.seriesInstanceUIDs.contains(result.segSeries)
                || !imported.studyInstanceUIDs.contains(result.study) {
                panel?.log("O IsiX não confirmou a importação do SEG no estudo de origem.")
            }
        } catch {
            panel?.log("O IsiX não conseguiu importar o SEG. A cópia salva está disponível.")
        }
        let indexed = try? database.images(inSeries: result.segSeries)
        if let indexed {
            panel?.log("Consulta à base: \(indexed.count) registro(s) na série SEG.")
        } else {
            panel?.log("A consulta à série SEG na base falhou.")
        }
        panel?.log("Para ver a máscara, abra Superfícies SEG no visualizador da TC e importe o arquivo salvo.")
        if let preview, context != nil, !progress.isCancelled, !Task.isCancelled {
            do {
                let review = try Self.reviewVolume(result: result, folder: file.deletingLastPathComponent(), manifest: preview)
                panel?.log("Gravando a série de revisão com overlay…")
                try await importReview(review, database: database, progress: progress)
                reviewsBySource[preview.series] = review.series
                let open: () throws -> Void = {
                    guard try database.openViewer(forSeries: review.series) != nil else {
                        throw PluginFailure("A revisão não pôde ser aberta.")
                    }
                }
                panel?.setReviewAction(open)
                panel?.log("Série de revisão importada no estudo.")
                do {
                    try open()
                    panel?.log("Revisão aberta automaticamente.")
                } catch {
                    panel?.log("O IsiX não abriu a revisão automaticamente. Use Abrir revisão ou a lista do estudo.")
                }
            } catch is CancellationError {
                panel?.log("Revisão interrompida. O DICOM SEG continua disponível.")
            } catch let error as PluginFailure {
                panel?.log(error.message)
            } catch {
                panel?.log("Falha ao gravar ou importar a série de revisão. O SEG continua disponível.")
            }
        }
        let elapsed = started.duration(to: .now).components.seconds
        let summary = indexed?.isEmpty == false ? "DICOM SEG importado" : "SEG salvo • série ainda não localizada na base"
        let precision = result.precision == "f16" ? ", meia precisão" : ""
        finish("\(summary) • \(result.backend)\(precision) • \(elapsed) s")
    }

    private struct ReviewVolume: Sendable {
        let pixels: URL
        let study: String
        let series: String
        let sourceSOP: String
        let description: String
        let geometries: [IsiXImageGeometry]
        let bytesPerSlice: Int

        nonisolated func request(for range: Range<Int>) async throws -> IsiXDerivedSeriesRequest {
            let handle = try FileHandle(forReadingFrom: pixels)
            defer { try? handle.close() }
            let expectedBytes = UInt64(bytesPerSlice) * UInt64(geometries.count)
            guard try handle.seekToEnd() == expectedBytes else {
                throw PluginFailure("O volume de revisão está incompleto.")
            }
            try handle.seek(toOffset: UInt64(range.lowerBound) * UInt64(bytesPerSlice))
            var images: [IsiXPixelData] = []
            for geometry in geometries[range] {
                guard let data = try handle.read(upToCount: bytesPerSlice), data.count == bytesPerSlice else {
                    throw PluginFailure("Um corte da série de revisão está incompleto.")
                }
                let pixels = try IsiXPixelBuffer(width: geometry.columns, height: geometry.rows,
                                                 channels: 4, samples: Array(data))
                images.append(.rgba8(pixels))
            }
            var request = IsiXDerivedSeriesRequest(studyInstanceUID: study,
                                                   seriesDescription: description, images: images)
            request.sourceSOPInstanceUID = sourceSOP
            request.seriesInstanceUID = series
            request.seriesNumber = 9002
            request.firstInstanceNumber = range.lowerBound + 1
            request.geometries = Array(geometries[range])
            return request
        }
    }

    private static func reviewVolume(result: EngineResult, folder: URL, manifest: SeriesManifest) throws -> ReviewVolume {
        guard result.preview == "ready", let series = result.previewSeries,
              IsiXDatabase.isValidUID(series), series != result.segSeries, series != result.series,
              let description = result.previewDescription, !description.isEmpty,
              description.unicodeScalars.count <= 64, !description.contains("\\"),
              let dimensions = result.dimensions, dimensions.count == 3,
              let sops = result.orderedSOPs, let source = sops.first, sops.count == manifest.instances.count,
              sops.count == dimensions[2], Set(sops) == Set(manifest.instances.map(\.uid)),
              let orientation = result.orientation, orientation.count == 6, orientation.allSatisfy(\.isFinite),
              let spacing = result.spacing, spacing.count == 3,
              spacing.allSatisfy({ $0.isFinite && $0 > 0 }),
              let positions = result.positions, positions.count == sops.count,
              positions.allSatisfy({ $0.count == 3 && $0.allSatisfy(\.isFinite) }) else {
            throw PluginFailure("Os pixels ou a geometria da revisão não correspondem à série de origem. Use o DICOM SEG.")
        }
        let width = dimensions[0]
        let height = dimensions[1]
        guard width > 0, height > 0, width <= Int(UInt16.max), height <= Int(UInt16.max) else {
            throw PluginFailure("Dimensões inválidas para a série de revisão.")
        }
        let row = IsiXVector3(x: orientation[0], y: orientation[1], z: orientation[2])
        let column = IsiXVector3(x: orientation[3], y: orientation[4], z: orientation[5])
        let normal = row.cross(column)
        guard abs(row.length - 1) < 0.001, abs(column.length - 1) < 0.001,
              abs(row.dot(column)) < 0.001 else {
            throw PluginFailure("A orientação da revisão é inválida. Use o DICOM SEG.")
        }
        let geometries = positions.map { position in
            let origin = IsiXVector3(x: position[0], y: position[1], z: position[2])
            return IsiXImageGeometry(
                columns: width, rows: height, columnSpacing: spacing[0], rowSpacing: spacing[1],
                imagePosition: origin, rowDirection: row, columnDirection: column,
                sliceThickness: spacing[2], sliceInterval: spacing[2], sliceLocation: origin.dot(normal)
            )
        }
        return ReviewVolume(pixels: folder.appending(path: "preview.rgba"), study: result.study,
                            series: series, sourceSOP: source, description: description, geometries: geometries, bytesPerSlice: width * height * 4)
    }

    private func importReview(_ review: ReviewVolume, database: IsiXDatabase,
                              progress: IsiXTaskProgress) async throws {
        // Limit the in-memory RGBA payload per SDK call. Stage all DICOMs
        // before indexing so a failure in a batch cannot import half a stack.
        let batchSize = max(1, 32 * 1024 * 1024 / review.bytesPerSlice)
        var files: [URL] = []
        defer {
            for file in files { try? FileManager.default.removeItem(at: file) }
        }
        let count = review.geometries.count
        for start in stride(from: 0, to: count, by: batchSize) {
            if progress.isCancelled || Task.isCancelled { throw CancellationError() }
            let end = min(start + batchSize, count)
            let request = try await review.request(for: start..<end)
            let batch = try await database.writeDerivedSeries(request)
            files.append(contentsOf: batch)
            guard batch.count == end - start else {
                throw PluginFailure("O IsiX não gravou todos os cortes da revisão.")
            }
            panel?.log("Revisão: \(end)/\(count) cortes gravados.")
        }
        if progress.isCancelled || Task.isCancelled { throw CancellationError() }
        let imported = try await database.importFiles(at: files)
        guard imported.failures.isEmpty, imported.importedFiles.count == count,
              imported.seriesInstanceUIDs == [review.series],
              imported.studyInstanceUIDs.contains(review.study) else {
            throw PluginFailure("O IsiX não confirmou a importação de todos os cortes da série de revisão.")
        }
    }

    private func finish(_ message: String) {
        task = nil
        panel?.showFinished(message)
    }
}
