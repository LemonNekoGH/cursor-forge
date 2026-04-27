import AppKit
import ApplicationServices
import Darwin
import Foundation

struct CursorKind: Identifiable, Hashable {
    let id: String
    let label: String
    let defaultHotSpot: CGPoint
}

enum CursorRegistryError: LocalizedError {
    case missingSymbol(String)
    case invalidImage
    case registrationFailed(identifier: String, code: Int32)
    case activationFailed(identifier: String, code: Int32)
    case imageProbeFailed(identifier: String)
    case resetFailed(code: Int32)
    case scaleFailed(code: Int32)

    var errorDescription: String? {
        switch self {
        case .missingSymbol(let name):
            return "Missing private CoreGraphics symbol: \(name)"
        case .invalidImage:
            return "Could not convert the selected image to a CGImage."
        case .registrationFailed(let identifier, let code):
            return "Failed to register \(identifier). CGError \(code)."
        case .activationFailed(let identifier, let code):
            return "Registered \(identifier), but failed to activate it. CGError \(code)."
        case .imageProbeFailed(let identifier):
            return "Could not read registered cursor image for \(identifier)."
        case .resetFailed(let code):
            return "Failed to reset core cursors. CGError \(code)."
        case .scaleFailed(let code):
            return "Failed to change cursor scale. CGError \(code)."
        }
    }
}

final class CursorRegistry: @unchecked Sendable {
    static let shared = CursorRegistry()
    private static let successCode: Int32 = 0

    let supportedCursors: [CursorKind] = [
        CursorKind(id: "com.apple.coregraphics.Arrow", label: "Arrow", defaultHotSpot: CGPoint(x: 4, y: 4)),
        CursorKind(id: "com.apple.coregraphics.ArrowCtx", label: "Arrow Context", defaultHotSpot: CGPoint(x: 4, y: 4)),
        CursorKind(id: "com.apple.coregraphics.ArrowS", label: "Arrow Small", defaultHotSpot: CGPoint(x: 4, y: 4)),
        CursorKind(id: "com.apple.coregraphics.IBeam", label: "I-Beam", defaultHotSpot: CGPoint(x: 8, y: 8)),
        CursorKind(id: "com.apple.coregraphics.IBeamXOR", label: "I-Beam XOR", defaultHotSpot: CGPoint(x: 8, y: 8)),
        CursorKind(id: "com.apple.coregraphics.Wait", label: "Wait", defaultHotSpot: CGPoint(x: 8, y: 8)),
        CursorKind(id: "com.apple.coregraphics.Copy", label: "Copy", defaultHotSpot: CGPoint(x: 4, y: 4)),
        CursorKind(id: "com.apple.coregraphics.Alias", label: "Alias", defaultHotSpot: CGPoint(x: 4, y: 4)),
        CursorKind(id: "com.apple.coregraphics.Move", label: "Move", defaultHotSpot: CGPoint(x: 8, y: 8)),
        CursorKind(id: "com.apple.cursor.13", label: "Pointing Hand", defaultHotSpot: CGPoint(x: 6, y: 2)),
        CursorKind(id: "com.apple.cursor.11", label: "Closed Hand", defaultHotSpot: CGPoint(x: 8, y: 8)),
        CursorKind(id: "com.apple.cursor.12", label: "Open Hand", defaultHotSpot: CGPoint(x: 8, y: 8)),
        CursorKind(id: "com.apple.cursor.3", label: "Forbidden", defaultHotSpot: CGPoint(x: 8, y: 8)),
        CursorKind(id: "com.apple.cursor.7", label: "Crosshair", defaultHotSpot: CGPoint(x: 8, y: 8)),
        CursorKind(id: "com.apple.cursor.42", label: "Zoom In", defaultHotSpot: CGPoint(x: 8, y: 8)),
        CursorKind(id: "com.apple.cursor.43", label: "Zoom Out", defaultHotSpot: CGPoint(x: 8, y: 8))
    ]

    private typealias CGSMainConnectionIDFunction = @convention(c) () -> Int32
    private typealias CGSRegisterCursorWithImagesFunction = @convention(c) (
        Int32,
        UnsafeMutablePointer<CChar>,
        Bool,
        Bool,
        CGSize,
        CGPoint,
        UInt,
        CGFloat,
        CFArray,
        UnsafeMutablePointer<Int32>
    ) -> Int32
    private typealias CGSSetCursorScaleFunction = @convention(c) (Int32, Float) -> Int32
    private typealias CGSGetCursorScaleFunction = @convention(c) (Int32, UnsafeMutablePointer<Float>) -> Int32
    private typealias CGSSetRegisteredCursorFunction = @convention(c) (
        Int32,
        UnsafeMutablePointer<CChar>,
        UnsafeMutablePointer<Int32>
    ) -> Int32
    private typealias CGSCreateRegisteredCursorImageFunction = @convention(c) (
        Int32,
        UnsafeMutablePointer<CChar>,
        UnsafeMutablePointer<CGPoint>
    ) -> Unmanaged<CGImage>?
    private typealias CGSRemoveRegisteredCursorFunction = @convention(c) (
        Int32,
        UnsafeMutablePointer<CChar>,
        Bool
    ) -> Int32
    private typealias CGSSetDockCursorOverrideFunction = @convention(c) (Int32, Bool) -> Void
    private typealias CGSSetSystemDefinedCursorFunction = @convention(c) (Int32, Int32) -> Int32
    private typealias CGSSetSystemDefinedCursorWithSeedFunction = @convention(c) (
        Int32,
        Int32,
        UnsafeMutablePointer<Int32>
    ) -> Void
    private typealias CGSCursorNameForSystemCursorFunction = @convention(c) (Int32) -> UnsafeMutablePointer<CChar>?
    private typealias CGSGetRegisteredCursorDataSizeFunction = @convention(c) (
        Int32,
        UnsafeMutablePointer<CChar>,
        UnsafeMutablePointer<Int>
    ) -> Int32
    private typealias CGSCurrentCursorSeedFunction = @convention(c) () -> Int32
    private typealias CoreCursorUnregisterAllFunction = @convention(c) (Int32) -> Int32
    private typealias CoreCursorSetFunction = @convention(c) (Int32, Int32) -> Int32
    private typealias CoreCursorSetAndReturnSeedFunction = @convention(c) (
        Int32,
        Int32,
        UnsafeMutablePointer<Int32>
    ) -> Int32

    private let handle: UnsafeMutableRawPointer?
    private let mainConnectionID: CGSMainConnectionIDFunction
    private let registerCursorWithImages: CGSRegisterCursorWithImagesFunction
    private let setCursorScaleFunction: CGSSetCursorScaleFunction
    private let getCursorScaleFunction: CGSGetCursorScaleFunction
    private let setRegisteredCursor: CGSSetRegisteredCursorFunction
    private let createRegisteredCursorImage: CGSCreateRegisteredCursorImageFunction
    private let removeRegisteredCursor: CGSRemoveRegisteredCursorFunction
    private let setDockCursorOverride: CGSSetDockCursorOverrideFunction
    private let setSystemDefinedCursor: CGSSetSystemDefinedCursorFunction
    private let setSystemDefinedCursorWithSeed: CGSSetSystemDefinedCursorWithSeedFunction
    private let cursorNameForSystemCursor: CGSCursorNameForSystemCursorFunction
    private let getRegisteredCursorDataSize: CGSGetRegisteredCursorDataSizeFunction
    private let currentCursorSeed: CGSCurrentCursorSeedFunction
    private let coreCursorUnregisterAll: CoreCursorUnregisterAllFunction
    private let coreCursorSet: CoreCursorSetFunction
    private let coreCursorSetAndReturnSeed: CoreCursorSetAndReturnSeedFunction

    private init() {
        handle = dlopen(
            "/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices",
            RTLD_NOW
        )

        do {
            mainConnectionID = try Self.load("CGSMainConnectionID", handle: handle)
            registerCursorWithImages = try Self.load("CGSRegisterCursorWithImages", handle: handle)
            setCursorScaleFunction = try Self.load("CGSSetCursorScale", handle: handle)
            getCursorScaleFunction = try Self.load("CGSGetCursorScale", handle: handle)
            setRegisteredCursor = try Self.load("CGSSetRegisteredCursor", handle: handle)
            createRegisteredCursorImage = try Self.load("CGSCreateRegisteredCursorImage", handle: handle)
            removeRegisteredCursor = try Self.load("CGSRemoveRegisteredCursor", handle: handle)
            setDockCursorOverride = try Self.load("CGSSetDockCursorOverride", handle: handle)
            setSystemDefinedCursor = try Self.load("CGSSetSystemDefinedCursor", handle: handle)
            setSystemDefinedCursorWithSeed = try Self.load("CGSSetSystemDefinedCursorWithSeed", handle: handle)
            cursorNameForSystemCursor = try Self.load("CGSCursorNameForSystemCursor", handle: handle)
            getRegisteredCursorDataSize = try Self.load("CGSGetRegisteredCursorDataSize", handle: handle)
            currentCursorSeed = try Self.load("CGSCurrentCursorSeed", handle: handle)
            coreCursorUnregisterAll = try Self.load("CoreCursorUnregisterAll", handle: handle)
            coreCursorSet = try Self.load("CoreCursorSet", handle: handle)
            coreCursorSetAndReturnSeed = try Self.load("CoreCursorSetAndReturnSeed", handle: handle)
        } catch {
            fatalError(error.localizedDescription)
        }
    }

    deinit {
        if let handle {
            dlclose(handle)
        }
    }

    func apply(
        image: CGImage,
        to cursor: CursorKind,
        hotSpot: CGPoint,
        pointSize: CGSize,
        log: ((String) -> Void)? = nil
    ) throws {
        let aliases = aliasIdentifiers(for: cursor.id)
        if aliases.count > 1 {
            log?("Alias sweep for \(cursor.label): \(aliases.joined(separator: ", "))")
            var succeeded = false
            var failures: [String] = []

            for alias in aliases {
                let aliasCursor = CursorKind(
                    id: alias,
                    label: alias == cursor.id ? cursor.label : "\(cursor.label) alias",
                    defaultHotSpot: cursor.defaultHotSpot
                )

                do {
                    try applySingle(image: image, to: aliasCursor, hotSpot: hotSpot, pointSize: pointSize, log: log)
                    succeeded = true
                } catch {
                    failures.append(alias)
                    log?("Alias \(alias) failed: \(error.localizedDescription)")
                }
            }

            guard succeeded else {
                throw CursorRegistryError.registrationFailed(identifier: cursor.id, code: -1)
            }

            if !failures.isEmpty {
                log?("Alias sweep had \(failures.count) failed registration(s): \(failures.joined(separator: ", "))")
            }
            return
        }

        try applySingle(image: image, to: cursor, hotSpot: hotSpot, pointSize: pointSize, log: log)
    }

    private func applySingle(
        image: CGImage,
        to cursor: CursorKind,
        hotSpot: CGPoint,
        pointSize: CGSize,
        log: ((String) -> Void)? = nil
    ) throws {
        let images = [image] as CFArray
        var seed: Int32 = 0
        var name = Array(cursor.id.utf8CString)

        log?("Register \(cursor.label) as \(cursor.id)")
        log?("imagePixels=\(image.width)x\(image.height) pointSize=\(format(pointSize)) hotSpot=\(format(hotSpot))")
        log?("cursorSeed.before=\(currentCursorSeed())")
        log?("Pre-remove probe:")
        try? probeRegistration(cursor, log: log)
        try? probeRegisteredImage(cursor, log: log)
        remove(cursor, log: log)
        log?("Post-remove probe:")
        try? probeRegistration(cursor, log: log)
        try? probeRegisteredImage(cursor, log: log)

        let errorCode = name.withUnsafeMutableBufferPointer { buffer in
            registerCursorWithImages(
                mainConnectionID(),
                buffer.baseAddress!,
                true,
                true,
                pointSize,
                hotSpot,
                1,
                0,
                images,
                &seed
            )
        }

        log?("CGSRegisterCursorWithImages code=\(errorCode) seed=\(seed)")

        guard errorCode == Self.successCode else {
            throw CursorRegistryError.registrationFailed(identifier: cursor.id, code: errorCode)
        }

        try probeRegistration(cursor, log: log)
        try probeRegisteredImage(cursor, log: log)
        try activate(cursor, log: log)
        try refreshCursorServer(log: log)
        log?("cursorSeed.after=\(currentCursorSeed())")
    }

    func apply(
        image: CGImage,
        to cursors: Set<CursorKind>,
        hotSpot: CGPoint,
        pointSize: CGSize,
        log: ((String) -> Void)? = nil
    ) throws {
        prepareForApply(cursors: cursors, log: log)
        for cursor in cursors {
            try apply(image: image, to: cursor, hotSpot: hotSpot, pointSize: pointSize, log: log)
        }
    }

    func cursorScale() throws -> Float {
        var value: Float = 1
        let errorCode = getCursorScaleFunction(mainConnectionID(), &value)
        guard errorCode == Self.successCode else {
            throw CursorRegistryError.scaleFailed(code: errorCode)
        }
        return value
    }

    func setCursorScale(_ scale: Float) throws {
        let clampedScale = min(max(scale, 0.5), 16)
        let errorCode = setCursorScaleFunction(mainConnectionID(), clampedScale)
        guard errorCode == Self.successCode else {
            throw CursorRegistryError.scaleFailed(code: errorCode)
        }
    }

    func activate(_ cursor: CursorKind, log: ((String) -> Void)? = nil) throws {
        var seed: Int32 = 0
        var name = Array(cursor.id.utf8CString)

        log?("Activate \(cursor.id)")
        let errorCode = name.withUnsafeMutableBufferPointer { buffer in
            setRegisteredCursor(mainConnectionID(), buffer.baseAddress!, &seed)
        }

        log?("CGSSetRegisteredCursor code=\(errorCode) seed=\(seed)")

        guard errorCode == Self.successCode else {
            throw CursorRegistryError.activationFailed(identifier: cursor.id, code: errorCode)
        }

        if let coreCursorID = coreCursorID(for: cursor.id) {
            let coreErrorCode = coreCursorSet(mainConnectionID(), coreCursorID)
            log?("CoreCursorSet(\(coreCursorID)) code=\(coreErrorCode)")

            var coreSeed: Int32 = -1
            let coreSeedErrorCode = coreCursorSetAndReturnSeed(mainConnectionID(), coreCursorID, &coreSeed)
            log?("CoreCursorSetAndReturnSeed(\(coreCursorID)) code=\(coreSeedErrorCode) seed=\(coreSeed)")
        }

        if let systemCursorID = systemCursorID(for: cursor.id) {
            let systemErrorCode = setSystemDefinedCursor(mainConnectionID(), systemCursorID)
            log?("CGSSetSystemDefinedCursor(\(systemCursorID)) code=\(systemErrorCode)")

            var systemSeed: Int32 = -1
            setSystemDefinedCursorWithSeed(mainConnectionID(), systemCursorID, &systemSeed)
            log?("CGSSetSystemDefinedCursorWithSeed(\(systemCursorID)) seed=\(systemSeed)")
        }

        setDockCursorOverride(mainConnectionID(), false)
        log?("CGSSetDockCursorOverride(false)")
    }

    func refreshCursorServer(log: ((String) -> Void)? = nil) throws {
        let currentScale = try cursorScale()
        let nudgeScale = min(currentScale + 0.01, 16)
        log?("Refresh scale current=\(currentScale) nudge=\(nudgeScale)")
        try setCursorScale(nudgeScale)
        try setCursorScale(currentScale)
    }

    func probeRegistration(_ cursor: CursorKind, log: ((String) -> Void)? = nil) throws {
        var size = 0
        var name = Array(cursor.id.utf8CString)
        let errorCode = name.withUnsafeMutableBufferPointer { buffer in
            getRegisteredCursorDataSize(mainConnectionID(), buffer.baseAddress!, &size)
        }

        log?("CGSGetRegisteredCursorDataSize code=\(errorCode) size=\(size)")
    }

    func probeRegisteredImage(_ cursor: CursorKind, log: ((String) -> Void)? = nil) throws {
        var hotSpot = CGPoint.zero
        var name = Array(cursor.id.utf8CString)
        let image = name.withUnsafeMutableBufferPointer { buffer in
            createRegisteredCursorImage(mainConnectionID(), buffer.baseAddress!, &hotSpot)?.takeRetainedValue()
        }

        guard let image else {
            throw CursorRegistryError.imageProbeFailed(identifier: cursor.id)
        }

        log?("CGSCreateRegisteredCursorImage pixels=\(image.width)x\(image.height) hotSpot=\(format(hotSpot))")
    }

    func remove(_ cursor: CursorKind, log: ((String) -> Void)? = nil) {
        var name = Array(cursor.id.utf8CString)
        let errorCode = name.withUnsafeMutableBufferPointer { buffer in
            removeRegisteredCursor(mainConnectionID(), buffer.baseAddress!, false)
        }

        log?("CGSRemoveRegisteredCursor(\(cursor.id), false) code=\(errorCode)")
    }

    func resetCoreCursors() throws {
        let errorCode = coreCursorUnregisterAll(mainConnectionID())
        guard errorCode == Self.successCode else {
            throw CursorRegistryError.resetFailed(code: errorCode)
        }

        for cursorID in 0...64 {
            _ = coreCursorSet(mainConnectionID(), Int32(cursorID))
        }
    }

    func prepareForApply(cursors: Set<CursorKind>, log: ((String) -> Void)? = nil) {
        guard cursors.contains(where: { coreCursorID(for: $0.id) != nil }) else {
            return
        }

        let unregisterErrorCode = coreCursorUnregisterAll(mainConnectionID())
        log?("CoreCursorUnregisterAll() code=\(unregisterErrorCode)")

        guard unregisterErrorCode == Self.successCode else {
            return
        }

        for cursorID in 0..<45 {
            let setErrorCode = coreCursorSet(mainConnectionID(), Int32(cursorID))
            if setErrorCode != Self.successCode {
                log?("CoreCursorSet(\(cursorID)) reset code=\(setErrorCode)")
            }
        }
        log?("Core cursor reset sweep complete 0..<45")
    }

    func logSystemCursorNames(log: (String) -> Void) {
        log("System cursor name map")
        for cursorID in 0...80 {
            guard let namePointer = cursorNameForSystemCursor(Int32(cursorID)) else {
                continue
            }

            let name = String(cString: namePointer)
            guard !name.isEmpty else {
                continue
            }

            log("\(cursorID): \(name)")
        }
        log("Arrow aliases: \(aliasIdentifiers(for: "com.apple.coregraphics.Arrow").joined(separator: ", "))")
        log("I-Beam aliases: \(aliasIdentifiers(for: "com.apple.coregraphics.IBeam").joined(separator: ", "))")
    }

    func logCursorAssets(log: (String) -> Void) {
        let assetPaths = [
            "/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/Resources/CursorAsset",
            "/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/Resources/CursorAsset_base"
        ]

        for path in assetPaths {
            log("CursorAsset inspect \(URL(fileURLWithPath: path).lastPathComponent)")
            guard let assetHandle = dlopen(path, RTLD_NOW) else {
                log("dlopen failed: \(String(cString: dlerror()))")
                continue
            }
            defer {
                dlclose(assetHandle)
            }

            guard let table = dlsym(assetHandle, "cursors") else {
                log("dlsym(cursors) missing")
                continue
            }

            for index in 0..<64 {
                let entry = table.advanced(by: index * 16)
                let cursorID = entry.load(as: UInt64.self)
                let descriptorAddress = entry.advanced(by: 8).load(as: UInt.self)
                if cursorID == 0 && descriptorAddress == 0 {
                    break
                }

                guard let descriptor = UnsafeRawPointer(bitPattern: descriptorAddress) else {
                    log("cursorAsset[\(index)] id=\(cursorID) descriptor=nil")
                    continue
                }

                let pointWidth = descriptor.load(fromByteOffset: 0, as: Double.self)
                let pointHeight = descriptor.load(fromByteOffset: 8, as: Double.self)
                let hotSpotX = descriptor.load(fromByteOffset: 16, as: Double.self)
                let hotSpotY = descriptor.load(fromByteOffset: 24, as: Double.self)
                let frameCount = descriptor.load(fromByteOffset: 32, as: UInt64.self)
                let frameDuration = descriptor.load(fromByteOffset: 40, as: Float.self)
                let repCount = descriptor.load(fromByteOffset: 48, as: UInt64.self)
                log(
                    "cursorAsset id=\(cursorID) point=\(format(CGSize(width: pointWidth, height: pointHeight))) hotSpot=\(format(CGPoint(x: hotSpotX, y: hotSpotY))) frames=\(frameCount) frameDuration=\(String(format: "%.5f", frameDuration)) reps=\(repCount)"
                )

                for repIndex in 0..<min(Int(repCount), 8) {
                    let repAddress = descriptor.advanced(by: 56 + repIndex * 8).load(as: UInt.self)
                    guard let rep = UnsafeRawPointer(bitPattern: repAddress) else {
                        log("  rep\(repIndex) nil")
                        continue
                    }

                    let pixelWidth = rep.load(fromByteOffset: 0, as: UInt64.self)
                    let pixelHeight = rep.load(fromByteOffset: 8, as: UInt64.self)
                    let repHotSpotX = rep.load(fromByteOffset: 16, as: Double.self)
                    let repHotSpotY = rep.load(fromByteOffset: 24, as: Double.self)
                    log(
                        "  rep\(repIndex) pixels=\(pixelWidth)x\(pixelHeight) repHotSpot=\(format(CGPoint(x: repHotSpotX, y: repHotSpotY)))"
                    )
                }
            }
        }
    }

    private static func load<T>(_ symbol: String, handle: UnsafeMutableRawPointer?) throws -> T {
        guard let pointer = dlsym(handle, symbol) ?? dlsym(UnsafeMutableRawPointer(bitPattern: -2), symbol) else {
            throw CursorRegistryError.missingSymbol(symbol)
        }
        return unsafeBitCast(pointer, to: T.self)
    }

    private func format(_ point: CGPoint) -> String {
        "(\(String(format: "%.1f", point.x)), \(String(format: "%.1f", point.y)))"
    }

    private func format(_ size: CGSize) -> String {
        "\(String(format: "%.1f", size.width))x\(String(format: "%.1f", size.height))"
    }

    private func coreCursorID(for identifier: String) -> Int32? {
        guard identifier.hasPrefix("com.apple.cursor."),
              let id = Int32(identifier.split(separator: ".").last ?? "") else {
            return nil
        }

        return id
    }

    private func systemCursorID(
        for identifier: String,
        nameForSystemCursor: CGSCursorNameForSystemCursorFunction? = nil
    ) -> Int32? {
        let nameForSystemCursor = nameForSystemCursor ?? cursorNameForSystemCursor
        for cursorID in 0...80 {
            guard let namePointer = nameForSystemCursor(Int32(cursorID)) else {
                continue
            }

            if String(cString: namePointer) == identifier {
                return Int32(cursorID)
            }
        }

        return nil
    }

    private func aliasIdentifiers(for identifier: String) -> [String] {
        var aliases: [String]
        if identifier == "com.apple.coregraphics.Arrow"
            || identifier == "com.apple.coregraphics.ArrowCtx"
            || identifier == "com.apple.coregraphics.ArrowS" {
            aliases = [
                "com.apple.coregraphics.Arrow",
                "com.apple.coregraphics.ArrowCtx",
                "com.apple.coregraphics.ArrowS"
            ]
            appendSystemCursorNames(containing: "arrow", to: &aliases)
        } else if identifier == "com.apple.coregraphics.IBeam"
            || identifier == "com.apple.coregraphics.IBeamXOR" {
            aliases = [
                "com.apple.coregraphics.IBeam",
                "com.apple.coregraphics.IBeamXOR"
            ]
            appendSystemCursorNames(containing: "ibeam", to: &aliases)
        } else {
            aliases = [identifier]
        }

        return aliases
    }

    private func appendSystemCursorNames(containing needle: String, to aliases: inout [String]) {
        for cursorID in 0..<128 {
            guard let namePointer = cursorNameForSystemCursor(Int32(cursorID)) else {
                continue
            }

            let name = String(cString: namePointer)
            guard !name.isEmpty,
                  name.range(of: needle, options: .caseInsensitive) != nil,
                  !aliases.contains(name) else {
                continue
            }

            aliases.append(name)
        }
    }

}

extension NSImage {
    func cgImageForCursor() throws -> CGImage {
        var proposedRect = CGRect(origin: .zero, size: size)
        guard let image = cgImage(forProposedRect: &proposedRect, context: nil, hints: nil) else {
            throw CursorRegistryError.invalidImage
        }
        return image
    }
}
