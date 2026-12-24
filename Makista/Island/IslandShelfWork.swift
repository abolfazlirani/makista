import AppKit
import CoreImage
import ImageIO
import PDFKit
import UniformTypeIdentifiers
import Vision

/// What the Shelf can make out of files. Every result is a new file; the originals are only read.
enum IslandShelfWork {
    enum Problem: Error { case notAPicture(String), noSubject(String), nothingUsable, locked, noFormat, failed(String) }

    /// Makes room for a new file without ever touching one that is there.
    static func free(_ name: String, _ ending: String, in folder: URL) -> URL {
        var url = folder.appending(path: "\(name).\(ending)"), n = 2
        while FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) { url = folder.appending(path: "\(name) \(n).\(ending)"); n += 1 }
        return url
    }
    private static func stem(_ url: URL) -> String { url.deletingPathExtension().lastPathComponent }

    static func isPicture(_ url: URL) -> Bool { type(url)?.conforms(to: .image) ?? false }
    static func isPDF(_ url: URL) -> Bool { type(url)?.conforms(to: .pdf) ?? false }
    private static func type(_ url: URL) -> UTType? { UTType(filenameExtension: url.pathExtension) }

    // MARK: Pictures

    static func ending(_ format: IslandImageFormat) -> String { format == .jpeg ? "jpg" : format.rawValue }
    private static func identifier(_ format: IslandImageFormat) -> CFString {
        switch format {
        case .png: UTType.png.identifier as CFString
        case .jpeg: UTType.jpeg.identifier as CFString
        case .heic: UTType.heic.identifier as CFString
        case .tiff: UTType.tiff.identifier as CFString
        }
    }

    static func convert(_ url: URL, to format: IslandImageFormat, quality: Double, folder: URL) throws -> URL {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 0,
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw Problem.notAPicture(url.lastPathComponent) }
        let about = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        // What the camera notes down, such as the date and the turn, is kept; the place where the picture was taken is left out.
        var kept: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: quality]
        if let turn = about?[kCGImagePropertyOrientation] { kept[kCGImagePropertyOrientation] = turn }
        if let dots = about?[kCGImagePropertyDPIWidth] { kept[kCGImagePropertyDPIWidth] = dots; kept[kCGImagePropertyDPIHeight] = about?[kCGImagePropertyDPIHeight] ?? dots }
        kept[kCGImagePropertyExifDictionary] = about?[kCGImagePropertyExifDictionary]
        // The rest of this list describes how the old file was stored.
        let words = [kCGImagePropertyTIFFMake, kCGImagePropertyTIFFModel, kCGImagePropertyTIFFSoftware, kCGImagePropertyTIFFDateTime, kCGImagePropertyTIFFArtist, kCGImagePropertyTIFFCopyright, kCGImagePropertyTIFFImageDescription]
        if let tiff = about?[kCGImagePropertyTIFFDictionary] as? [CFString: Any] { kept[kCGImagePropertyTIFFDictionary] = tiff.filter { words.contains($0.key) } }
        return try write(format == .jpeg ? flat(image) : image, format, kept, free(stem(url), ending(format), in: folder))
    }

    /// JPEG has no see-through parts, and they would turn black.
    private static func flat(_ image: CGImage) -> CGImage {
        guard ![.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo),
              let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: image.colorSpace?.model == .rgb ? image.colorSpace ?? CGColorSpaceCreateDeviceRGB() : CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return image }
        let area = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.setFillColor(CGColor(gray: 1, alpha: 1)); context.fill(area); context.draw(image, in: area)
        return context.makeImage() ?? image
    }

    private static func write(_ image: CGImage, _ format: IslandImageFormat, _ options: [CFString: Any], _ url: URL) throws -> URL {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, identifier(format), 1, nil) else { throw Problem.noFormat }
        CGImageDestinationAddImage(destination, image, options as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { try? FileManager.default.removeItem(at: url); throw Problem.noFormat }
        return url
    }

    /// Finds what stands in front, on this Mac, and leaves the rest see-through.
    static func removeBackground(_ url: URL, folder: URL) throws -> URL {
        guard let picture = CIImage(contentsOf: url, options: [.applyOrientationProperty: true]) else { throw Problem.notAPicture(url.lastPathComponent) }
        let handler = VNImageRequestHandler(ciImage: picture), request = VNGenerateForegroundInstanceMaskRequest()
        do { try handler.perform([request]) } catch { throw Problem.failed(error.localizedDescription) }
        guard let found = request.results?.first, !found.allInstances.isEmpty else { throw Problem.noSubject(url.lastPathComponent) }
        let cut = CIImage(cvPixelBuffer: try found.generateMaskedImage(ofInstances: found.allInstances, from: handler, croppedToInstancesExtent: false))
        guard let image = CIContext().createCGImage(cut, from: cut.extent, format: .RGBA8, colorSpace: picture.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)) else { throw Problem.noFormat }
        return try write(image, .png, [:], free(stem(url) + "-cutout", "png", in: folder))
    }

    // MARK: PDF and archives

    /// Pictures and PDFs, one after another, in the order they lie on the shelf. Also names the files that could not be used.
    static func makePDF(_ urls: [URL], name: String = "Pages", folder: URL) throws -> (URL, [String]) {
        let result = PDFDocument()
        var skipped: [String] = [], isLocked = false
        for url in urls {
            let before = result.pageCount
            if isPDF(url), let document = PDFDocument(url: url) {
                if document.isLocked { isLocked = true; skipped.append(url.lastPathComponent); continue }
                for i in 0..<document.pageCount { if let page = document.page(at: i)?.copy() as? PDFPage { result.insert(page, at: result.pageCount) } }
            } else if isPicture(url), let image = NSImage(contentsOf: url), let page = PDFPage(image: image) { result.insert(page, at: result.pageCount) }
            if result.pageCount == before { skipped.append(url.lastPathComponent) }
        }
        guard result.pageCount > 0 else { throw isLocked ? Problem.locked : .nothingUsable }
        let target = free(urls.count == 1 ? stem(urls[0]) : name, "pdf", in: folder)
        guard result.write(to: target) else { throw Problem.noFormat }
        return (target, skipped)
    }

    #if APPSTORE
    /// Copies go into a folder of their own first, which costs no space on a Mac's disk. macOS itself packs that folder.
    static func compress(_ urls: [URL], name: String = "Archive", folder: URL) async throws -> URL {
        let files = FileManager.default, room = files.temporaryDirectory.appending(path: "makista-zip-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? files.removeItem(at: room) }
        let title = urls.count == 1 ? stem(urls[0]) : name
        do {
            return try await offMain {
                let files = FileManager.default, stage = room.appending(path: title, directoryHint: .isDirectory)
                try files.createDirectory(at: stage, withIntermediateDirectories: true)
                for url in urls {
                    let ending = url.pathExtension
                    var target = stage.appending(path: url.lastPathComponent), n = 2
                    while files.fileExists(atPath: target.path(percentEncoded: false)) { target = stage.appending(path: "\(stem(url)) \(n)" + (ending.isEmpty ? "" : "." + ending)); n += 1 }
                    try files.copyItem(at: url, to: target)
                }
                var problem: NSError?, result = Result<URL, any Error>.failure(Problem.noFormat)
                NSFileCoordinator().coordinate(readingItemAt: stage, options: .forUploading, error: &problem) { packed in
                    // The archive is gone when this block ends. It is put in place under a name nobody has taken.
                    result = Result { let target = free(title, "zip", in: folder); try files.copyItem(at: packed, to: target); return target }
                }
                if let problem { throw problem }
                return try result.get()
            }
        } catch { throw error as? Problem ?? Problem.failed(error.localizedDescription) }
    }
    #else
    /// Copies go into a folder of their own first, which costs no space on a Mac's disk, and that folder is packed.
    static func compress(_ urls: [URL], name: String = "Archive", folder: URL, timeout: TimeInterval = 86_400) async throws -> URL {
        let files = FileManager.default, stage = files.temporaryDirectory.appending(path: "makista-zip-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? files.removeItem(at: stage) }
        do {
            try await offMain {
                let files = FileManager.default
                try files.createDirectory(at: stage, withIntermediateDirectories: true)
                for url in urls {
                    var target = stage.appending(path: url.lastPathComponent), n = 2
                    while files.fileExists(atPath: target.path(percentEncoded: false)) {
                        let ending = url.pathExtension
                        target = stage.appending(path: "\(stem(url)) \(n)" + (ending.isEmpty ? "" : "." + ending)); n += 1
                    }
                    try files.copyItem(at: url, to: target)
                }
            }
        } catch { throw Problem.failed(error.localizedDescription) }
        let target = free(urls.count == 1 ? stem(urls[0]) : name, "zip", in: folder)
        // No --rsrc: archives stay free of the "._" files that puzzle people on other systems.
        do {
            let out = try await ToolRunner.run("/usr/bin/ditto", ["-c", "-k", "--norsrc", "--noextattr", stage.path(percentEncoded: false), target.path(percentEncoded: false)], timeout: timeout)
            guard out.status == 0 else { throw Problem.failed(out.errors) }
        } catch {
            // Half an archive looks like a finished one.
            try? files.removeItem(at: target)
            throw error
        }
        return target
    }
    #endif
}

extension IslandShelfWork.Problem {
    @MainActor var text: String {
        switch self {
        case .notAPicture(let name): t("\(name) isn’t a picture Makista can read.", "\(name) تصویری نیست که مکیستا بتواند بخواند.")
        case .noSubject(let name): t("Nothing stands out from the background in \(name).", "در \(name) چیزی از پس‌زمینه جدا دیده نشد.")
        case .nothingUsable: t("Only pictures and PDFs can go into a PDF.", "فقط تصویر و PDF را می‌شود در PDF گذاشت.")
        case .locked: t("A PDF with a password can’t be used. Save a copy without it first.", "از PDF رمزدار نمی‌شود استفاده کرد. اول نسخه‌ای بدون رمز از آن ذخیره کنید.")
        case .noFormat: t("The new file couldn’t be written.", "فایل تازه نوشته نشد.")
        case .failed(let reason): t("That didn’t work: \(reason)", "انجام نشد: \(reason)")
        }
    }
}

extension IslandShelfWork {
    @MainActor static func text(_ error: any Error) -> String {
        (error as? Problem)?.text ?? Problem.failed((error as? DataProblem)?.title ?? error.localizedDescription).text
    }
    @MainActor static func leftOut(_ names: [String]) -> String {
        let names = names.joined(separator: t(", ", "، "))
        return t("Left out: \(names)", "این‌ها جا ماندند: \(names)")
    }
}
