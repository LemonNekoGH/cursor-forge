import AppKit
import SwiftUI
import UniformTypeIdentifiers

@main
struct CursorForgeApp: App {
    init() {
        if CommandLine.arguments.contains("--dump-cursor-assets") {
            CursorRegistry.shared.logCursorAssets { message in
                print(message)
            }
            Foundation.exit(EXIT_SUCCESS)
        }

        guard CommandLine.arguments.contains("--check-private-symbols") else {
            return
        }

        do {
            let scale = try CursorRegistry.shared.cursorScale()
            print("Private CGS symbols loaded. Current cursor scale: \(scale)")
            Foundation.exit(EXIT_SUCCESS)
        } catch {
            fputs("\(error.localizedDescription)\n", stderr)
            Foundation.exit(EXIT_FAILURE)
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .frame(minWidth: 900, minHeight: 640)
        }
        .windowStyle(.titleBar)
    }
}

struct ContentView: View {
    @State private var selectedImage: NSImage?
    @State private var selectedImageURL: URL?
    @State private var selectedCursors: Set<CursorKind> = Set(
        CursorRegistry.shared.supportedCursors.filter {
            $0.id == "com.apple.coregraphics.Arrow" || $0.id == "com.apple.cursor.13"
        }
    )
    @State private var hotSpotX = 4.0
    @State private var hotSpotY = 4.0
    @State private var pointWidth = 24.0
    @State private var pointHeight = 24.0
    @State private var cursorScale = 1.0
    @State private var status = "Load a transparent PNG, pick cursor roles, then apply."
    @State private var isImporterPresented = false
    @State private var diagnostics: [String] = []

    private let registry = CursorRegistry.shared

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 290)
                .background(Color(nsColor: .controlBackgroundColor))

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    preview
                    controls
                    diagnosticsPanel
                    statusBar
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(24)
            }
        }
        .fileImporter(
            isPresented: $isImporterPresented,
            allowedContentTypes: [.png],
            allowsMultipleSelection: false,
            onCompletion: handleImport
        )
        .task {
            do {
                cursorScale = Double(try registry.cursorScale())
            } catch {
                status = error.localizedDescription
            }
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("CursorForge")
                .font(.system(size: 28, weight: .semibold))

            Text("Experimental macOS 26 cursor patcher")
                .font(.callout)
                .foregroundStyle(.secondary)

            Divider()
                .padding(.vertical, 4)

            Text("Cursor Roles")
                .font(.headline)

            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(registry.supportedCursors) { cursor in
                        Toggle(cursor.label, isOn: binding(for: cursor))
                            .toggleStyle(.checkbox)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Spacer(minLength: 0)

            Button("Reset Core Cursors", role: .destructive) {
                runAction {
                    try registry.resetCoreCursors()
                    status = "Core cursors reset. Some apps may need focus changes to refresh."
                }
            }
            .buttonStyle(.bordered)
        }
        .padding(22)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("System Cursor Experiment")
                .font(.system(size: 22, weight: .semibold))

            Text("Uses private CoreGraphics cursor registration. It may fail or only partially stick on Tahoe 26.")
                .foregroundStyle(.secondary)
        }
    }

    private var preview: some View {
        HStack(alignment: .center, spacing: 18) {
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color(nsColor: .textBackgroundColor))
                checkerboard
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                if let selectedImage {
                    Image(nsImage: selectedImage)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .padding(32)
                } else {
                    Image(systemName: "cursorarrow")
                        .font(.system(size: 58))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 240, height: 240)

            VStack(alignment: .leading, spacing: 12) {
                Button {
                    isImporterPresented = true
                } label: {
                    Label("Import PNG", systemImage: "square.and.arrow.down")
                }
                .buttonStyle(.borderedProminent)

                Text(selectedImageURL?.lastPathComponent ?? "No image selected")
                    .font(.callout)
                    .lineLimit(2)
                    .foregroundStyle(.secondary)

                HStack {
                    numericField("W", value: $pointWidth)
                    numericField("H", value: $pointHeight)
                }

                HStack {
                    numericField("Hot X", value: $hotSpotX)
                    numericField("Hot Y", value: $hotSpotY)
                }
            }
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Apply")
                .font(.headline)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 132), spacing: 10)], alignment: .leading, spacing: 10) {
                Button {
                    applySelectedCursors()
                } label: {
                    Label("Selected", systemImage: "cursorarrow.motionlines")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(selectedImage == nil || selectedCursors.isEmpty)

                Button {
                    applyArrowOnly()
                } label: {
                    Label("Arrow Only", systemImage: "cursorarrow")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(selectedImage == nil)

            }

            HStack(spacing: 12) {
                Text("Scale")
                    .frame(width: 42, alignment: .leading)
                Slider(value: $cursorScale, in: 0.5...4, step: 0.1)
                Text(cursorScale.formatted(.number.precision(.fractionLength(1))))
                    .monospacedDigit()
                    .frame(width: 34, alignment: .trailing)
                Button {
                    runAction {
                        try registry.setCursorScale(Float(cursorScale))
                        status = "Cursor scale set to \(cursorScale.formatted(.number.precision(.fractionLength(1))))."
                    }
                } label: {
                    Label("Set Scale", systemImage: "slider.horizontal.3")
                }
                .buttonStyle(.bordered)
            }

            Text("Diagnostics")
                .font(.headline)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], alignment: .leading, spacing: 10) {
                Button {
                    diagnostics.removeAll()
                    status = "Diagnostics cleared."
                } label: {
                    Label("Clear", systemImage: "trash")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                Button {
                    copyDiagnostics()
                } label: {
                    Label("Copy", systemImage: "doc.on.doc")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(diagnostics.isEmpty)

                Button {
                    registry.logSystemCursorNames(log: appendDiagnostic)
                    status = "Logged system cursor names."
                } label: {
                    Label("Cursor Map", systemImage: "list.bullet.rectangle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                Button {
                    registry.logCursorAssets(log: appendDiagnostic)
                    status = "Logged SkyLight CursorAsset table."
                } label: {
                    Label("CursorAsset", systemImage: "tablecells")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private var diagnosticsPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Diagnostics")
                .font(.headline)

            DiagnosticsTextView(text: diagnostics.isEmpty ? "No diagnostics yet." : diagnostics.joined(separator: "\n"))
            .frame(height: 150)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
        }
    }

    private var statusBar: some View {
        Text(status)
            .font(.callout)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
    }

    private var checkerboard: some View {
        Canvas { context, size in
            let tile = 12.0
            for x in stride(from: 0.0, to: size.width, by: tile) {
                for y in stride(from: 0.0, to: size.height, by: tile) {
                    let isDark = (Int(x / tile) + Int(y / tile)).isMultiple(of: 2)
                    context.fill(
                        Path(CGRect(x: x, y: y, width: tile, height: tile)),
                        with: .color(isDark ? Color.black.opacity(0.08) : Color.white.opacity(0.2))
                    )
                }
            }
        }
    }

    private func numericField(_ label: String, value: Binding<Double>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField(label, value: value, format: .number)
                .textFieldStyle(.roundedBorder)
                .frame(width: 86)
        }
    }

    private func binding(for cursor: CursorKind) -> Binding<Bool> {
        Binding(
            get: { selectedCursors.contains(cursor) },
            set: { isSelected in
                if isSelected {
                    selectedCursors.insert(cursor)
                } else {
                    selectedCursors.remove(cursor)
                }
            }
        )
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first, let image = NSImage(contentsOf: url) else {
                status = "Could not load the selected PNG."
                return
            }
            selectedImageURL = url
            selectedImage = image
            pointWidth = max(1, image.size.width)
            pointHeight = max(1, image.size.height)
            status = "Loaded \(url.lastPathComponent)."
        case .failure(let error):
            status = error.localizedDescription
        }
    }

    private func applySelectedCursors() {
        runAction {
            let image = try currentCGImage()
            try registry.apply(
                image: image,
                to: selectedCursors,
                hotSpot: CGPoint(x: hotSpotX, y: hotSpotY),
                pointSize: CGSize(width: pointWidth, height: pointHeight),
                log: appendDiagnostic
            )
            status = "Applied to \(selectedCursors.count) cursor role(s)."
        }
    }

    private func applyArrowOnly() {
        runAction {
            let image = try currentCGImage()
            try registry.apply(
                image: image,
                to: registry.supportedCursors[0],
                hotSpot: CGPoint(x: hotSpotX, y: hotSpotY),
                pointSize: CGSize(width: pointWidth, height: pointHeight),
                log: appendDiagnostic
            )
            status = "Applied to Arrow. Move focus between apps if the cursor does not refresh."
        }
    }

    private func currentCGImage() throws -> CGImage {
        guard let selectedImage else {
            throw CursorRegistryError.invalidImage
        }
        return try selectedImage.cgImageForCursor()
    }

    private func runAction(_ action: () throws -> Void) {
        do {
            try action()
        } catch {
            appendDiagnostic("ERROR \(error.localizedDescription)")
            status = error.localizedDescription
        }
    }

    private func appendDiagnostic(_ message: String) {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        diagnostics.append("[\(formatter.string(from: Date()))] \(message)")
        print("[CursorForge] \(message)")
    }

    private func copyDiagnostics() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(diagnostics.joined(separator: "\n"), forType: .string)
        status = "Diagnostics copied to clipboard."
    }
}
