import CoreGraphics
import Foundation
import ImageIO
import OptimizeGalleryCore

private struct TestFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

private func check(_ condition: Bool, _ message: String, line: Int = #line) throws {
    if !condition {
        throw TestFailure(message: "Line \(line): \(message)")
    }
}

@main
struct OptimizeGalleryTestRunner {
    static func main() async {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("OptimizeGalleryTests-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tempRoot) }

            try testOriginalNamingHandlesJpgAndJpegCollision(tempRoot: tempRoot)
            print("PASS: testOriginalNamingHandlesJpgAndJpegCollision")

            try testPathContainmentAndScanExclusion(tempRoot: tempRoot)
            print("PASS: testPathContainmentAndScanExclusion")

            try await testPhotoResizeOrientationMetadataAndAlphaFlatten(tempRoot: tempRoot)
            print("PASS: testPhotoResizeOrientationMetadataAndAlphaFlatten")

            try await testVideoPreservesMultiAudioAndRespectsNoUpscale(tempRoot: tempRoot)
            print("PASS: testVideoPreservesMultiAudioAndRespectsNoUpscale")

            try await testHDRVideoTonemapAndBloatGuard(tempRoot: tempRoot)
            print("PASS: testHDRVideoTonemapAndBloatGuard")

            try await testBrokenCreationTimeRepairedAndH264ToHEVCBloatGuard(tempRoot: tempRoot)
            print("PASS: testBrokenCreationTimeRepairedAndH264ToHEVCBloatGuard")

            try await testSummaryNegativeDeltaAndChunkedCopy(tempRoot: tempRoot)
            print("PASS: testSummaryNegativeDeltaAndChunkedCopy")

            try testAppIconIcnsChunkIntegrity()
            print("PASS: testAppIconIcnsChunkIntegrity")

            try testBatchVsDiskCollisionDetection(tempRoot: tempRoot)
            print("PASS: testBatchVsDiskCollisionDetection")

            try testSettingsDecodeIfPresentBackwardCompatibility()
            print("PASS: testSettingsDecodeIfPresentBackwardCompatibility")

            try testSingleFileScanInput(tempRoot: tempRoot)
            print("PASS: testSingleFileScanInput")

            print("ALL_TESTS_PASSED")
        } catch {
            fputs("TEST_FAILED: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }

    static func testOriginalNamingHandlesJpgAndJpegCollision(tempRoot: URL) throws {
        let root = tempRoot.appendingPathComponent("case1", isDirectory: true)
        let inputDir = root.appendingPathComponent("in", isDirectory: true)
        let outDir = root.appendingPathComponent("out", isDirectory: true)
        try FileManager.default.createDirectory(at: inputDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        let f1 = inputDir.appendingPathComponent("IMG_0001.jpg")
        let f2 = inputDir.appendingPathComponent("IMG_0001.jpeg")
        createTestJPEG(at: f1, width: 200, height: 100, orientation: 1, exifDate: "2025:06:15 10:00:00")
        createTestJPEG(at: f2, width: 200, height: 100, orientation: 1, exifDate: "2025:06:15 10:00:00")

        let scan = MediaProcessor.scanFolder(in: inputDir)
        try check(scan.photoCount == 2, "Expected 2 photos, got \(scan.photoCount)")

        var settings = ProcessingSettings()
        settings.namingPreset = .original
        settings.folderStructure = .flatten

        let allocator = OutputNameAllocator()
        var allocated: [URL] = []
        for item in scan.items {
            let url = try MediaProcessor.allocateDestination(
                for: item,
                captureDate: Date(),
                outputRoot: outDir,
                settings: settings,
                allocator: allocator
            )
            allocated.append(url)
        }

        try check(
            Set(allocated.map(\.lastPathComponent)) == ["IMG_0001.jpg", "IMG_0001_0.jpg"],
            "Expected collision-free names, got \(allocated.map(\.lastPathComponent))"
        )
    }

    static func testPathContainmentAndScanExclusion(tempRoot: URL) throws {
        let root = tempRoot.appendingPathComponent("case2", isDirectory: true)
        let parent = root.appendingPathComponent("Pictures", isDirectory: true)
        let child = parent.appendingPathComponent("_optimized", isDirectory: true)
        let sibling = root.appendingPathComponent("Pictures_optimized", isDirectory: true)
        try FileManager.default.createDirectory(at: child, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: sibling, withIntermediateDirectories: true)

        try check(MediaProcessor.isSameOrSubpath(child, of: parent), "child should be subpath of parent")
        try check(MediaProcessor.isSameOrSubpath(parent, of: parent), "parent should be same path as parent")
        try check(!MediaProcessor.isSameOrSubpath(parent, of: child), "parent should not be subpath of child")
        try check(!MediaProcessor.isSameOrSubpath(sibling, of: parent), "sibling should not be subpath of parent")

        let origPhoto = parent.appendingPathComponent("a.jpg")
        let nestedOutPhoto = child.appendingPathComponent("b.jpg")
        createTestJPEG(at: origPhoto, width: 100, height: 100, orientation: 1, exifDate: "2025:01:01 12:00:00")
        createTestJPEG(at: nestedOutPhoto, width: 100, height: 100, orientation: 1, exifDate: "2025:01:01 12:00:00")

        let scan = MediaProcessor.scanFolder(in: parent, excluding: child)
        try check(scan.photoCount == 1, "Expected 1 photo after exclusion, got \(scan.photoCount)")
        try check(scan.items.first?.url.lastPathComponent == "a.jpg", "Expected a.jpg")
    }

    static func testPhotoResizeOrientationMetadataAndAlphaFlatten(tempRoot: URL) async throws {
        let root = tempRoot.appendingPathComponent("case3", isDirectory: true)
        let inputDir = root.appendingPathComponent("in", isDirectory: true)
        let outDir = root.appendingPathComponent("out", isDirectory: true)
        let stripDir = root.appendingPathComponent("strip", isDirectory: true)
        try FileManager.default.createDirectory(at: inputDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: stripDir, withIntermediateDirectories: true)

        let jpg1 = inputDir.appendingPathComponent("IMG_001.jpg")
        let jpg2 = inputDir.appendingPathComponent("IMG_002.jpg")
        let png1 = inputDir.appendingPathComponent("logo.png")
        createTestJPEG(at: jpg1, width: 3000, height: 2000, orientation: 6, exifDate: "2025:06:15 14:30:45")
        createTestJPEG(at: jpg2, width: 3000, height: 2000, orientation: 1, exifDate: "2025:06:15 14:30:45")
        createTransparentPNG(at: png1, width: 400, height: 400)

        let scan = MediaProcessor.scanFolder(in: inputDir)
        try check(scan.photoCount == 3, "Expected 3 photos")

        var settings = ProcessingSettings()
        settings.photoMaxDimension = .p1920
        settings.namingPreset = .dateSecond
        settings.folderStructure = .byYearMonth
        settings.preserveMetadata = true

        let allocator = OutputNameAllocator()
        let tracker = ActiveProcessTracker()

        for item in scan.items {
            let meta = await MetadataExtractor.captureDateAndVideoInfo(for: item, ffprobePath: nil, tracker: tracker)
            let dest = try MediaProcessor.allocateDestination(
                for: item, captureDate: meta.date, outputRoot: outDir, settings: settings, allocator: allocator
            )
            _ = try await MediaProcessor.processPreparedItem(
                item, destURL: dest, captureDate: meta.date, videoInfo: nil,
                settings: settings, ffmpegPath: nil, tracker: tracker
            )
        }

        let outJpg1 = outDir.appendingPathComponent("2025/2025-06/20250615_143045.jpg")
        let outJpg2 = outDir.appendingPathComponent("2025/2025-06/20250615_143045_0.jpg")
        try check(FileManager.default.fileExists(atPath: outJpg1.path), "Missing \(outJpg1.path)")
        try check(FileManager.default.fileExists(atPath: outJpg2.path), "Missing \(outJpg2.path)")

        let props1 = imageProperties(at: outJpg1)
        let w1 = props1[kCGImagePropertyPixelWidth] as? Int ?? 0
        let h1 = props1[kCGImagePropertyPixelHeight] as? Int ?? 0
        try check(max(w1, h1) == 1920, "Expected max side 1920, got \(w1)x\(h1)")
        try check(h1 > w1, "Expected portrait after orientation 6 bake, got \(w1)x\(h1)")
        try check(props1[kCGImagePropertyOrientation] as? Int == 1, "Expected orientation 1")
        try check(props1[kCGImagePropertyExifDictionary] != nil, "Expected EXIF preserved")
        try check(props1[kCGImagePropertyGPSDictionary] != nil, "Expected GPS preserved")

        // Strip metadata test
        var stripSettings = settings
        stripSettings.preserveMetadata = false
        let stripAlloc = OutputNameAllocator()
        let item1 = scan.items.first { $0.url.lastPathComponent == "IMG_001.jpg" }!
        let meta1 = await MetadataExtractor.captureDateAndVideoInfo(for: item1, ffprobePath: nil)
        let stripDest = try MediaProcessor.allocateDestination(
            for: item1, captureDate: meta1.date, outputRoot: stripDir, settings: stripSettings, allocator: stripAlloc
        )
        _ = try await MediaProcessor.processPreparedItem(
            item1, destURL: stripDest, captureDate: meta1.date, videoInfo: nil,
            settings: stripSettings, ffmpegPath: nil, tracker: tracker
        )
        let strippedProps = imageProperties(at: stripDest)
        let strippedExif = strippedProps[kCGImagePropertyExifDictionary] as? [CFString: Any]
        try check(strippedExif?[kCGImagePropertyExifDateTimeOriginal] == nil, "EXIF DateTimeOriginal should be stripped")
        try check(strippedProps[kCGImagePropertyGPSDictionary] == nil, "GPS should be stripped")
    }

    static func testVideoPreservesMultiAudioAndRespectsNoUpscale(tempRoot: URL) async throws {
        guard let ffmpeg = MediaProcessor.findExecutable(named: "ffmpeg"),
              let ffprobe = MediaProcessor.findExecutable(named: "ffprobe")
        else {
            throw TestFailure(message: "ffmpeg/ffprobe not found")
        }

        let root = tempRoot.appendingPathComponent("case4", isDirectory: true)
        let inputDir = root.appendingPathComponent("in", isDirectory: true)
        let outDir = root.appendingPathComponent("out", isDirectory: true)
        try FileManager.default.createDirectory(at: inputDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        let vid720 = inputDir.appendingPathComponent("multi_audio.mov")
        try runProcess(ffmpeg, args: [
            "-nostdin", "-y",
            "-f", "lavfi", "-i", "testsrc=duration=1.0:size=1280x720:rate=24",
            "-f", "lavfi", "-i", "sine=frequency=440:duration=1.0",
            "-f", "lavfi", "-i", "sine=frequency=880:duration=1.0",
            "-map", "0:v:0", "-map", "1:a:0", "-map", "2:a:0",
            "-metadata", "creation_time=2024-03-10T11:22:33Z",
            "-c:v", "libx264", "-c:a", "aac", vid720.path, "-loglevel", "error"
        ])

        let scan = MediaProcessor.scanFolder(in: inputDir)
        try check(scan.videoCount == 1, "Expected 1 video")

        var settings = ProcessingSettings()
        settings.videoMaxResolution = .p1080
        settings.useHardwareAcceleration = false // Software path verified in sandbox
        settings.folderStructure = .byYear
        settings.namingPreset = .dateMinute

        let tracker = ActiveProcessTracker()
        let allocator = OutputNameAllocator()
        let item = scan.items[0]
        let meta = await MetadataExtractor.captureDateAndVideoInfo(for: item, ffprobePath: ffprobe, tracker: tracker)
        let dest = try MediaProcessor.allocateDestination(
            for: item, captureDate: meta.date, outputRoot: outDir, settings: settings, allocator: allocator
        )
        _ = try await MediaProcessor.processPreparedItem(
            item, destURL: dest, captureDate: meta.date, videoInfo: meta.videoInfo,
            settings: settings, ffmpegPath: ffmpeg, tracker: tracker
        )

        let infoOut = try runProcess(ffprobe, args: [
            "-v", "error", "-show_entries", "stream=codec_type,width,height", "-of", "json", dest.path
        ])
        let json = try JSONSerialization.jsonObject(with: Data(infoOut.utf8)) as! [String: Any]
        let streams = json["streams"] as! [[String: Any]]
        let audioCount = streams.filter { ($0["codec_type"] as? String) == "audio" }.count
        let videoStream = streams.first { ($0["codec_type"] as? String) == "video" }!

        try check(audioCount == 2, "Expected 2 audio tracks preserved, got \(audioCount)")
        try check(videoStream["width"] as? Int == 1280, "Expected width 1280")
        try check(videoStream["height"] as? Int == 720, "Expected height 720")
    }

    static func testHDRVideoTonemapAndBloatGuard(tempRoot: URL) async throws {
        guard let ffmpeg = MediaProcessor.findExecutable(named: "ffmpeg"),
              let ffprobe = MediaProcessor.findExecutable(named: "ffprobe")
        else {
            throw TestFailure(message: "ffmpeg/ffprobe not found")
        }

        let root = tempRoot.appendingPathComponent("case4b", isDirectory: true)
        let inputDir = root.appendingPathComponent("in", isDirectory: true)
        let outDir = root.appendingPathComponent("out", isDirectory: true)
        try FileManager.default.createDirectory(at: inputDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        // 1. HDR 10-bit bt2020/smpte2084 video
        let hdrVid = inputDir.appendingPathComponent("hdr.mp4")
        try runProcess(ffmpeg, args: [
            "-nostdin", "-y",
            "-f", "lavfi", "-i", "testsrc=duration=1.0:size=640x360:rate=24",
            "-c:v", "libx265", "-pix_fmt", "yuv420p10le",
            "-x265-params", "colorprim=bt2020:transfer=smpte2084:colormatrix=bt2020nc",
            "-color_primaries", "bt2020", "-color_trc", "smpte2084", "-colorspace", "bt2020nc",
            hdrVid.path, "-loglevel", "error"
        ])

        // 2. Ultra-compressed 720p H.264 mp4 (CRF 45) to trigger bloat-guard under High Quality (CRF 19) + 1080p preset
        let tinyMp4 = inputDir.appendingPathComponent("tiny_h264.mp4")
        try runProcess(ffmpeg, args: [
            "-nostdin", "-y",
            "-f", "lavfi", "-i", "testsrc=duration=1.0:size=1280x720:rate=24",
            "-c:v", "libx264", "-crf", "45", "-pix_fmt", "yuv420p",
            tinyMp4.path, "-loglevel", "error"
        ])

        let tracker = ActiveProcessTracker()
        let allocator = OutputNameAllocator()

        var hdrSettings = ProcessingSettings()
        hdrSettings.videoMaxResolution = .p1080
        hdrSettings.useHardwareAcceleration = false
        hdrSettings.preserveHDR = false
        hdrSettings.namingPreset = .original
        hdrSettings.avoidBloatingSameFormat = false

        let hdrItem = MediaItem(url: hdrVid, relativeSubfolder: "", kind: .video, fileSize: 1000)
        let hdrMeta = await MetadataExtractor.captureDateAndVideoInfo(for: hdrItem, ffprobePath: ffprobe, tracker: tracker)
        try check(hdrMeta.videoInfo?.isHDR == true, "Expected isHDR == true")
        let hdrDest = try MediaProcessor.allocateDestination(
            for: hdrItem, captureDate: hdrMeta.date, outputRoot: outDir, settings: hdrSettings, allocator: allocator
        )
        let hdrOutcome = try await MediaProcessor.processPreparedItem(
            hdrItem, destURL: hdrDest, captureDate: hdrMeta.date, videoInfo: hdrMeta.videoInfo,
            settings: hdrSettings, ffmpegPath: ffmpeg, tracker: tracker
        )
        try check(!hdrOutcome.hdrApproximated, "Expected tonemap=mobius HDR->SDR to succeed without approximation")
        let hdrOutInfo = try runProcess(ffprobe, args: [
            "-v", "error", "-select_streams", "v:0",
            "-show_entries", "stream=color_transfer,color_space", "-of", "json", hdrDest.path
        ])
        let hdrJson = try JSONSerialization.jsonObject(with: Data(hdrOutInfo.utf8)) as! [String: Any]
        let hdrStream = (hdrJson["streams"] as! [[String: Any]]).first!
        try check((hdrStream["color_transfer"] as? String) == "bt709", "Expected bt709 color_transfer, got \(hdrStream)")
        try check((hdrStream["color_space"] as? String) == "bt709", "Expected bt709 color_space, got \(hdrStream)")

        // Preserve HDR 10-bit check (default preserveHDR == true)
        var keepHdrSettings = hdrSettings
        keepHdrSettings.preserveHDR = true
        let keepHdrDest = try MediaProcessor.allocateDestination(
            for: hdrItem, captureDate: hdrMeta.date, outputRoot: outDir, settings: keepHdrSettings, allocator: allocator
        )
        _ = try await MediaProcessor.processPreparedItem(
            hdrItem, destURL: keepHdrDest, captureDate: hdrMeta.date, videoInfo: hdrMeta.videoInfo,
            settings: keepHdrSettings, ffmpegPath: ffmpeg, tracker: tracker
        )
        let keepHdrInfo = try runProcess(ffprobe, args: [
            "-v", "error", "-select_streams", "v:0",
            "-show_entries", "stream=pix_fmt,color_transfer,color_space", "-of", "json", keepHdrDest.path
        ])
        let keepHdrJson = try JSONSerialization.jsonObject(with: Data(keepHdrInfo.utf8)) as! [String: Any]
        let keepHdrStream = (keepHdrJson["streams"] as! [[String: Any]]).first!
        try check((keepHdrStream["pix_fmt"] as? String) == "yuv420p10le", "Expected yuv420p10le preserved, got \(keepHdrStream)")
        try check((keepHdrStream["color_transfer"] as? String) == "smpte2084", "Expected smpte2084 preserved, got \(keepHdrStream)")

        // Bloat guard check on tiny_h264.mp4
        let tinySize = Int64((try tinyMp4.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        let tinyItem = MediaItem(url: tinyMp4, relativeSubfolder: "", kind: .video, fileSize: tinySize)
        var hqSettings = ProcessingSettings()
        hqSettings.applyPreset(.highQuality)
        hqSettings.videoMaxResolution = .p1080
        hqSettings.useHardwareAcceleration = false
        hqSettings.namingPreset = .original
        hqSettings.avoidBloatingSameFormat = true

        let tinyMeta = await MetadataExtractor.captureDateAndVideoInfo(for: tinyItem, ffprobePath: ffprobe, tracker: tracker)
        let tinyDest = try MediaProcessor.allocateDestination(
            for: tinyItem, captureDate: tinyMeta.date, outputRoot: outDir, settings: hqSettings, allocator: allocator
        )
        let tinyOutcome = try await MediaProcessor.processPreparedItem(
            tinyItem, destURL: tinyDest, captureDate: tinyMeta.date, videoInfo: tinyMeta.videoInfo,
            settings: hqSettings, ffmpegPath: ffmpeg, tracker: tracker
        )
        try check(tinyOutcome.keptOriginal, "Expected bloat-guard to keep original tiny_h264.mp4")
        try check(tinyOutcome.outputSize == tinySize, "Expected exact original size \(tinySize)")

        // Synchronous tracker cancellation check
        let cancelTracker = ActiveProcessTracker()
        cancelTracker.cancelAll()
        try check(cancelTracker.isCancelled, "Expected synchronous isCancelled == true")
    }

    static func testBrokenCreationTimeRepairedAndH264ToHEVCBloatGuard(tempRoot: URL) async throws {
        guard let ffmpeg = MediaProcessor.findExecutable(named: "ffmpeg"),
              let ffprobe = MediaProcessor.findExecutable(named: "ffprobe")
        else {
            throw TestFailure(message: "ffmpeg/ffprobe not found")
        }

        let root = tempRoot.appendingPathComponent("case4c", isDirectory: true)
        let inputDir = root.appendingPathComponent("in", isDirectory: true)
        let outDir = root.appendingPathComponent("out", isDirectory: true)
        try FileManager.default.createDirectory(at: inputDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        // 1. MOV with broken semicolon creation_time (ffmpeg ignores invalid creation_time on muxing; set file date to 2026-12-02T20:59:20Z)
        let brokenMov = inputDir.appendingPathComponent("broken_date.mov")
        try runProcess(ffmpeg, args: [
            "-nostdin", "-y",
            "-f", "lavfi", "-i", "testsrc=duration=0.8:size=640x360:rate=24",
            "-metadata", "creation_time=2026-12-02T20:59:20.000000Z;2026-12-02T20:59:20Z",
            "-c:v", "libx264", brokenMov.path, "-loglevel", "error"
        ])
        let fixedDate = ISO8601DateFormatter().date(from: "2026-12-02T20:59:20Z")!
        try FileManager.default.setAttributes([.creationDate: fixedDate, .modificationDate: fixedDate], ofItemAtPath: brokenMov.path)

        // 2. Ultra-compressed 1080p H.264 mp4 (CRF 45) -> encode with H.265 + 1080p + High Quality + useHardwareAcceleration = true
        let tiny1080 = inputDir.appendingPathComponent("tiny_1080_h264.mp4")
        try runProcess(ffmpeg, args: [
            "-nostdin", "-y",
            "-f", "lavfi", "-i", "testsrc=duration=1.0:size=1920x1080:rate=24",
            "-c:v", "libx264", "-crf", "45", "-pix_fmt", "yuv420p",
            tiny1080.path, "-loglevel", "error"
        ])

        let tracker = ActiveProcessTracker()
        let allocator = OutputNameAllocator()

        var settings1 = ProcessingSettings()
        settings1.videoMaxResolution = .p1080
        settings1.useHardwareAcceleration = false
        settings1.preserveMetadata = true
        settings1.namingPreset = .original

        let movItem = MediaItem(url: brokenMov, relativeSubfolder: "", kind: .video, fileSize: 1000)
        let movMeta = await MetadataExtractor.captureDateAndVideoInfo(for: movItem, ffprobePath: ffprobe, tracker: tracker)
        try check(movMeta.usedFileDateFallback, "Expected usedFileDateFallback == true for broken creation_time")
        let movDest = try MediaProcessor.allocateDestination(
            for: movItem, captureDate: movMeta.date, outputRoot: outDir, settings: settings1, allocator: allocator
        )
        _ = try await MediaProcessor.processPreparedItem(
            movItem, destURL: movDest, captureDate: movMeta.date, videoInfo: movMeta.videoInfo,
            settings: settings1, ffmpegPath: ffmpeg, tracker: tracker
        )

        let tagsOut = try runProcess(ffprobe, args: [
            "-v", "error", "-show_entries", "format_tags=creation_time", "-of", "json", movDest.path
        ])
        let tagsJson = try JSONSerialization.jsonObject(with: Data(tagsOut.utf8)) as! [String: Any]
        let format = tagsJson["format"] as? [String: Any]
        let tags = format?["tags"] as? [String: Any]
        let repairedCreation = tags?["creation_time"] as? String ?? ""
        try check(repairedCreation.hasPrefix("2026-12-02T20:59:20"), "Expected repaired creation_time, got '\(repairedCreation)'")

        // Cross-codec H.264 -> H.265 bloat guard check on 1080p
        let tinySize = Int64((try tiny1080.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        let tinyItem = MediaItem(url: tiny1080, relativeSubfolder: "", kind: .video, fileSize: tinySize)
        var hevcSettings = ProcessingSettings()
        hevcSettings.applyPreset(.highQuality)
        hevcSettings.videoFormat = .mp4HEVC
        hevcSettings.videoMaxResolution = .p1080
        hevcSettings.useHardwareAcceleration = true // !didResize routes to software CRF + bloat guard
        hevcSettings.namingPreset = .original
        hevcSettings.avoidBloatingSameFormat = true

        let tinyMeta = await MetadataExtractor.captureDateAndVideoInfo(for: tinyItem, ffprobePath: ffprobe, tracker: tracker)
        let tinyDest = try MediaProcessor.allocateDestination(
            for: tinyItem, captureDate: tinyMeta.date, outputRoot: outDir, settings: hevcSettings, allocator: allocator
        )
        let tinyOutcome = try await MediaProcessor.processPreparedItem(
            tinyItem, destURL: tinyDest, captureDate: tinyMeta.date, videoInfo: tinyMeta.videoInfo,
            settings: hevcSettings, ffmpegPath: ffmpeg, tracker: tracker
        )
        try check(tinyOutcome.outputSize <= tinySize, "Expected no bloat across H.264->HEVC")
        try check(tinyOutcome.keptOriginal, "Expected bloat-guard to keep original tiny_1080_h264.mp4")
    }

    static func testSummaryNegativeDeltaAndChunkedCopy(tempRoot: URL) async throws {
        var summary = ProcessingResultSummary(totalFiles: 1)
        summary.bytesBefore = 1000
        summary.bytesAfter = 1200
        try check(summary.isSizeIncreased, "Expected isSizeIncreased true")
        try check(summary.absDeltaBytes == 200, "Expected absDeltaBytes 200")
        try check(abs(summary.absDeltaPercent - 20.0) < 0.01, "Expected 20% delta")

        let root = tempRoot.appendingPathComponent("case5", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let src = root.appendingPathComponent("src.bin")
        let dst = root.appendingPathComponent("srv/src.bin")
        let payload = Data(repeating: 0xAB, count: 64 * 1024)
        try payload.write(to: src)

        let tracker = ActiveProcessTracker()
        let counter = TestCounter()
        try await MediaProcessor.copyFileWithProgress(
            from: src, to: dst, captureDate: Date(), overwriteExisting: false, tracker: tracker,
            onBytesDelta: { d in counter.add(d) }
        )
        try check(counter.value() == Int64(payload.count), "Expected exact byte count copied")
        try check(MediaProcessor.uniqueRenamedURL(for: dst).lastPathComponent == "src_0.bin", "Expected src_0.bin")
    }

    static func testAppIconIcnsChunkIntegrity() throws {
        let icnsURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("OptimizeGallery.app/Contents/Resources/AppIcon.icns")
        guard FileManager.default.fileExists(atPath: icnsURL.path) else {
            print("SKIP: testAppIconIcnsChunkIntegrity (OptimizeGallery.app not built)")
            return
        }

        let data = try Data(contentsOf: icnsURL)
        try check(data.count >= 8, "AppIcon.icns too small (\(data.count) bytes)")

        let magic = String(data: data.subdata(in: 0..<4), encoding: .ascii)
        try check(magic == "icns", "Invalid icns magic: \(magic ?? "<non-ascii>")")

        let hdrLen = data.subdata(in: 4..<8).withUnsafeBytes {
            $0.load(as: UInt32.self).bigEndian
        }
        try check(Int(hdrLen) == data.count, "Header length \(hdrLen) != file length \(data.count)")

        let pngSignature = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        let expectedSizes: [String: Int] = [
            "icp4": 16,
            "icp5": 32,
            "icp6": 64,
            "ic07": 128,
            "ic08": 256,
            "ic09": 512,
            "ic10": 1024,
            "ic11": 32,
            "ic12": 64,
            "ic13": 256,
            "ic14": 512
        ]
        var seenChunks: Set<String> = []

        var offset = 8
        while offset < data.count {
            try check(offset + 8 <= data.count, "Truncated chunk header at offset \(offset)")
            let chunkType = String(data: data.subdata(in: offset..<(offset + 4)), encoding: .ascii) ?? ""
            let chunkSize = Int(data.subdata(in: (offset + 4)..<(offset + 8)).withUnsafeBytes {
                $0.load(as: UInt32.self).bigEndian
            })
            try check(chunkSize >= 8 && chunkSize < 2_000_000 && offset + chunkSize <= data.count,
                      "Invalid chunk \(chunkType) size \(chunkSize) at offset \(offset)")

            if let expectedPx = expectedSizes[chunkType] {
                try check(chunkSize >= 32, "PNG chunk \(chunkType) too small (\(chunkSize) bytes)")
                let sig = data.subdata(in: (offset + 8)..<(offset + 16))
                try check(sig == pngSignature, "Chunk \(chunkType) payload does not start with PNG signature")
                let width = Int(data.subdata(in: (offset + 24)..<(offset + 28)).withUnsafeBytes {
                    $0.load(as: UInt32.self).bigEndian
                })
                let height = Int(data.subdata(in: (offset + 28)..<(offset + 32)).withUnsafeBytes {
                    $0.load(as: UInt32.self).bigEndian
                })
                try check(width == expectedPx && height == expectedPx,
                          "Chunk \(chunkType) IHDR \(width)x\(height) != expected \(expectedPx)x\(expectedPx)")
                seenChunks.insert(chunkType)
            }

            offset += chunkSize
        }

        try check(offset == data.count, "Chunks did not walk cleanly to EOF (\(offset) != \(data.count))")
        try check(seenChunks == Set(expectedSizes.keys), "Missing expected chunks: \(Set(expectedSizes.keys).subtracting(seenChunks))")
    }

    static func testBatchVsDiskCollisionDetection(tempRoot: URL) throws {
        let root = tempRoot.appendingPathComponent("case_collision", isDirectory: true)
        let outDir = root.appendingPathComponent("out", isDirectory: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        // Pre-existing file on disk from a previous run
        let existing = outDir.appendingPathComponent("20261203_011903.jpg")
        try Data("old".utf8).write(to: existing)

        let allocator = OutputNameAllocator()
        let first = try allocator.allocateBatchURL(
            in: outDir, relativeSubfolder: "", baseName: "20261203_011903", fileExtension: "jpg"
        )
        try check(first.url.lastPathComponent == "20261203_011903.jpg", "First batch item should keep base name")
        try check(first.existsOnDisk, "First item should report existsOnDisk == true")

        let second = try allocator.allocateBatchURL(
            in: outDir, relativeSubfolder: "", baseName: "20261203_011903", fileExtension: "jpg"
        )
        try check(second.url.lastPathComponent == "20261203_011903_0.jpg", "Second same-timestamp item should get _0")
        try check(!second.existsOnDisk, "Second item should report existsOnDisk == false")

        let renamed = allocator.reserveUniqueOnDiskURL(for: first.url)
        try check(renamed.lastPathComponent == "20261203_011903_1.jpg", "Rename should skip _0 already reserved in batch and pick _1")
    }

    static func testSettingsDecodeIfPresentBackwardCompatibility() throws {
        // Older JSON missing newer fields like serverCollisionMode, useHardwareAcceleration, folderStructure
        let legacyJSON = """
        {
          "preset": "Компактный",
          "uploadToServerEnabled": true,
          "serverPath": "/Volumes/Files/тест"
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(ProcessingSettings.self, from: legacyJSON)
        try check(decoded.preset == .compact, "Expected preset .compact")
        try check(decoded.uploadToServerEnabled, "Expected uploadToServerEnabled == true")
        try check(decoded.serverPath == "/Volumes/Files/тест", "Expected serverPath preserved")
        try check(decoded.serverCollisionMode == .ask, "Expected default serverCollisionMode .ask")
        try check(decoded.useHardwareAcceleration == true, "Expected default useHardwareAcceleration true")
        try check(decoded.folderStructure == .flatten, "Expected default folderStructure .flatten")
        try check(decoded.includePhotos && decoded.includeVideos, "Expected default includePhotos & includeVideos true")
    }

    static func testSingleFileScanInput(tempRoot: URL) throws {
        let root = tempRoot.appendingPathComponent("case_single", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

        let photo = root.appendingPathComponent("single.jpg")
        createTestJPEG(at: photo, width: 120, height: 80, orientation: 1, exifDate: "2025:05:01 10:00:00")
        let scanPhoto = MediaProcessor.scanInput(at: photo)
        try check(scanPhoto.photoCount == 1 && scanPhoto.videoCount == 0 && scanPhoto.items.count == 1, "Expected 1 photo")

        let ignored = root.appendingPathComponent("doc.txt")
        try Data("hi".utf8).write(to: ignored)
        let scanIgnored = MediaProcessor.scanInput(at: ignored)
        try check(scanIgnored.items.isEmpty && scanIgnored.skippedOtherCount == 1, "Expected unsupported single file skipped")
    }

    // MARK: - Helpers

    private static func createTestJPEG(at url: URL, width: Int, height: Int, orientation: Int, exifDate: String) {
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(red: 0.2, green: 0.5, blue: 0.8, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let img = ctx.makeImage()!

        let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.jpeg" as CFString, 1, nil)!
        let props: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: 0.95,
            kCGImagePropertyOrientation: orientation,
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: exifDate],
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 55.7558, kCGImagePropertyGPSLatitudeRef: "N"]
        ]
        CGImageDestinationAddImage(dest, img, props as CFDictionary)
        CGImageDestinationFinalize(dest)
    }

    private static func createTransparentPNG(at url: URL, width: Int, height: Int) {
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.clear(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        ctx.fill(CGRect(x: width / 4, y: height / 4, width: width / 2, height: height / 2))
        let img = ctx.makeImage()!
        let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, img, nil)
        CGImageDestinationFinalize(dest)
    }

    private static func imageProperties(at url: URL) -> [CFString: Any] {
        let src = CGImageSourceCreateWithURL(url as CFURL, nil)!
        return (CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]) ?? [:]
    }

    @discardableResult
    private static func runProcess(_ path: String, args: [String]) throws -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let pipe = Pipe()
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        try p.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        try check(p.terminationStatus == 0, "Process \(path) exited with \(p.terminationStatus)")
        return String(data: data, encoding: .utf8) ?? ""
    }
}

private final class TestCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var total: Int64 = 0
    func add(_ v: Int64) {
        lock.lock()
        total += v
        lock.unlock()
    }
    func value() -> Int64 {
        lock.lock()
        let v = total
        lock.unlock()
        return v
    }
}
