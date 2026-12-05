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

enum TestOutcome {
    case passed
    case skipped
}

@main
struct OptimizeGalleryTestRunner {
    static func main() async {
        let strictMode = CommandLine.arguments.contains("--strict")
            || ProcessInfo.processInfo.environment["CI_STRICT"] == "1"
        let icnsOverridePath = parseOption("--icns")
            ?? ProcessInfo.processInfo.environment["OPTIMIZE_GALLERY_ICNS_PATH"]

        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("OptimizeGalleryTests-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tempRoot) }

            var passCount = 0
            var skipCount = 0
            func record(_ outcome: TestOutcome) {
                switch outcome {
                case .passed: passCount += 1
                case .skipped: skipCount += 1
                }
            }

            try testOriginalNamingHandlesJpgAndJpegCollision(tempRoot: tempRoot)
            print("PASS: testOriginalNamingHandlesJpgAndJpegCollision")
            record(.passed)

            try testPathContainmentAndScanExclusion(tempRoot: tempRoot)
            print("PASS: testPathContainmentAndScanExclusion")
            record(.passed)

            try await testPhotoResizeOrientationMetadataAndAlphaFlatten(tempRoot: tempRoot)
            print("PASS: testPhotoResizeOrientationMetadataAndAlphaFlatten")
            record(.passed)

            try await testVideoPreservesMultiAudioAndRespectsNoUpscale(tempRoot: tempRoot)
            print("PASS: testVideoPreservesMultiAudioAndRespectsNoUpscale")
            record(.passed)

            try await testHDRVideoTonemapAndBloatGuard(tempRoot: tempRoot)
            print("PASS: testHDRVideoTonemapAndBloatGuard")
            record(.passed)

            try await testBrokenCreationTimeRepairedAndH264ToHEVCBloatGuard(tempRoot: tempRoot)
            print("PASS: testBrokenCreationTimeRepairedAndH264ToHEVCBloatGuard")
            record(.passed)

            try await testSummaryNegativeDeltaAndChunkedCopy(tempRoot: tempRoot)
            print("PASS: testSummaryNegativeDeltaAndChunkedCopy")
            record(.passed)

            let icnsOutcome = try testAppIconIcnsChunkIntegrity(icnsOverridePath: icnsOverridePath)
            record(icnsOutcome)
            if case .passed = icnsOutcome {
                print("PASS: testAppIconIcnsChunkIntegrity")
            }

            try testBatchVsDiskCollisionDetection(tempRoot: tempRoot)
            print("PASS: testBatchVsDiskCollisionDetection")
            record(.passed)

            try testSeparateNoExifDateFolder(tempRoot: tempRoot)
            print("PASS: testSeparateNoExifDateFolder")
            record(.passed)

            try testSettingsDecodeIfPresentBackwardCompatibility()
            print("PASS: testSettingsDecodeIfPresentBackwardCompatibility")
            record(.passed)

            try testSingleFileScanInput(tempRoot: tempRoot)
            print("PASS: testSingleFileScanInput")
            record(.passed)

            try await testLibraryIndexCacheHitAndInvalidation(tempRoot: tempRoot)
            print("PASS: testLibraryIndexCacheHitAndInvalidation")
            record(.passed)

            try testLibraryFilterByKindDateGPSAndSearch(tempRoot: tempRoot)
            print("PASS: testLibraryFilterByKindDateGPSAndSearch")
            record(.passed)

            try await testThumbnailCachePhotoAndLRUEviction(tempRoot: tempRoot)
            print("PASS: testThumbnailCachePhotoAndLRUEviction")
            record(.passed)

            try testPHashIdenticalRecompressedAndDifferent(tempRoot: tempRoot)
            print("PASS: testPHashIdenticalRecompressedAndDifferent")
            record(.passed)

            try testDuplicatePrefilterAndPreferredKeep(tempRoot: tempRoot)
            print("PASS: testDuplicatePrefilterAndPreferredKeep")
            record(.passed)

            try await testDuplicateFinderCorpusWithSuffixesAndLivePhotoExclusion(tempRoot: tempRoot)
            print("PASS: testDuplicateFinderCorpusWithSuffixesAndLivePhotoExclusion")
            record(.passed)

            try testAICosineSimilarity()
            print("PASS: testAICosineSimilarity")
            record(.passed)

            try testLaplacianSharpnessOrderingAndPickBestOfSeries(tempRoot: tempRoot)
            print("PASS: testLaplacianSharpnessOrderingAndPickBestOfSeries")
            record(.passed)

            try testAICategoryClassificationAndFilter(tempRoot: tempRoot)
            print("PASS: testAICategoryClassificationAndFilter")
            record(.passed)

            record(await testVisionAnalyzeSmokeOrSkip(tempRoot: tempRoot))

            try testFilterByDateRangeAndDuplicates(tempRoot: tempRoot)
            print("PASS: testFilterByDateRangeAndDuplicates")
            record(.passed)

            try testGPSCentroidAndLocationClustering(tempRoot: tempRoot)
            print("PASS: testGPSCentroidAndLocationClustering")
            record(.passed)

            try await testStripGPSOnlyKeepsExif(tempRoot: tempRoot)
            print("PASS: testStripGPSOnlyKeepsExif")
            record(.passed)

            try testSizeEstimateClamps()
            print("PASS: testSizeEstimateClamps")
            record(.passed)

            try testPreviewShrinksAtQ85(tempRoot: tempRoot)
            print("PASS: testPreviewShrinksAtQ85")
            record(.passed)

            try testFaceBlurKeepsDimensions(tempRoot: tempRoot)
            print("PASS: testFaceBlurKeepsDimensions")
            record(.passed)

            record(testVisionFaceDetectSmokeOrSkip())

            try await testHTMLGalleryContainsAllItems(tempRoot: tempRoot)
            print("PASS: testHTMLGalleryContainsAllItems")
            record(.passed)

            record(try await testSlideshowDuration(tempRoot: tempRoot))

            record(try await testSlideshowSinglePhotoAndEmptyError(tempRoot: tempRoot))

            try await testStripGPSOnlyBloatGuardDoesNotKeepOriginal(tempRoot: tempRoot)
            print("PASS: testStripGPSOnlyBloatGuardDoesNotKeepOriginal")
            record(.passed)

            try testFaceBlurPortraitOrientation(tempRoot: tempRoot)
            print("PASS: testFaceBlurPortraitOrientation")
            record(.passed)

            try await testHTMLGalleryWithVideoPlaceholder(tempRoot: tempRoot)
            print("PASS: testHTMLGalleryWithVideoPlaceholder")
            record(.passed)

            record(try await testThumbnailCacheVideoAndStaleInvalidation(tempRoot: tempRoot))

            try await testActivityCoordinatorCancelAllWaits()
            print("PASS: testActivityCoordinatorCancelAllWaits")
            record(.passed)

            try await testTerminateBlockedWhileActive()
            print("PASS: testTerminateBlockedWhileActive")
            record(.passed)

            try await testActiveProcessTrackerForceKillOnTimeout()
            print("PASS: testActiveProcessTrackerForceKillOnTimeout")
            record(.passed)

            try testTempArtifactCleanerRemovesOnlyKnownFiles(tempRoot: tempRoot)
            print("PASS: testTempArtifactCleanerRemovesOnlyKnownFiles")
            record(.passed)

            try testJobJournalRoundTrip(tempRoot: tempRoot)
            print("PASS: testJobJournalRoundTrip")
            record(.passed)

            try testResumeSkipsDoneFiles(tempRoot: tempRoot)
            print("PASS: testResumeSkipsDoneFiles")
            record(.passed)

            try testResumeInvalidatesWhenDestMissing(tempRoot: tempRoot)
            print("PASS: testResumeInvalidatesWhenDestMissing")
            record(.passed)

            try testResumeInvalidatesWhenSettingsChanged(tempRoot: tempRoot)
            print("PASS: testResumeInvalidatesWhenSettingsChanged")
            record(.passed)

            try testResumeUploadStageOnlyCopiesRemaining(tempRoot: tempRoot)
            print("PASS: testResumeUploadStageOnlyCopiesRemaining")
            record(.passed)

            try testJournalKeepsLastFive(tempRoot: tempRoot)
            print("PASS: testJournalKeepsLastFive")
            record(.passed)

            try testHelpTopicsExitAndResumePopulated()
            print("PASS: testHelpTopicsExitAndResumePopulated")
            record(.passed)

            try await testParallelCopyFileWithProgress(tempRoot: tempRoot)
            print("PASS: testParallelCopyFileWithProgress")
            record(.passed)

            print("SUMMARY: \(passCount) PASS, \(skipCount) SKIP")
            if strictMode && skipCount > 0 {
                fputs("TESTS_FAILED_STRICT: \(skipCount) test(s) skipped in strict mode\n", stderr)
                exit(1)
            }
            print("ALL_TESTS_PASSED")
        } catch {
            fputs("TEST_FAILED: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }

    private static func parseOption(_ name: String) -> String? {
        guard let idx = CommandLine.arguments.firstIndex(of: name),
              idx + 1 < CommandLine.arguments.count else {
            return nil
        }
        return CommandLine.arguments[idx + 1]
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

    static func testAppIconIcnsChunkIntegrity(icnsOverridePath: String?) throws -> TestOutcome {
        let icnsURL: URL
        if let icnsOverridePath, !icnsOverridePath.isEmpty {
            icnsURL = URL(fileURLWithPath: icnsOverridePath)
        } else {
            icnsURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent("OptimizeGallery.app/Contents/Resources/AppIcon.icns")
        }
        guard FileManager.default.fileExists(atPath: icnsURL.path) else {
            print("SKIP: testAppIconIcnsChunkIntegrity (AppIcon.icns not found at \(icnsURL.path))")
            return .skipped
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
        return .passed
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

    static func testSeparateNoExifDateFolder(tempRoot: URL) throws {
        let root = tempRoot.appendingPathComponent("case_no_exif_folder", isDirectory: true)
        let outDir = root.appendingPathComponent("out", isDirectory: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        let item = MediaItem(
            url: root.appendingPathComponent("photo.jpg"),
            relativeSubfolder: "",
            kind: .photo,
            fileSize: 100
        )
        let date = Date(timeIntervalSince1970: 1_796_303_894) // 2026-12-03

        var settings = ProcessingSettings()
        settings.folderStructure = .byYear
        settings.separateNoExifDateFolder = true

        let allocator = OutputNameAllocator()
        let (noDateURL, _) = try MediaProcessor.allocateBatchDestination(
            for: item,
            captureDate: date,
            usedFileDateFallback: true,
            outputRoot: outDir,
            settings: settings,
            allocator: allocator
        )
        try check(
            noDateURL.deletingLastPathComponent().lastPathComponent == "_no_date",
            "Fallback date with separateNoExifDateFolder=true should go to _no_date"
        )

        let (exifURL, _) = try MediaProcessor.allocateBatchDestination(
            for: item,
            captureDate: date,
            usedFileDateFallback: false,
            outputRoot: outDir,
            settings: settings,
            allocator: allocator
        )
        try check(
            exifURL.deletingLastPathComponent().lastPathComponent == "2026",
            "EXIF date should still go to year folder"
        )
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
        try check(decoded.serverUploadConcurrency == 2, "Expected default serverUploadConcurrency == 2")

        let clampedLow = try JSONDecoder().decode(ProcessingSettings.self, from: Data("{\"serverUploadConcurrency\": 0}".utf8))
        try check(clampedLow.serverUploadConcurrency == 1, "Expected serverUploadConcurrency clamped to 1")
        let clampedHigh = try JSONDecoder().decode(ProcessingSettings.self, from: Data("{\"serverUploadConcurrency\": 9}".utf8))
        try check(clampedHigh.serverUploadConcurrency == 4, "Expected serverUploadConcurrency clamped to 4")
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
        try check(scanIgnored.skippedOtherItems.count == 1 && scanIgnored.skippedOtherItems[0].relativePath == "doc.txt", "Expected skippedOtherItems for single file")

        let subDir = root.appendingPathComponent("sub", isDirectory: true)
        try FileManager.default.createDirectory(at: subDir, withIntermediateDirectories: true)
        let archive = subDir.appendingPathComponent("backup.zip")
        try Data("zip".utf8).write(to: archive)
        let folderScan = MediaProcessor.scanInput(at: root)
        try check(folderScan.skippedOtherCount == 2 && folderScan.skippedOtherItems.count == 2, "Expected 2 skipped items in folder scan")
        try check(folderScan.skippedOtherItems.contains { $0.relativePath == "sub/backup.zip" && $0.reason.contains(".zip") }, "Expected sub/backup.zip with .zip reason")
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

    static func testLibraryIndexCacheHitAndInvalidation(tempRoot: URL) async throws {
        let root = tempRoot.appendingPathComponent("library_case", isDirectory: true)
        let mediaDir = root.appendingPathComponent("media", isDirectory: true)
        let cacheDir = root.appendingPathComponent("cache", isDirectory: true)
        try FileManager.default.createDirectory(at: mediaDir, withIntermediateDirectories: true)

        let img1 = mediaDir.appendingPathComponent("photo_a.jpg")
        let img2 = mediaDir.appendingPathComponent("photo_b.png")
        createTestJPEG(at: img1, width: 120, height: 80, orientation: 6, exifDate: "2024:05:10 12:30:00")
        createTransparentPNG(at: img2, width: 64, height: 64)

        let first = try await MediaLibraryIndexer.index(root: mediaDir, cacheDirectory: cacheDir)
        try check(first.items.count == 2, "Expected 2 indexed items, got \(first.items.count)")
        try check(first.newlyIndexed == 2, "Expected 2 newly indexed, got \(first.newlyIndexed)")
        try check(first.cacheHits == 0, "Expected 0 cache hits, got \(first.cacheHits)")
        try check(FileManager.default.fileExists(atPath: first.cacheFileURL.path), "Expected single index file to exist")

        let itemA = first.items.first { $0.url.lastPathComponent == "photo_a.jpg" }
        try check(itemA?.dateSource == .exif, "Expected EXIF date source for JPEG")
        try check(itemA?.pixelSize == PixelSize(width: 80, height: 120), "Expected oriented pixelSize 80x120")

        let second = try await MediaLibraryIndexer.index(root: mediaDir, cacheDirectory: cacheDir)
        try check(second.items.count == 2, "Expected 2 items on cached run")
        try check(second.cacheHits == 2, "Expected 2 cache hits, got \(second.cacheHits)")
        try check(second.newlyIndexed == 0, "Expected 0 newly indexed on cached run, got \(second.newlyIndexed)")

        // Modify photo_b size to force invalidation of only that entry.
        createTransparentPNG(at: img2, width: 200, height: 150)
        let third = try await MediaLibraryIndexer.index(root: mediaDir, cacheDirectory: cacheDir)
        try check(third.cacheHits == 1, "Expected 1 cache hit after modifying one file, got \(third.cacheHits)")
        try check(third.newlyIndexed == 1, "Expected 1 newly indexed after modifying one file, got \(third.newlyIndexed)")

        let updatedB = third.items.first { $0.url.lastPathComponent == "photo_b.png" }
        try check(updatedB?.pixelSize == PixelSize(width: 200, height: 150), "Expected updated pixelSize 200x150")

        let vector: [Float] = [0.25, -1.5, 3.14159, 0.0]
        let encoded = MediaLibraryItem.encodeFeaturePrint(vector)
        let decoded = MediaLibraryItem.decodeFeaturePrint(encoded)
        try check(decoded == vector, "FeaturePrint round-trip should preserve Float32 values")
    }

    static func testLibraryFilterByKindDateGPSAndSearch(tempRoot: URL) throws {
        let now = Date()
        let yesterday = now.addingTimeInterval(-86_400)
        let lastWeek = now.addingTimeInterval(-7 * 86_400)

        let items: [MediaLibraryItem] = [
            MediaLibraryItem(
                id: "1",
                url: tempRoot.appendingPathComponent("beach_sunset.jpg"),
                kind: .photo,
                fileSize: 1000,
                modifiedAt: now,
                captureDate: now,
                dateSource: .exif,
                gps: GeoCoordinate(lat: 43.5, lon: 39.7),
                sceneLabels: [SceneLabel(text: "beach", confidence: 0.92)]
            ),
            MediaLibraryItem(
                id: "2",
                url: tempRoot.appendingPathComponent("receipt.png"),
                kind: .photo,
                fileSize: 500,
                modifiedAt: yesterday,
                captureDate: yesterday,
                dateSource: .fileDate,
                gps: nil,
                sceneLabels: [SceneLabel(text: "document", confidence: 0.88)]
            ),
            MediaLibraryItem(
                id: "3",
                url: tempRoot.appendingPathComponent("trip_clip.mp4"),
                kind: .video,
                fileSize: 5000,
                modifiedAt: lastWeek,
                captureDate: lastWeek,
                dateSource: .videoTag,
                gps: nil
            )
        ]

        let onlyPhotos = MediaLibraryIndexer.filter(items, with: LibraryFilter(kind: .photo))
        try check(onlyPhotos.count == 2, "Expected 2 photos")

        let onlyGPS = MediaLibraryIndexer.filter(items, with: LibraryFilter(onlyWithGPS: true))
        try check(onlyGPS.map(\.id) == ["1"], "Expected only item 1 with GPS")

        let dateFiltered = MediaLibraryIndexer.filter(
            items,
            with: LibraryFilter(dateFrom: yesterday.addingTimeInterval(-60), dateTo: now.addingTimeInterval(60))
        )
        try check(dateFiltered.count == 2, "Expected 2 items in date range")

        let labelSearch = MediaLibraryIndexer.filter(items, with: LibraryFilter(searchText: "BEACH"))
        try check(labelSearch.map(\.id) == ["1"], "Expected label search to match item 1")
    }

    static func testThumbnailCachePhotoAndLRUEviction(tempRoot: URL) async throws {
        let mediaDir = tempRoot.appendingPathComponent("thumb_media", isDirectory: true)
        let cacheDir = tempRoot.appendingPathComponent("thumb_cache", isDirectory: true)
        try FileManager.default.createDirectory(at: mediaDir, withIntermediateDirectories: true)

        let img1 = mediaDir.appendingPathComponent("big_1.png")
        let img2 = mediaDir.appendingPathComponent("big_2.png")
        createPatternPNG(at: img1, width: 800, height: 600, horizontalStripes: true)
        createPatternPNG(at: img2, width: 800, height: 600, horizontalStripes: false)

        let items = try await MediaLibraryIndexer.index(root: mediaDir, cacheDirectory: cacheDir).items
        let cache = ThumbnailCache(cacheDirectory: cacheDir, maxBytes: 500 * 1024 * 1024)

        var progressCount = 0
        var succeededCount = 0
        for await step in await cache.preheat(items: items) {
            progressCount = step.completed
            if step.succeeded { succeededCount += 1 }
        }
        try check(progressCount == 2, "Expected preheat progress for 2 items, got \(progressCount)")
        try check(succeededCount == 2, "Expected 2 succeeded thumbnails in preheat, got \(succeededCount)")

        let thumb1 = await cache.thumbnail(for: items[0])
        try check(thumb1 != nil && FileManager.default.fileExists(atPath: thumb1!.path), "Expected cached thumbnail on disk")
        let props = imageProperties(at: thumb1!)
        let w = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0
        let h = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 0
        try check(max(w, h) <= ThumbnailCache.maxPixelSize, "Expected thumbnail <= 256px, got \(w)x\(h)")

        // Test LRU eviction with tiny limit.
        let smallCache = ThumbnailCache(cacheDirectory: cacheDir, maxBytes: 1)
        await smallCache.enforceLRULimit()
        let remaining = (try? FileManager.default.contentsOfDirectory(at: cacheDir, includingPropertiesForKeys: nil))?
            .filter { $0.pathExtension == "jpg" } ?? []
        try check(remaining.isEmpty, "Expected LRU eviction to remove thumbnails above 1-byte limit")
    }

    static func testPHashIdenticalRecompressedAndDifferent(tempRoot: URL) throws {
        let dir = tempRoot.appendingPathComponent("phash_case", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let imgAURL = dir.appendingPathComponent("pattern_a.png")
        let imgARecompressedURL = dir.appendingPathComponent("pattern_a_recompressed.jpg")
        let imgBURL = dir.appendingPathComponent("pattern_b.png")

        let cgA = makePatternCGImage(width: 256, height: 256, horizontalStripes: true)
        let cgB = makePatternCGImage(width: 256, height: 256, horizontalStripes: false)
        saveCGImage(cgA, to: imgAURL, utType: "public.png" as CFString, quality: nil)
        saveCGImage(cgA, to: imgARecompressedURL, utType: "public.jpeg" as CFString, quality: 0.65)
        saveCGImage(cgB, to: imgBURL, utType: "public.png" as CFString, quality: nil)

        let hA = DuplicateFinder.pHash(cgA)
        let hA2 = DuplicateFinder.computePHash(for: imgARecompressedURL)!
        let hB = DuplicateFinder.pHash(cgB)

        try check(DuplicateFinder.hammingDistance(hA, hA) == 0, "pHashIdentical must be 0")
        let recompressedDist = DuplicateFinder.hammingDistance(hA, hA2)
        try check(recompressedDist < 8, "pHashRecompressed must be < 8, got \(recompressedDist)")
        let differentDist = DuplicateFinder.hammingDistance(hA, hB)
        try check(differentDist > 20, "pHashDifferent must be > 20, got \(differentDist)")
    }

    static func testDuplicatePrefilterAndPreferredKeep(tempRoot: URL) throws {
        try check(DuplicateFinder.passesSizePrefilter(1000, 900), "10% delta should pass 25% prefilter")
        try check(!DuplicateFinder.passesSizePrefilter(1000, 500), "50% delta should fail 25% prefilter")

        let now = Date()
        let smallRes = MediaLibraryItem(
            id: "small",
            url: tempRoot.appendingPathComponent("small.jpg"),
            kind: .photo,
            fileSize: 500_000,
            modifiedAt: now,
            pixelSize: PixelSize(width: 800, height: 600),
            captureDate: now,
            dateSource: .exif
        )
        let largeRes = MediaLibraryItem(
            id: "large",
            url: tempRoot.appendingPathComponent("large.jpg"),
            kind: .photo,
            fileSize: 400_000,
            modifiedAt: now.addingTimeInterval(-100),
            pixelSize: PixelSize(width: 1920, height: 1080),
            captureDate: now,
            dateSource: .exif
        )

        let keep = DuplicateFinder.preferredKeepItem(in: [smallRes, largeRes])
        try check(keep?.id == "large", "Expected group to prefer larger resolution over fileSize")
    }

    static func testDuplicateFinderCorpusWithSuffixesAndLivePhotoExclusion(tempRoot: URL) async throws {
        let dir = tempRoot.appendingPathComponent("corpus_case", isDirectory: true)
        let cacheDir = tempRoot.appendingPathComponent("corpus_cache", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let cg = makePatternCGImage(width: 240, height: 180, horizontalStripes: true)
        let original = dir.appendingPathComponent("IMG_0001.jpg")
        let copy1 = dir.appendingPathComponent("IMG_0001 copy.jpg")
        let copy2 = dir.appendingPathComponent("IMG_0001_1.jpg")
        let distinct = dir.appendingPathComponent("IMG_0002.jpg")
        let livePhotoMOV = dir.appendingPathComponent("IMG_0001.mov")

        saveCGImage(cg, to: original, utType: "public.jpeg" as CFString, quality: 0.9)
        try FileManager.default.copyItem(at: original, to: copy1)
        try FileManager.default.copyItem(at: original, to: copy2)
        saveCGImage(makePatternCGImage(width: 240, height: 180, horizontalStripes: false), to: distinct, utType: "public.jpeg" as CFString, quality: 0.9)
        try Data("fake-mov-companion".utf8).write(to: livePhotoMOV)

        let items = try await MediaLibraryIndexer.index(root: dir, cacheDirectory: cacheDir).items
        let result = try await DuplicateFinder.findDuplicates(in: items)

        try check(result.duplicateGroups.count == 1, "Expected 1 duplicate group, got \(result.duplicateGroups.count)")
        let group = result.duplicateGroups[0]
        try check(group.items.count == 3, "Expected 3 JPEG copies in duplicate group, got \(group.items.count)")
        try check(group.items.allSatisfy { $0.kind == .photo }, "MOV companion must NOT be grouped with JPGs")

        let movItem = items.first { $0.url.lastPathComponent == "IMG_0001.mov" }!
        let jpgItem = items.first { $0.url.lastPathComponent == "IMG_0001.jpg" }!
        try check(DuplicateFinder.isLivePhotoCompanionPair(jpgItem, movItem), "Expected JPG+MOV with same basename to be detected as Live Photo companion")

        // Verify computed hashes can be persisted back into index without re-reading.
        let updated = jpgItem.updatingHashes(
            sha256: result.computedSHA256[jpgItem.id],
            pHash: result.computedPHashes[jpgItem.id]
        )
        try check(updated.sha256 != nil && updated.pHash != nil, "Expected updatingHashes to retain computed SHA-256 and pHash")
        try check(!HelpTopic.duplicates.title.isEmpty && !HelpTopic.duplicates.bodyText.isEmpty, "Expected HelpTopic.duplicates to be populated")
    }

    static func testAICosineSimilarity() throws {
        let a: [Float] = [1, 2, 3, 4]
        let b: [Float] = [1, 0, -1, 0]
        let selfSim = AIAnalyzer.cosineSimilarity(a, a)
        let diffSim = AIAnalyzer.cosineSimilarity(a, b)
        try check(abs(selfSim - 1.0) < 1e-5, "Expected cosineSelf == 1.0, got \(selfSim)")
        try check(diffSim < 0.5, "Expected cosineDifferent < 0.5, got \(diffSim)")
    }

    static func testLaplacianSharpnessOrderingAndPickBestOfSeries(tempRoot: URL) throws {
        let sharpCG = makePatternCGImage(width: 256, height: 256, horizontalStripes: true)
        let flatCS = CGColorSpaceCreateDeviceRGB()
        let flatCtx = CGContext(
            data: nil,
            width: 256,
            height: 256,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: flatCS,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )!
        flatCtx.setFillColor(red: 0.5, green: 0.5, blue: 0.5, alpha: 1)
        flatCtx.fill(CGRect(x: 0, y: 0, width: 256, height: 256))
        let flatCG = flatCtx.makeImage()!

        let sharpScore = AIAnalyzer.laplacianSharpness(sharpCG)
        let flatScore = AIAnalyzer.laplacianSharpness(flatCG)
        try check(sharpScore > flatScore, "Expected sharp image (\(sharpScore)) > flat image (\(flatScore))")

        let now = Date()
        let blurryOpen = MediaLibraryItem(
            id: "blurry",
            url: tempRoot.appendingPathComponent("1.jpg"),
            kind: .photo,
            fileSize: 2000,
            modifiedAt: now,
            pixelSize: PixelSize(width: 1920, height: 1080),
            captureDate: now,
            dateSource: .exif
        )
        let sharpClosedEyes = MediaLibraryItem(
            id: "closed",
            url: tempRoot.appendingPathComponent("2.jpg"),
            kind: .photo,
            fileSize: 2000,
            modifiedAt: now,
            pixelSize: PixelSize(width: 1920, height: 1080),
            captureDate: now,
            dateSource: .exif
        )
        let sharpOpenEyes = MediaLibraryItem(
            id: "best",
            url: tempRoot.appendingPathComponent("3.jpg"),
            kind: .photo,
            fileSize: 1500,
            modifiedAt: now,
            pixelSize: PixelSize(width: 1920, height: 1080),
            captureDate: now,
            dateSource: .exif
        )

        let picked = AIAnalyzer.pickBestOfSeries(
            [blurryOpen, sharpClosedEyes, sharpOpenEyes],
            sharpnessScores: ["blurry": 10.0, "closed": 200.0, "best": 150.0],
            eyesScores: ["blurry": 1.0, "closed": 0.2, "best": 0.95]
        )
        try check(picked?.id == "best", "Expected pickBestOfSeries to prefer sharp frame with open eyes, got \(picked?.id ?? "nil")")
    }

    static func testAICategoryClassificationAndFilter(tempRoot: URL) throws {
        let now = Date()
        let doc = MediaLibraryItem(
            id: "doc",
            url: tempRoot.appendingPathComponent("doc.png"),
            kind: .photo,
            fileSize: 100,
            modifiedAt: now,
            captureDate: now,
            dateSource: .fileDate,
            textLength: 250
        )
        let person = MediaLibraryItem(
            id: "person",
            url: tempRoot.appendingPathComponent("person.jpg"),
            kind: .photo,
            fileSize: 100,
            modifiedAt: now,
            captureDate: now,
            dateSource: .exif,
            sceneLabels: [SceneLabel(text: "portrait", confidence: 0.9)]
        )
        let nature = MediaLibraryItem(
            id: "nature",
            url: tempRoot.appendingPathComponent("nature.jpg"),
            kind: .photo,
            fileSize: 100,
            modifiedAt: now,
            captureDate: now,
            dateSource: .exif,
            sceneLabels: [SceneLabel(text: "mountain", confidence: 0.8)]
        )

        try check(AIAnalyzer.category(for: doc) == .documentsAndScreenshots, "Expected documents category for textLength > 200")
        try check(AIAnalyzer.category(for: person) == .people, "Expected people category")
        try check(AIAnalyzer.category(for: nature) == .nature, "Expected nature category")

        let filtered = MediaLibraryIndexer.filter([doc, person, nature], with: LibraryFilter(category: .people))
        try check(filtered.map(\.id) == ["person"], "Expected category filter to return only person")
    }

    static func testVisionAnalyzeSmokeOrSkip(tempRoot: URL) async -> TestOutcome {
        let dir = tempRoot.appendingPathComponent("vision_smoke", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let imgURL = dir.appendingPathComponent("sample.jpg")
        saveCGImage(makePatternCGImage(width: 256, height: 256, horizontalStripes: true), to: imgURL, utType: "public.jpeg" as CFString, quality: 0.9)

        let annotations = await AIAnalyzer.analyze(imageAt: imgURL)
        if annotations.featurePrint != nil {
            print("PASS: testVisionAnalyzeSmokeOrSkip (featurePrint count=\(annotations.featurePrint?.count ?? 0))")
            return .passed
        } else {
            print("SKIP: testVisionAnalyzeSmokeOrSkip (Vision featurePrint unavailable in current runtime)")
            return .skipped
        }
    }

    static func testFilterByDateRangeAndDuplicates(tempRoot: URL) throws {
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        let items: [MediaLibraryItem] = [
            MediaLibraryItem(
                id: "d1",
                url: tempRoot.appendingPathComponent("a.jpg"),
                kind: .photo,
                fileSize: 100,
                modifiedAt: base,
                captureDate: base,
                dateSource: .exif,
                gps: GeoCoordinate(lat: 55.75, lon: 37.61),
                gpsHorizontalAccuracy: 12.0
            ),
            MediaLibraryItem(
                id: "d2",
                url: tempRoot.appendingPathComponent("b.jpg"),
                kind: .photo,
                fileSize: 100,
                modifiedAt: base,
                captureDate: base.addingTimeInterval(3600),
                dateSource: .exif,
                gps: GeoCoordinate(lat: 55.75, lon: 37.61),
                gpsHorizontalAccuracy: 150.0 // >= 100m unreliable
            ),
            MediaLibraryItem(
                id: "d3",
                url: tempRoot.appendingPathComponent("c.jpg"),
                kind: .photo,
                fileSize: 100,
                modifiedAt: base,
                captureDate: base.addingTimeInterval(86_400),
                dateSource: .exif
            )
        ]

        let rangeFiltered = MediaLibraryIndexer.filter(
            items,
            with: LibraryFilter(dateFrom: base, dateTo: base.addingTimeInterval(7200))
        )
        try check(rangeFiltered.map(\.id) == ["d1", "d2"], "Expected date range filter to return d1 and d2")

        let dupFiltered = MediaLibraryIndexer.filter(
            items,
            with: LibraryFilter(onlyWithDuplicates: true),
            duplicateItemIDs: ["d2", "d3"]
        )
        try check(dupFiltered.map(\.id) == ["d2", "d3"], "Expected duplicates filter to match d2 and d3")

        let reliableGPS = MediaLibraryIndexer.filter(items, with: LibraryFilter(onlyWithGPS: true))
        try check(reliableGPS.map(\.id) == ["d1"], "Expected GPS accuracy >= 100m to be filtered out")
        try check(!HelpTopic.gallery.title.isEmpty && !HelpTopic.gallery.bodyText.isEmpty, "Expected HelpTopic.gallery")
    }

    static func testGPSCentroidAndLocationClustering(tempRoot: URL) throws {
        let coords = [
            GeoCoordinate(lat: 10.0, lon: 20.0),
            GeoCoordinate(lat: 14.0, lon: 24.0)
        ]
        let centroid = GeoCoordinate.centroid(of: coords)
        try check(centroid == GeoCoordinate(lat: 12.0, lon: 22.0), "Expected centroid (12, 22)")
        try check(GeoCoordinate.centroid(of: []) == nil, "Expected nil centroid for empty list")

        let now = Date()
        let items: [MediaLibraryItem] = [
            MediaLibraryItem(
                id: "g1",
                url: tempRoot.appendingPathComponent("1.jpg"),
                kind: .photo,
                fileSize: 100,
                modifiedAt: now,
                captureDate: now,
                dateSource: .exif,
                gps: GeoCoordinate(lat: 55.751, lon: 37.611),
                gpsHorizontalAccuracy: 15
            ),
            MediaLibraryItem(
                id: "g2",
                url: tempRoot.appendingPathComponent("2.jpg"),
                kind: .photo,
                fileSize: 100,
                modifiedAt: now,
                captureDate: now,
                dateSource: .exif,
                gps: GeoCoordinate(lat: 55.753, lon: 37.613),
                gpsHorizontalAccuracy: 20
            ),
            MediaLibraryItem(
                id: "g3",
                url: tempRoot.appendingPathComponent("3.jpg"),
                kind: .photo,
                fileSize: 100,
                modifiedAt: now,
                captureDate: now,
                dateSource: .exif,
                gps: GeoCoordinate(lat: 40.712, lon: -74.006),
                gpsHorizontalAccuracy: 10
            )
        ]

        let clusters = MediaLibraryIndexer.clusterByLocation(items, gridDegrees: 0.05)
        try check(clusters.count == 2, "Expected 2 geo clusters, got \(clusters.count)")
        try check(clusters[0].items.count == 2, "Expected largest cluster to have 2 items")
    }

    static func testStripGPSOnlyKeepsExif(tempRoot: URL) async throws {
        let dir = tempRoot.appendingPathComponent("strip_gps_case", isDirectory: true)
        let outDir = dir.appendingPathComponent("out", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        let srcURL = dir.appendingPathComponent("with_gps.jpg")
        createTestJPEG(at: srcURL, width: 400, height: 300, orientation: 1, exifDate: "2024:06:15 10:20:30")
        let srcProps = imageProperties(at: srcURL)
        try check(srcProps[kCGImagePropertyGPSDictionary] != nil, "Source JPEG should have GPS")

        var settings = ProcessingSettings()
        settings.preserveMetadata = true
        settings.stripGPSOnly = true
        settings.photoFormat = .jpeg
        settings.photoMaxDimension = .original
        settings.photoQuality = 80

        let item = MediaItem(
            url: srcURL,
            relativeSubfolder: "",
            kind: .photo,
            fileSize: (try? srcURL.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
        )
        let destURL = outDir.appendingPathComponent("stripped.jpg")
        let tracker = ActiveProcessTracker()
        _ = try await MediaProcessor.processPreparedItem(
            item,
            destURL: destURL,
            captureDate: Date(),
            videoInfo: nil,
            settings: settings,
            ffmpegPath: nil,
            tracker: tracker
        )

        let destProps = imageProperties(at: destURL)
        try check(destProps[kCGImagePropertyGPSDictionary] == nil, "Expected GPS dictionary to be stripped")
        let exif = destProps[kCGImagePropertyExifDictionary] as? [CFString: Any]
        try check(exif?[kCGImagePropertyExifDateTimeOriginal] as? String == "2024:06:15 10:20:30", "Expected EXIF DateTimeOriginal to be preserved")
    }

    static func testSizeEstimateClamps() throws {
        var settings = ProcessingSettings()
        settings.preset = .balanced

        let tooSmallHistory = CompressionStats(sampleCount: 5, totalBytesBefore: 10_000, totalBytesAfter: 10) // ratio 0.001 < 0.05
        let estMin = SizeEstimator.estimateOutputBytes(inputBytes: 1_000_000, settings: settings, history: tooSmallHistory)
        try check(estMin == 50_000, "Expected estimate clamped to minRatio 5% (50_000), got \(estMin)")

        let tooLargeHistory = CompressionStats(sampleCount: 5, totalBytesBefore: 10_000, totalBytesAfter: 25_000) // ratio 2.5 > 1.0
        let estMax = SizeEstimator.estimateOutputBytes(inputBytes: 1_000_000, settings: settings, history: tooLargeHistory)
        try check(estMax == 1_000_000, "Expected estimate clamped to maxRatio 100% (1_000_000), got \(estMax)")

        let fallback = SizeEstimator.estimateOutputBytes(inputBytes: 1_000_000, settings: settings, history: nil)
        try check(fallback == 420_000, "Expected default balanced ratio 0.42 (420_000), got \(fallback)")

        settings.preset = .noCompression
        let noComp = SizeEstimator.estimateOutputBytes(inputBytes: 1_000_000, settings: settings, history: tooSmallHistory)
        try check(noComp == 1_000_000, "Expected noCompression to estimate 100%, got \(noComp)")

        settings.preset = .custom
        settings.photoQuality = 60
        let customLow = SizeEstimator.estimateOutputBytes(photoBytes: 1_000_000, videoBytes: 0, settings: settings, history: tooSmallHistory)
        settings.photoQuality = 95
        let customHigh = SizeEstimator.estimateOutputBytes(photoBytes: 1_000_000, videoBytes: 0, settings: settings, history: tooSmallHistory)
        try check(customHigh > customLow, "Expected custom estimate to increase with photoQuality (\(customLow) -> \(customHigh))")

        settings.videoFormat = .mp4H264
        let estH264 = SizeEstimator.estimateOutputBytes(photoBytes: 0, videoBytes: 1_000_000, settings: settings)
        settings.videoFormat = .mp4HEVC
        let estHEVC = SizeEstimator.estimateOutputBytes(photoBytes: 0, videoBytes: 1_000_000, settings: settings)
        try check(estHEVC < estH264, "Expected H.265 estimate (\(estHEVC)) to be smaller than H.264 (\(estH264))")
    }

    static func testPreviewShrinksAtQ85(tempRoot: URL) throws {
        let dir = tempRoot.appendingPathComponent("preview_case", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let pngURL = dir.appendingPathComponent("sample.png")
        let cg = makePatternCGImage(width: 800, height: 600, horizontalStripes: true)
        saveCGImage(cg, to: pngURL, utType: "public.png" as CFString, quality: nil)

        let q95 = ComparisonPreview.generatePreview(for: pngURL, maxDimension: 800, quality: 95, format: .jpeg)
        let q85 = ComparisonPreview.generatePreview(for: pngURL, maxDimension: 800, quality: 85, format: .jpeg)
        let q60 = ComparisonPreview.generatePreview(for: pngURL, maxDimension: 800, quality: 60, format: .jpeg)

        try check(q95 != nil && q85 != nil && q60 != nil, "Expected valid in-memory previews")
        try check(q85!.compressedBytes < q95!.compressedBytes, "Expected q85 (\(q85!.compressedBytes)) < q95 (\(q95!.compressedBytes))")
        try check(q60!.compressedBytes < q85!.compressedBytes, "Expected q60 (\(q60!.compressedBytes)) < q85 (\(q85!.compressedBytes))")
    }

    static func testFaceBlurKeepsDimensions(tempRoot: URL) throws {
        let dir = tempRoot.appendingPathComponent("blur_case", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let cg = makePatternCGImage(width: 640, height: 480, horizontalStripes: true)
        let blurredCG = FaceBlurrer.blurRegions([CGRect(x: 100, y: 100, width: 180, height: 180)], in: cg, blurRadius: 20)
        try check(blurredCG != nil, "Expected blurRegions to produce CGImage")
        try check(blurredCG!.width == 640 && blurredCG!.height == 480, "Expected blurred dimensions 640x480")

        let srcURL = dir.appendingPathComponent("portrait.jpg")
        saveCGImage(cg, to: srcURL, utType: "public.jpeg" as CFString, quality: 0.9)
        let result = try FaceBlurrer.blurFaces(at: srcURL, blurRadius: 20)
        try check(FileManager.default.fileExists(atPath: result.outputURL.path), "Expected _blurred file on disk")
        try check(result.outputURL.lastPathComponent == "portrait_blurred.jpg", "Expected portrait_blurred.jpg")
        try check(result.pixelSize == PixelSize(width: 640, height: 480), "Expected preserved 640x480 size")
        try check(!HelpTopic.comparisonPreview.title.isEmpty && !HelpTopic.faceBlur.title.isEmpty, "Expected E1/E3 HelpTopics")
    }

    static func testVisionFaceDetectSmokeOrSkip() -> TestOutcome {
        let cg = makePatternCGImage(width: 320, height: 320, horizontalStripes: false)
        let rects = FaceBlurrer.detectFaceRects(in: cg)
        if rects.isEmpty {
            print("SKIP: testVisionFaceDetectSmokeOrSkip (no synthetic faces detected / runtime fallback)")
            return .skipped
        } else {
            print("PASS: testVisionFaceDetectSmokeOrSkip (rects=\(rects.count))")
            return .passed
        }
    }

    static func testHTMLGalleryContainsAllItems(tempRoot: URL) async throws {
        let root = tempRoot.appendingPathComponent("html_case", isDirectory: true)
        let mediaDir = root.appendingPathComponent("media", isDirectory: true)
        let cacheDir = root.appendingPathComponent("cache", isDirectory: true)
        let htmlOut = root.appendingPathComponent("export_html", isDirectory: true)
        try FileManager.default.createDirectory(at: mediaDir, withIntermediateDirectories: true)

        let p1 = mediaDir.appendingPathComponent("sunset_&_sea.jpg")
        let p2 = mediaDir.appendingPathComponent("mountain.png")
        saveCGImage(makePatternCGImage(width: 400, height: 300, horizontalStripes: true), to: p1, utType: "public.jpeg" as CFString, quality: 0.9)
        saveCGImage(makePatternCGImage(width: 400, height: 300, horizontalStripes: false), to: p2, utType: "public.png" as CFString, quality: nil)

        let items = try await MediaLibraryIndexer.index(root: mediaDir, cacheDirectory: cacheDir).items
        let thumbCache = ThumbnailCache(cacheDirectory: cacheDir)
        let result = try await HTMLGalleryExporter.export(items: items, to: htmlOut, thumbnailCache: thumbCache)

        try check(result.exportedCount == 2, "Expected 2 exported items, got \(result.exportedCount)")
        try check(FileManager.default.fileExists(atPath: result.indexURL.path), "Expected index.html")
        let html = try String(contentsOf: result.indexURL, encoding: .utf8)
        try check(html.contains("sunset_&amp;_sea.jpg"), "Expected escaped filename in HTML")
        try check(html.contains("mountain.png"), "Expected mountain.png in HTML")
        try check(html.contains("loading=\"lazy\""), "Expected lazy loading attribute")
        try check(!html.contains("http://") && !html.contains("https://"), "Expected offline HTML with no external URLs")
        try check(!HelpTopic.exportTools.title.isEmpty, "Expected HelpTopic.exportTools")
    }

    static func testSlideshowDuration(tempRoot: URL) async throws -> TestOutcome {
        try check(SlideshowExporter.clampedSecondsPerPhoto(0.5) >= 2.0, "Seconds per photo must be >= 2.0")

        guard let ffmpeg = MediaProcessor.findExecutable(named: "ffmpeg"),
              let ffprobe = MediaProcessor.findExecutable(named: "ffprobe") else {
            print("SKIP: testSlideshowDuration (ffmpeg/ffprobe not found)")
            return .skipped
        }

        let dir = tempRoot.appendingPathComponent("slideshow_case", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let img1 = dir.appendingPathComponent("slide1.jpg")
        let img2 = dir.appendingPathComponent("slide2.jpg")
        saveCGImage(makePatternCGImage(width: 640, height: 480, horizontalStripes: true), to: img1, utType: "public.jpeg" as CFString, quality: 0.9)
        saveCGImage(makePatternCGImage(width: 640, height: 480, horizontalStripes: false), to: img2, utType: "public.jpeg" as CFString, quality: 0.9)

        let now = Date()
        let items = [
            MediaLibraryItem(id: "s1", url: img1, kind: .photo, fileSize: 1000, modifiedAt: now, captureDate: now, dateSource: .exif),
            MediaLibraryItem(id: "s2", url: img2, kind: .photo, fileSize: 1000, modifiedAt: now, captureDate: now, dateSource: .exif)
        ]

        let outVideo = dir.appendingPathComponent("slideshow.mp4")
        let res = try await SlideshowExporter.export(
            items: items,
            to: outVideo,
            secondsPerPhoto: 1.0, // should clamp to 2.0 -> total ~4.0s
            resolution: PixelSize(width: 640, height: 480),
            ffmpegPath: ffmpeg
        )
        try check(FileManager.default.fileExists(atPath: res.outputURL.path), "Expected slideshow.mp4")
        try check(res.expectedDurationSeconds >= 4.0, "Expected >= 4.0s total duration for 2 slides")

        let meta = await MetadataExtractor.captureDateAndVideoInfo(
            for: MediaItem(url: outVideo, relativeSubfolder: "", kind: .video, fileSize: 1),
            ffprobePath: ffprobe
        )
        let actualDuration = meta.videoInfo?.durationSeconds ?? 0
        try check(actualDuration >= 3.8, "Expected ffprobe duration >= 3.8s, got \(actualDuration)")
        print("PASS: testSlideshowDuration (duration=\(String(format: "%.2f", actualDuration))s)")
        return .passed
    }

    static func testSlideshowSinglePhotoAndEmptyError(tempRoot: URL) async throws -> TestOutcome {
        let dir = tempRoot.appendingPathComponent("slideshow_edge_case", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let now = Date()
        let videoOnly = [
            MediaLibraryItem(id: "v1", url: dir.appendingPathComponent("clip.mp4"), kind: .video, fileSize: 100, modifiedAt: now, captureDate: now, dateSource: .videoTag)
        ]

        var threwNoPhotos = false
        do {
            _ = try await SlideshowExporter.export(items: videoOnly, to: dir.appendingPathComponent("empty.mp4"))
        } catch SlideshowExportError.noPhotosProvided {
            threwNoPhotos = true
        } catch SlideshowExportError.ffmpegNotFound {
            print("SKIP: testSlideshowSinglePhotoAndEmptyError (ffmpeg not found)")
            return .skipped
        }
        try check(threwNoPhotos, "Expected noPhotosProvided when only video items are passed")

        guard let ffmpeg = MediaProcessor.findExecutable(named: "ffmpeg"),
              let ffprobe = MediaProcessor.findExecutable(named: "ffprobe") else {
            print("SKIP: testSlideshowSinglePhotoAndEmptyError (ffmpeg/ffprobe not found)")
            return .skipped
        }

        let img1 = dir.appendingPathComponent("single.jpg")
        saveCGImage(makePatternCGImage(width: 640, height: 480, horizontalStripes: true), to: img1, utType: "public.jpeg" as CFString, quality: 0.9)
        let singlePhoto = MediaLibraryItem(id: "p1", url: img1, kind: .photo, fileSize: 1000, modifiedAt: now, captureDate: now, dateSource: .exif)
        let outURL = dir.appendingPathComponent("single.mp4")

        let res = try await SlideshowExporter.export(
            items: [singlePhoto, videoOnly[0]],
            to: outURL,
            secondsPerPhoto: 2.0,
            resolution: PixelSize(width: 640, height: 480),
            ffmpegPath: ffmpeg
        )
        try check(res.photoCount == 1, "Expected 1 photo in slideshow")
        let meta = await MetadataExtractor.captureDateAndVideoInfo(
            for: MediaItem(url: outURL, relativeSubfolder: "", kind: .video, fileSize: 1),
            ffprobePath: ffprobe
        )
        let dur = meta.videoInfo?.durationSeconds ?? 0
        try check(dur >= 1.9, "Expected single-photo slideshow duration >= 1.9s, got \(dur)")
        print("PASS: testSlideshowSinglePhotoAndEmptyError (duration=\(String(format: "%.2f", dur))s)")
        return .passed
    }

    static func testStripGPSOnlyBloatGuardDoesNotKeepOriginal(tempRoot: URL) async throws {
        let dir = tempRoot.appendingPathComponent("strip_gps_bloat", isDirectory: true)
        let outDir = dir.appendingPathComponent("out", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        let srcURL = dir.appendingPathComponent("small_with_gps.jpg")
        createTestJPEG(at: srcURL, width: 400, height: 300, orientation: 1, exifDate: "2024:06:15 10:20:30")

        // Re-encode at higher quality (95) so encodedSize >= originalSize, triggering bloat-guard check.
        var settings = ProcessingSettings()
        settings.preserveMetadata = true
        settings.stripGPSOnly = true
        settings.avoidBloatingSameFormat = true
        settings.photoFormat = .jpeg
        settings.photoMaxDimension = .original
        settings.photoQuality = 95

        let item = MediaItem(
            url: srcURL,
            relativeSubfolder: "",
            kind: .photo,
            fileSize: (try? srcURL.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
        )
        let destURL = outDir.appendingPathComponent("out.jpg")
        let outcome = try await MediaProcessor.processPreparedItem(
            item,
            destURL: destURL,
            captureDate: Date(),
            videoInfo: nil,
            settings: settings,
            ffmpegPath: nil,
            tracker: ActiveProcessTracker()
        )
        try check(!outcome.keptOriginal, "Expected bloat-guard NOT to keep original when stripGPSOnly is enabled")
        let props = imageProperties(at: destURL)
        try check(props[kCGImagePropertyGPSDictionary] == nil, "Expected GPS stripped even when quality >= source")
    }

    static func testFaceBlurPortraitOrientation(tempRoot: URL) throws {
        let dir = tempRoot.appendingPathComponent("blur_portrait", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let srcURL = dir.appendingPathComponent("portrait_rot6.jpg")
        createTestJPEG(at: srcURL, width: 400, height: 300, orientation: 6, exifDate: "2024:06:15 10:20:30")

        let result = try FaceBlurrer.blurFaces(at: srcURL, blurRadius: 20)
        try check(result.pixelSize == PixelSize(width: 300, height: 400), "Expected oriented 300x400 output, got \(result.pixelSize)")
    }

    static func testHTMLGalleryWithVideoPlaceholder(tempRoot: URL) async throws {
        let dir = tempRoot.appendingPathComponent("html_video_case", isDirectory: true)
        let outDir = dir.appendingPathComponent("out", isDirectory: true)
        let cacheDir = dir.appendingPathComponent("cache", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let now = Date()
        let fakeVideo = dir.appendingPathComponent("missing_clip.mp4")
        try Data("not-a-real-video".utf8).write(to: fakeVideo)
        let items = [
            MediaLibraryItem(id: "vid1", url: fakeVideo, kind: .video, fileSize: 16, modifiedAt: now, captureDate: now, dateSource: .fileDate)
        ]

        let thumbCache = ThumbnailCache(cacheDirectory: cacheDir, ffmpegPath: nil)
        let res = try await HTMLGalleryExporter.export(items: items, to: outDir, thumbnailCache: thumbCache)
        let html = try String(contentsOf: res.indexURL, encoding: .utf8)
        try check(html.contains("<div class=\"placeholder\">Видео</div>"), "Expected video placeholder in HTML when thumbnail unavailable")
    }

    static func testThumbnailCacheVideoAndStaleInvalidation(tempRoot: URL) async throws -> TestOutcome {
        let dir = tempRoot.appendingPathComponent("thumb_stale", isDirectory: true)
        let cacheDir = tempRoot.appendingPathComponent("thumb_stale_cache", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let photoURL = dir.appendingPathComponent("mutable.png")
        createPatternPNG(at: photoURL, width: 400, height: 400, horizontalStripes: true)
        let t1 = Date().addingTimeInterval(-100)
        let cache = ThumbnailCache(cacheDirectory: cacheDir)
        let item1 = MediaLibraryItem(id: "m1", url: photoURL, kind: .photo, fileSize: 100, modifiedAt: t1, captureDate: t1, dateSource: .fileDate)
        let thumb1 = await cache.thumbnail(for: item1)
        try check(thumb1 != nil, "Expected initial thumbnail")
        let firstMtime = (try? thumb1!.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date.distantPast

        // Simulate file modified in the future relative to cached thumbnail.
        let futureMtime = firstMtime.addingTimeInterval(60)
        let item2 = MediaLibraryItem(id: "m1", url: photoURL, kind: .photo, fileSize: 100, modifiedAt: futureMtime, captureDate: futureMtime, dateSource: .fileDate)
        let thumb2 = await cache.thumbnail(for: item2)
        try check(thumb2 != nil, "Expected regenerated thumbnail on newer modifiedAt")

        guard let ffmpeg = MediaProcessor.findExecutable(named: "ffmpeg") else {
            print("SKIP: testThumbnailCacheVideoAndStaleInvalidation video part (ffmpeg not found)")
            return .skipped
        }
        let img = dir.appendingPathComponent("frame.jpg")
        saveCGImage(makePatternCGImage(width: 320, height: 240, horizontalStripes: true), to: img, utType: "public.jpeg" as CFString, quality: 0.9)
        let vidURL = dir.appendingPathComponent("short.mp4")
        let slideRes = try await SlideshowExporter.export(
            items: [MediaLibraryItem(id: "f1", url: img, kind: .photo, fileSize: 100, modifiedAt: t1, captureDate: t1, dateSource: .exif)],
            to: vidURL,
            secondsPerPhoto: 2.0,
            resolution: PixelSize(width: 320, height: 240),
            ffmpegPath: ffmpeg
        )
        let vidItem = MediaLibraryItem(id: "v_thumb", url: slideRes.outputURL, kind: .video, fileSize: 100, modifiedAt: t1, captureDate: t1, dateSource: .videoTag)
        let vidThumb = await cache.thumbnail(for: vidItem)
        try check(vidThumb != nil && FileManager.default.fileExists(atPath: vidThumb!.path), "Expected video thumbnail generated via ffmpeg")
        print("PASS: testThumbnailCacheVideoAndStaleInvalidation")
        return .passed
    }

    @MainActor
    static func testActivityCoordinatorCancelAllWaits() async throws {
        let coordinator = ActivityCoordinator()
        try check(!coordinator.hasActiveWork, "Expected empty ActivityCoordinator initially")
        try check(coordinator.activeJobs.isEmpty, "Expected no activeJobs initially")

        // Empty cancelAllAndWait should be a no-op
        await coordinator.cancelAllAndWait()

        var completed: [String] = []
        var job1ID: UUID!
        var job2ID: UUID!
        var job3ID: UUID!

        job1ID = coordinator.register(kind: .processing, title: "Job 1") {
            try? await Task.sleep(nanoseconds: 40_000_000)
            completed.append("job1")
            coordinator.unregister(job1ID)
        }
        job2ID = coordinator.register(kind: .indexing, title: "Job 2") {
            try? await Task.sleep(nanoseconds: 60_000_000)
            completed.append("job2")
            coordinator.unregister(job2ID)
        }
        // Job 3 does not unregister inside cancel, testing manual unregister afterwards
        job3ID = coordinator.register(kind: .duplicateScan, title: "Job 3") {
            try? await Task.sleep(nanoseconds: 20_000_000)
            completed.append("job3")
        }

        // Re-registering same ID updates in place without duplicating
        let updatedID = coordinator.register(ActiveJob(id: job3ID, kind: .duplicateScan, title: "Job 3 Updated") {
            try? await Task.sleep(nanoseconds: 20_000_000)
            completed.append("job3-updated")
        })
        try check(updatedID == job3ID, "Expected re-register to preserve job ID")
        try check(coordinator.hasActiveWork, "Expected hasActiveWork == true when jobs are registered")
        try check(coordinator.activeJobs.count == 3, "Expected 3 active jobs, got \(coordinator.activeJobs.count)")
        try check(coordinator.activeJobs.last?.title == "Job 3 Updated", "Expected updated job title")

        await coordinator.cancelAllAndWait()

        try check(
            Set(completed) == ["job1", "job2", "job3-updated"],
            "Expected all cancel handlers to finish before cancelAllAndWait() returns, got \(completed)"
        )
        try check(coordinator.activeJobs.map(\.id) == [job3ID], "Expected job1 and job2 unregistered during cancel, leaving only job3")
        try check(coordinator.hasActiveWork, "Expected hasActiveWork == true while job3 remains registered")

        coordinator.unregister(job3ID)
        try check(!coordinator.hasActiveWork, "Expected hasActiveWork == false after unregistering last job")
        try check(coordinator.activeJobs.isEmpty, "Expected activeJobs to be empty after unregistering last job")
    }

    @MainActor
    static func testTerminateBlockedWhileActive() async throws {
        try check(
            TerminatePolicy.decide(activeJobs: []) == .immediate,
            "Expected .immediate when no active jobs"
        )

        let d1 = ActiveJobDescriptor(kind: .processing, title: "Optimize")
        let d2 = ActiveJobDescriptor(kind: .aiAnalysis, title: "AI")

        try check(
            TerminatePolicy.decide(activeJobs: [d1]) == .ask(activeCount: 1),
            "Expected .ask(activeCount: 1) when 1 job is active"
        )
        try check(
            TerminatePolicy.decide(activeJobs: [d1, d2]) == .ask(activeCount: 2),
            "Expected .ask(activeCount: 2) when 2 jobs are active"
        )

        let coordinator = ActivityCoordinator()
        let id = coordinator.register(kind: .faceBlur, title: "Blur") {}
        try check(
            TerminatePolicy.decide(activeJobs: coordinator.activeJobs) == .ask(activeCount: 1),
            "Expected coordinator with active job to block immediate termination"
        )

        coordinator.unregister(id)
        try check(
            TerminatePolicy.decide(activeJobs: coordinator.activeJobs) == .immediate,
            "Expected coordinator after unregister to allow immediate termination"
        )
    }

    static func testActiveProcessTrackerForceKillOnTimeout() async throws {
        let tracker = ActiveProcessTracker()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "trap '' TERM; sleep 60"]

        try process.run()
        // Allow /bin/sh to install the SIGTERM trap before cancelAll() sends SIGTERM.
        try? await Task.sleep(nanoseconds: 50_000_000)

        let id = tracker.register(process)
        defer {
            if process.isRunning {
                Darwin.kill(process.processIdentifier, SIGKILL)
            }
            tracker.unregister(id)
        }

        try check(tracker.activeCount == 1, "Expected activeCount == 1 after register")
        tracker.cancelAll()
        try check(tracker.isCancelled, "Expected tracker.isCancelled == true after cancelAll()")

        let exitedCleanly = await tracker.waitForAllToExit(timeout: 0.3)
        try check(!exitedCleanly, "Expected waitForAllToExit to time out and trigger forceKillAll()")

        process.waitUntilExit()
        tracker.unregister(id)

        try check(!process.isRunning, "Expected process to be killed by SIGKILL")
        try check(tracker.activeCount == 0, "Expected activeCount == 0 after unregister")
    }

    static func testTempArtifactCleanerRemovesOnlyKnownFiles(tempRoot: URL) throws {
        let fm = FileManager.default
        let dir = tempRoot.appendingPathComponent("cleaner-\(UUID().uuidString)", isDirectory: true)
        let nested = dir.appendingPathComponent("nested", isDirectory: true)
        try fm.createDirectory(at: nested, withIntermediateDirectories: true)

        let runID = UUID()
        let otherID = UUID()

        let ownPart = dir.appendingPathComponent(".photo.jpg.ogpart.\(runID.uuidString).\(UUID().uuidString)")
        let ownTemp = dir.appendingPathComponent("\(UUID().uuidString).\(runID.uuidString).mp4")
        let ownNested = nested.appendingPathComponent(".nested.jpg.ogpart.\(runID.uuidString).\(UUID().uuidString)")
        let foreignPart = dir.appendingPathComponent(".other.jpg.ogpart.\(otherID.uuidString).\(UUID().uuidString)")
        let normalPhoto = dir.appendingPathComponent("photo.jpg")

        for url in [ownPart, ownTemp, ownNested, foreignPart, normalPhoto] {
            try Data("test".utf8).write(to: url)
        }

        let nonexistent = dir.appendingPathComponent("does-not-exist", isDirectory: true)
        let removed = TempArtifactCleaner.clean(runID: runID, in: [dir, nonexistent])

        try check(removed == 3, "Expected 3 removed artifacts, got \(removed)")
        try check(!fm.fileExists(atPath: ownPart.path), "Expected own .ogpart file to be removed")
        try check(!fm.fileExists(atPath: ownTemp.path), "Expected own temp mp4 file to be removed")
        try check(!fm.fileExists(atPath: ownNested.path), "Expected own nested .ogpart file to be removed")
        try check(fm.fileExists(atPath: foreignPart.path), "Expected foreign .ogpart file to remain")
        try check(fm.fileExists(atPath: normalPhoto.path), "Expected normal photo.jpg to remain")
    }

    static func testJobJournalRoundTrip(tempRoot: URL) throws {
        let storeDir = tempRoot.appendingPathComponent("journal-roundtrip", isDirectory: true)
        let store = JobJournalStore(directory: storeDir)

        var settings = ProcessingSettings()
        settings.preset = .compact
        settings.photoFormat = .heic
        let hash1 = JobJournal.computeSettingsHash(settings)
        let hash2 = JobJournal.computeSettingsHash(settings)
        try check(!hash1.isEmpty && hash1 == hash2, "Expected deterministic non-empty settingsHash")

        let now = Date(timeIntervalSince1970: 1_760_000_000)
        let entry = JobEntry(
            srcPath: "/in/IMG_0001.jpg",
            srcSize: 2048,
            srcModified: now,
            destRelativePath: "2026/IMG_0001.heic",
            destSize: 1024,
            captureDate: now,
            serverRelativePath: "2026/IMG_0001_0.heic",
            localStatus: .done,
            uploadStatus: .done,
            error: nil
        )
        let journal = JobJournal(
            inputRoot: "/in",
            outputRoot: "/out",
            serverRoot: "/Volumes/NAS/Photo",
            settingsHash: hash1,
            startedAt: now,
            updatedAt: now.addingTimeInterval(5),
            interruptedAt: now.addingTimeInterval(4),
            completedAt: nil,
            phase: .uploadingToServer,
            currentEntryIndex: 0,
            entries: [entry]
        )

        try store.save(journal)
        let loaded = try store.load(jobID: journal.jobID)
        try check(loaded == journal, "Expected loaded JobJournal to match saved journal")
    }

    static func testResumeSkipsDoneFiles(tempRoot: URL) throws {
        let fm = FileManager.default
        let root = tempRoot.appendingPathComponent("resume-skip", isDirectory: true)
        let inDir = root.appendingPathComponent("in", isDirectory: true)
        let outDir = root.appendingPathComponent("out", isDirectory: true)
        try fm.createDirectory(at: inDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: outDir, withIntermediateDirectories: true)

        let settings = ProcessingSettings()
        let hash = JobJournal.computeSettingsHash(settings)
        let now = Date(timeIntervalSince1970: 1_760_000_100)

        var entries: [JobEntry] = []
        var currentItems: [(srcPath: String, srcSize: Int64, srcModified: Date)] = []

        for i in 0..<10 {
            let srcURL = inDir.appendingPathComponent("IMG_\(i).jpg")
            let destRel = "IMG_\(i).jpg"
            let destURL = outDir.appendingPathComponent(destRel)
            try Data(repeating: UInt8(i), count: 200).write(to: srcURL)

            let isDone = i < 6
            if isDone {
                try Data(repeating: UInt8(i), count: 120).write(to: destURL)
            }

            entries.append(JobEntry(
                srcPath: srcURL.path,
                srcSize: 200,
                srcModified: now,
                destRelativePath: destRel,
                destSize: isDone ? 120 : nil,
                captureDate: now,
                localStatus: isDone ? .done : .pending
            ))
            currentItems.append((srcPath: srcURL.path, srcSize: 200, srcModified: now))
        }

        let journal = JobJournal(
            inputRoot: inDir.path,
            outputRoot: outDir.path,
            settingsHash: hash,
            startedAt: now,
            updatedAt: now,
            interruptedAt: now,
            phase: .processingMedia,
            entries: entries
        )

        let plan = JobJournal.buildResumePlan(from: journal, currentItems: currentItems, settings: settings)
        try check(!plan.settingsChanged, "Expected settingsChanged == false")
        try check(plan.doneLocalCount == 6, "Expected 6 confirmed done, got \(plan.doneLocalCount)")
        try check(plan.remainingLocalCount == 4, "Expected 4 remaining, got \(plan.remainingLocalCount)")
        try check(plan.prefilledDestRelativePaths.count == 10, "Expected 10 prefilled paths")

        // Verify OutputNameAllocator.reserve prevents _0 collisions when reusing pre-allocated paths
        let allocator = OutputNameAllocator()
        for rel in plan.prefilledDestRelativePaths {
            allocator.reserve(in: outDir, relativePath: rel)
        }
        // Reusing saved destRelativePath directly for remaining item 6..9 gives IMG_6.jpg without _0
        for i in 6..<10 {
            let entry = plan.entriesBySrcPath[currentItems[i].srcPath]!
            let reused = outDir.appendingPathComponent(entry.destRelativePath)
            try check(reused.lastPathComponent == "IMG_\(i).jpg", "Expected no _0 suffix on resumed item, got \(reused.lastPathComponent)")
        }
        // Meanwhile allocating a brand-new item with same name as a reserved path gets _0 (not colliding)
        var settingsOrig = settings
        settingsOrig.namingPreset = .original
        settingsOrig.folderStructure = .flatten
        let extraItem = MediaItem(url: inDir.appendingPathComponent("IMG_6.jpg"), relativeSubfolder: "", kind: .photo, fileSize: 200)
        let extraAlloc = try MediaProcessor.allocateDestination(
            for: extraItem,
            captureDate: now,
            outputRoot: outDir,
            settings: settingsOrig,
            allocator: allocator
        )
        try check(extraAlloc.lastPathComponent == "IMG_6_0.jpg", "Expected reserved path to force _0 only for genuinely new collision, got \(extraAlloc.lastPathComponent)")
    }

    static func testResumeInvalidatesWhenDestMissing(tempRoot: URL) throws {
        let fm = FileManager.default
        let root = tempRoot.appendingPathComponent("resume-missing", isDirectory: true)
        let inDir = root.appendingPathComponent("in", isDirectory: true)
        let outDir = root.appendingPathComponent("out", isDirectory: true)
        try fm.createDirectory(at: inDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: outDir, withIntermediateDirectories: true)

        let settings = ProcessingSettings()
        let hash = JobJournal.computeSettingsHash(settings)
        let now = Date(timeIntervalSince1970: 1_760_000_200)

        var entries: [JobEntry] = []
        var currentItems: [(srcPath: String, srcSize: Int64, srcModified: Date)] = []

        for i in 0..<6 {
            let srcPath = inDir.appendingPathComponent("P_\(i).jpg").path
            let destRel = "P_\(i).jpg"
            let destURL = outDir.appendingPathComponent(destRel)
            if i != 2 {
                // Delete/omit P_2.jpg on disk
                try Data(repeating: 1, count: 80).write(to: destURL)
            }
            entries.append(JobEntry(
                srcPath: srcPath,
                srcSize: 150,
                srcModified: now,
                destRelativePath: destRel,
                destSize: 80,
                captureDate: now,
                localStatus: .done
            ))
            currentItems.append((srcPath: srcPath, srcSize: 150, srcModified: now))
        }

        let journal = JobJournal(
            inputRoot: inDir.path,
            outputRoot: outDir.path,
            settingsHash: hash,
            entries: entries
        )

        let plan = JobJournal.buildResumePlan(from: journal, currentItems: currentItems, settings: settings)
        try check(plan.doneLocalCount == 5, "Expected confirmedLocalDone to drop from 6 to 5 when 1 dest file is missing, got \(plan.doneLocalCount)")
        try check(!plan.confirmedLocalDone.contains(inDir.appendingPathComponent("P_2.jpg").path), "Expected missing dest file not to be confirmed")
    }

    static func testResumeInvalidatesWhenSettingsChanged(tempRoot: URL) throws {
        let root = tempRoot.appendingPathComponent("resume-settings", isDirectory: true)
        var settings1 = ProcessingSettings()
        settings1.photoQuality = 0.85

        var settings2 = settings1
        settings2.photoQuality = 0.75

        let journal = JobJournal(
            inputRoot: root.appendingPathComponent("in").path,
            outputRoot: root.appendingPathComponent("out").path,
            settingsHash: JobJournal.computeSettingsHash(settings1),
            entries: []
        )

        let plan = JobJournal.buildResumePlan(from: journal, currentItems: [], settings: settings2)
        try check(plan.settingsChanged, "Expected settingsChanged == true when settings differ")
    }

    static func testResumeUploadStageOnlyCopiesRemaining(tempRoot: URL) throws {
        let fm = FileManager.default
        let root = tempRoot.appendingPathComponent("resume-upload", isDirectory: true)
        let inDir = root.appendingPathComponent("in", isDirectory: true)
        let outDir = root.appendingPathComponent("out", isDirectory: true)
        let srvDir = root.appendingPathComponent("srv", isDirectory: true)
        try fm.createDirectory(at: inDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: outDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: srvDir, withIntermediateDirectories: true)

        let settings = ProcessingSettings()
        let hash = JobJournal.computeSettingsHash(settings)
        let now = Date(timeIntervalSince1970: 1_760_000_300)

        var entries: [JobEntry] = []
        var currentItems: [(srcPath: String, srcSize: Int64, srcModified: Date)] = []

        for i in 0..<4 {
            let srcPath = inDir.appendingPathComponent("U_\(i).jpg").path
            let destRel = "U_\(i).jpg"
            let destURL = outDir.appendingPathComponent(destRel)
            try Data(repeating: 2, count: 90).write(to: destURL)

            let uploaded = i < 2
            let serverRel: String? = uploaded ? (i == 1 ? "U_1_1.jpg" : destRel) : nil
            if let serverRel {
                try Data(repeating: 2, count: 90).write(to: srvDir.appendingPathComponent(serverRel))
            }

            entries.append(JobEntry(
                srcPath: srcPath,
                srcSize: 100,
                srcModified: now,
                destRelativePath: destRel,
                destSize: 90,
                captureDate: now,
                serverRelativePath: serverRel,
                localStatus: .done,
                uploadStatus: uploaded ? .done : .pending
            ))
            currentItems.append((srcPath: srcPath, srcSize: 100, srcModified: now))
        }

        let journal = JobJournal(
            inputRoot: inDir.path,
            outputRoot: outDir.path,
            serverRoot: srvDir.path,
            settingsHash: hash,
            phase: .uploadingToServer,
            entries: entries
        )

        let plan = JobJournal.buildResumePlan(from: journal, currentItems: currentItems, settings: settings)
        try check(plan.doneLocalCount == 4, "Expected all 4 local done, got \(plan.doneLocalCount)")
        try check(plan.doneUploadCount == 2, "Expected 2 confirmed uploads (including renamed serverRelativePath), got \(plan.doneUploadCount)")
        try check(plan.remainingUploadCount == 2, "Expected 2 remaining uploads, got \(plan.remainingUploadCount)")
    }

    static func testJournalKeepsLastFive(tempRoot: URL) throws {
        let storeDir = tempRoot.appendingPathComponent("journal-prune", isDirectory: true)
        let store = JobJournalStore(directory: storeDir)

        let base = Date(timeIntervalSince1970: 1_760_001_000)
        var idsByAge: [UUID] = []
        for i in 0..<7 {
            let j = JobJournal(
                inputRoot: "/in",
                outputRoot: "/out",
                settingsHash: "h",
                startedAt: base.addingTimeInterval(Double(i)),
                updatedAt: base.addingTimeInterval(Double(i * 10)),
                completedAt: base.addingTimeInterval(Double(i * 10 + 1))
            )
            idsByAge.append(j.jobID)
            try store.save(j)
        }

        store.pruneKeepingLatest(5)
        let remaining = store.listJournals()
        try check(remaining.count == 5, "Expected 5 journals remaining after prune, got \(remaining.count)")
        let expectedNewestIDs = Set(idsByAge.suffix(5))
        try check(Set(remaining.map(\.jobID)) == expectedNewestIDs, "Expected 5 newest journals to remain")
    }

    static func testHelpTopicsExitAndResumePopulated() throws {
        try check(!HelpTopic.safeExit.title.isEmpty && !HelpTopic.safeExit.bodyText.isEmpty, "Expected HelpTopic.safeExit to be populated")
        try check(!HelpTopic.resumeJob.title.isEmpty && !HelpTopic.resumeJob.bodyText.isEmpty, "Expected HelpTopic.resumeJob to be populated")
    }

    private static func makePatternCGImage(width: Int, height: Int, horizontalStripes: Bool) -> CGImage {
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )!
        ctx.setFillColor(red: 0.05, green: 0.05, blue: 0.05, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

        for y in 0..<8 {
            for x in 0..<8 {
                let value: CGFloat
                if horizontalStripes {
                    // Rich 2D gradient + asymmetric blocks (non-degenerate 2D DCT frequencies)
                    value = CGFloat((x * 3 + y * 5) % 11) / 10.0
                } else {
                    // Distinct 2D pattern with inverted/orthogonal structure
                    value = CGFloat(((7 - x) * 7 + y * 2) % 9) / 8.0
                }
                ctx.setFillColor(red: value, green: value * 0.7 + 0.1, blue: 1.0 - value * 0.6, alpha: 1)
                let rect = CGRect(
                    x: CGFloat(x) * CGFloat(width) / 8.0,
                    y: CGFloat(y) * CGFloat(height) / 8.0,
                    width: CGFloat(width) / 8.0,
                    height: CGFloat(height) / 8.0
                )
                ctx.fill(rect)
            }
        }
        return ctx.makeImage()!
    }

    private static func saveCGImage(_ img: CGImage, to url: URL, utType: CFString, quality: Double?) {
        let dest = CGImageDestinationCreateWithURL(url as CFURL, utType, 1, nil)!
        let props: CFDictionary? = quality.map { [kCGImageDestinationLossyCompressionQuality: $0] as CFDictionary }
        CGImageDestinationAddImage(dest, img, props)
        CGImageDestinationFinalize(dest)
    }

    private static func createPatternPNG(at url: URL, width: Int, height: Int, horizontalStripes: Bool) {
        let img = makePatternCGImage(width: width, height: height, horizontalStripes: horizontalStripes)
        saveCGImage(img, to: url, utType: "public.png" as CFString, quality: nil)
    }

    static func testParallelCopyFileWithProgress(tempRoot: URL) async throws {
        let srcDir = tempRoot.appendingPathComponent("parallel_src", isDirectory: true)
        let dstDir = tempRoot.appendingPathComponent("parallel_dst", isDirectory: true)
        try FileManager.default.createDirectory(at: srcDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dstDir, withIntermediateDirectories: true)

        var pairs: [(src: URL, dst: URL, data: Data)] = []
        let chunkSize = 150_000
        for i in 0..<6 {
            let data = Data(repeating: UInt8(0x10 + i), count: chunkSize)
            let src = srcDir.appendingPathComponent("file_\(i).bin")
            let dst = dstDir.appendingPathComponent("sub_\(i % 2)/file_\(i).bin")
            try data.write(to: src)
            pairs.append((src, dst, data))
        }

        let counter = TestCounter()
        let tracker = ActiveProcessTracker()
        let runID = UUID()
        try await withThrowingTaskGroup(of: Void.self) { group in
            for pair in pairs {
                group.addTask {
                    try await MediaProcessor.copyFileWithProgress(
                        from: pair.src,
                        to: pair.dst,
                        captureDate: Date(timeIntervalSince1970: 1_700_000_000),
                        overwriteExisting: false,
                        tracker: tracker,
                        runID: runID,
                        onBytesDelta: { delta in
                            counter.add(delta)
                        }
                    )
                }
            }
            try await group.waitForAll()
        }

        try check(counter.value() == Int64(6 * chunkSize), "Expected total copied bytes \(6 * chunkSize), got \(counter.value())")
        for pair in pairs {
            let copied = try Data(contentsOf: pair.dst)
            try check(copied == pair.data, "Expected copied file \(pair.dst.lastPathComponent) to match source")
        }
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
