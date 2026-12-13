import AppKit

@MainActor
final class SegmentationWindow: NSWindowController, NSWindowDelegate {
    private let categories = NSPopUpButton()
    private let models = NSPopUpButton()
    private let profiles = NSPopUpButton()
    private var catalog: [SegmentationModel] = []
    private var visibleModels: [SegmentationModel] = []
    private var selectedModel: SegmentationModel? {
        let index = models.indexOfSelectedItem
        return visibleModels.indices.contains(index) ? visibleModels[index] : nil
    }
    private var profileIndex = 0
    private let suggested: AnatomicalProfile
    private var selectedProfile: AnatomicalProfile {
        guard selectedModel?.profiles == true else { return .full }
        let index = profiles.indexOfSelectedItem - 1
        return AnatomicalProfile.allCases.indices.contains(index) ? AnatomicalProfile.allCases[index] : suggested
    }
    private let backend = NSPopUpButton()
    private let status = NSTextField(wrappingLabelWithString: "Verificando pesos locais…")
    private let execute = NSButton()
    private let cancelButton = NSButton()
    private let installWeights = NSButton(title: "Instalar pesos", target: nil, action: nil)
    private let tuneGPU = NSButton(title: "Ajustar GPU", target: nil, action: nil)
    private let folder = NSButton(title: "Escolher pasta de saída…", target: nil, action: nil)
    private let copySEGFolder = NSButton(title: "Copiar pasta do SEG", target: nil, action: nil)
    private let reveal = NSButton(title: "Mostrar SEG no Finder", target: nil, action: nil)
    private let openReview = NSButton(title: "Abrir revisão", target: nil, action: nil)
    private var openReviewAction: (() throws -> Void)?
    private let console = NSTextView()
    private let preview = NSButton(checkboxWithTitle: "Gerar série de revisão com overlay colorido", target: nil, action: nil)
    var wantsPreview: Bool { preview.state == .on }
    private let halfPrecision = NSButton(checkboxWithTitle: "Meia precisão", target: nil, action: nil)
    private var offersHalfPrecision: Bool {
        backend.indexOfSelectedItem == 0 && selectedModel?.runsInHalfPrecision == true
    }

    private var savedFile: URL?
    private var diagnosticsStarted: ContinuousClock.Instant?
    private(set) var destination: URL?
    private let activity = NSProgressIndicator()
    private let start: (SegmentationModel, AnatomicalProfile, String) throws -> Void
    private let install: (SegmentationModel, Bool) -> Void
    private let tune: (SegmentationModel, String) -> Void
    private let cancel: () -> Void
    private let onClose: () -> Void

    private var usesGPU: Bool { backend.indexOfSelectedItem == 0 }
    private var device: String {
        guard usesGPU else { return "cpu" }
        return offersHalfPrecision && halfPrecision.state == .on ? "gpu-half" : "gpu"
    }

    init(series: String, suggested: AnatomicalProfile,
         start: @escaping (SegmentationModel, AnatomicalProfile, String) throws -> Void,
         install: @escaping (SegmentationModel, Bool) -> Void,
         tune: @escaping (SegmentationModel, String) -> Void,
         cancel: @escaping () -> Void, onClose: @escaping () -> Void) {
        self.start = start
        self.suggested = suggested
        self.install = install
        self.tune = tune
        self.cancel = cancel
        self.onClose = onClose
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 570, height: 610),
                              styleMask: [.titled, .closable, .miniaturizable],
                              backing: .buffered, defer: false)
        super.init(window: window)
        window.delegate = self
        window.title = "AI-RUST-IsiX-Plugin"
        window.center()

        profiles.addItems(withTitles: ["Automático · \(suggested.title)"] + AnatomicalProfile.allCases.map(\.title))
        profiles.isEnabled = false
        profiles.target = self
        profiles.action = #selector(profileChanged)
        categories.target = self
        categories.action = #selector(categoryChanged)
        categories.isEnabled = false
        models.target = self
        models.action = #selector(modelChanged)
        models.isEnabled = false
        installWeights.target = self
        installWeights.action = #selector(installSelectedWeights)
        installWeights.isEnabled = false
        tuneGPU.target = self
        tuneGPU.action = #selector(tuneSelectedModel)
        tuneGPU.isEnabled = false
        tuneGPU.toolTip = "Ajusta a precisão selecionada com dados sintéticos. A primeira execução pode demorar."
        // The review series costs about ten seconds per run in the host (one RGB
        // image per slice, written and imported) and a temporary file of 4 bytes
        // per voxel, so it is asked for rather than made every time.
        preview.state = .off
        backend.addItems(withTitles: ["GPU (Metal)", "CPU"])
        backend.target = self
        backend.action = #selector(backendChanged)
        // Off by default: f16 moves some labels at the borders of the structures.
        halfPrecision.state = .off
        halfPrecision.isEnabled = false
        halfPrecision.toolTip = "Executa as redes nnU-Net em f16 na GPU. Alguns voxels nas bordas das estruturas podem mudar de rótulo."
        execute.title = "Executar segmentação"
        execute.bezelStyle = .rounded
        execute.target = self
        execute.action = #selector(run)
        execute.keyEquivalent = "\r"
        execute.isEnabled = false
        cancelButton.title = "Cancelar"
        cancelButton.bezelStyle = .rounded
        cancelButton.target = self
        cancelButton.action = #selector(stop)
        cancelButton.isEnabled = false
        activity.style = .spinning
        activity.isDisplayedWhenStopped = false
        folder.target = self
        folder.action = #selector(chooseDestination)
        copySEGFolder.target = self
        copySEGFolder.action = #selector(copySavedSEGFolder)
        copySEGFolder.isEnabled = false
        reveal.target = self
        reveal.action = #selector(revealResult)
        reveal.isEnabled = false
        openReview.target = self
        openReview.action = #selector(openReviewSeries)
        openReview.isEnabled = false

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        console.isEditable = false
        console.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        console.textContainerInset = NSSize(width: 8, height: 6)
        console.isVerticallyResizable = true
        console.isHorizontallyResizable = false
        console.autoresizingMask = [.width]
        console.textContainer?.widthTracksTextView = true
        console.setAccessibilityLabel("Log da segmentação")
        scroll.documentView = console
        scroll.widthAnchor.constraint(equalToConstant: 530).isActive = true
        scroll.heightAnchor.constraint(equalToConstant: 140).isActive = true

        let backendRow = NSStackView(views: [NSTextField(labelWithString: "Backend"), backend, halfPrecision, tuneGPU])
        let buttons = NSStackView(views: [execute, installWeights, cancelButton, activity])
        let help = NSTextField(wrappingLabelWithString:
            "Se habilitada, a série de revisão recebe um sufixo com o modelo e abre após a importação. Para reabrir a revisão, clique em Abrir revisão ou pressione ⌃⇧R na TC de origem, na mesma sessão. Para a máscara editável, clique em Copiar pasta do SEG. Na TC 2D, abra Superfícies SEG… → Importar SEG…, pressione ⌘⇧G, cole o caminho e selecione seg.dcm.")
        help.widthAnchor.constraint(equalToConstant: 530).isActive = true
        let content = NSStackView(views: [
            NSTextField(wrappingLabelWithString: series),
            NSStackView(views: [NSTextField(labelWithString: "Categoria"), categories]),
            NSStackView(views: [NSTextField(labelWithString: "Modelo TC"), models]),
            NSStackView(views: [NSTextField(labelWithString: "Perfil anatômico"), profiles]),
            backendRow, preview, status, buttons, NSStackView(views: [folder, openReview]),
            NSStackView(views: [copySEGFolder, reveal]),
            NSTextField(labelWithString: "Log da segmentação"), scroll, help
        ])
        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 12
        content.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        status.widthAnchor.constraint(equalToConstant: 530).isActive = true
        window.contentView = content
    }

    required init?(coder: NSCoder) { nil }

    func windowWillClose(_ notification: Notification) { onClose() }

    func showCatalog(_ catalog: [SegmentationModel]) {
        let previousGroup = categories.titleOfSelectedItem
        let previousModel = selectedModel?.key
        self.catalog = catalog
        categories.removeAllItems()
        for model in catalog where categories.indexOfItem(withTitle: model.group) < 0 {
            categories.addItem(withTitle: model.group)
        }
        if let previousGroup { categories.selectItem(withTitle: previousGroup) }
        populateModels(selecting: previousModel)
    }

    func showModelError(_ message: String) {
        status.stringValue = message
        log(message)
    }

    @objc private func categoryChanged() {
        populateModels(selecting: nil)
    }

    private func populateModels(selecting key: String?) {
        visibleModels = catalog.filter { $0.group == categories.titleOfSelectedItem }
        models.removeAllItems()
        models.addItems(withTitles: visibleModels.map(\.title))
        if let index = visibleModels.firstIndex(where: { $0.key == key }) {
            models.selectItem(at: index)
        }
        modelChanged()
    }

    @objc private func backendChanged() {
        updateControls(busy: busy)
    }

    @objc private func profileChanged() {
        profileIndex = profiles.indexOfSelectedItem
    }

    @objc private func modelChanged() {
        updateControls(busy: busy)
        guard let model = selectedModel else { return }
        profiles.selectItem(at: model.profiles ? profileIndex : 1)
        guard !busy else { return }
        let detail = model.ready
            ? "Pesos instalados."
            : "Download estimado de \(ByteCountFormatter.string(fromByteCount: model.downloadBytes, countStyle: .decimal))."
        let profileHint = model.profiles ? "" : " Usa todas as classes do modelo."
        status.stringValue = "\(model.classes) classes disponíveis · \(detail)\(profileHint)"
    }

    private var busy = false
    private var cancelling = false

    private func updateControls(busy: Bool) {
        self.busy = busy
        categories.isEnabled = !busy && !catalog.isEmpty
        models.isEnabled = !busy && selectedModel != nil
        profiles.isEnabled = !busy && selectedModel?.profiles == true
        installWeights.isEnabled = !busy && selectedModel?.ready == false
        tuneGPU.isEnabled = !busy && usesGPU && selectedModel?.ready == true
        execute.isEnabled = !busy && selectedModel?.ready == true
        folder.isEnabled = !busy
        preview.isEnabled = !busy
        backend.isEnabled = !busy
        halfPrecision.isEnabled = !busy && offersHalfPrecision
        cancelButton.isEnabled = busy && !cancelling
        if busy { activity.startAnimation(nil) } else { activity.stopAnimation(nil) }
    }

    @objc private func installSelectedWeights() {
        guard let model = selectedModel, !model.ready else { return }
        install(model, usesGPU)
    }

    @objc private func tuneSelectedModel() {
        guard let model = selectedModel, model.ready, usesGPU else { return }
        tune(model, device)
    }

    func beginTuning() {
        diagnosticsStarted = .now
        updateControls(busy: true)
    }

    func showInstalling(_ model: SegmentationModel) {
        diagnosticsStarted = .now
        status.stringValue = "Baixando e preparando os pesos de \(model.title)…"
        log(status.stringValue)
        updateControls(busy: true)
    }

    func showWarmingUp(_ model: SegmentationModel, precision: String) {
        status.stringValue = "Ajustando GPU para \(model.title) em \(precision) com dados sintéticos…"
        log(status.stringValue)
    }

    func showRunning() {
        console.string = ""
        diagnosticsStarted = .now
        reveal.isEnabled = false
        copySEGFolder.isEnabled = false
        savedFile = nil
        openReviewAction = nil
        openReview.isEnabled = false
        let profile = selectedModel?.profiles == true ? " · \(selectedProfile.title)" : ""
        let precision = offersHalfPrecision && halfPrecision.state == .on ? " · meia precisão" : ""
        log("Iniciando \(selectedModel?.title ?? "")\(profile) · \(backend.titleOfSelectedItem ?? "")\(precision).")
        status.stringValue = "Preparando a série e executando a segmentação…"
        updateControls(busy: true)
    }

    func showEngineProgress(_ message: String) {
        guard cancelButton.isEnabled else { return }
        status.stringValue = message
        log(message)
    }

    func showImporting() {
        status.stringValue = "Importando DICOM SEG…"
        log(status.stringValue)
        cancelButton.isEnabled = false
    }

    func showFinished(_ message: String) {
        cancelling = false
        status.stringValue = message
        log(message)
        updateControls(busy: false)
    }

    func setReviewAction(_ open: @escaping () throws -> Void) {
        openReviewAction = open
        openReview.isEnabled = true
    }

    @objc private func openReviewSeries() {
        do {
            try openReviewAction?()
        } catch {
            log("O IsiX não abriu a revisão. Procure a série pelo modelo na lista do estudo.")
        }
    }

    func showSavedFile(_ file: URL) {
        savedFile = file
        reveal.isEnabled = true
        copySEGFolder.isEnabled = true
    }

    func log(_ message: String) {
        let prefix = diagnosticsStarted.map { "[\($0.duration(to: .now).components.seconds)s] " } ?? ""
        console.string += prefix + message + "\n"
        console.scrollRangeToVisible(NSRange(location: (console.string as NSString).length, length: 0))
    }

    @objc private func chooseDestination() {
        guard let window else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.message = "Escolha uma pasta de trabalho fora das pastas gerenciadas pela base do IsiX."
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            self?.destination = url
            self?.log("Pasta de saída selecionada para esta janela.")
        }
    }

    @objc private func copySavedSEGFolder() {
        guard let savedFile, FileManager.default.isReadableFile(atPath: savedFile.path) else {
            log("O arquivo SEG salvo não está disponível.")
            return
        }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        let copied = pasteboard.setString(savedFile.deletingLastPathComponent().path, forType: .string)
        log(copied
            ? "Pasta copiada. Em Importar SEG…, pressione ⌘⇧G, cole com ⌘V e selecione seg.dcm."
            : "Não foi possível copiar o caminho. Use Mostrar SEG no Finder.")
    }

    @objc private func revealResult() {
        guard let savedFile else { return }
        NSWorkspace.shared.activateFileViewerSelecting([savedFile])
    }

    @objc private func run() {
        guard let model = selectedModel, model.ready else { return }
        do {
            try start(model, selectedProfile, device)
        } catch let failure as PluginFailure {
            status.stringValue = failure.message
            log(status.stringValue)
        } catch {
            status.stringValue = "Falha ao acessar a série no IsiX."
            log(status.stringValue)
        }
    }

    @objc private func stop() {
        cancelling = true
        cancelButton.isEnabled = false
        status.stringValue = "Cancelando…"
        log(status.stringValue)
        cancel()
    }
}
