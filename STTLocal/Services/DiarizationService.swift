import CoreML
import Foundation

@MainActor
final class DiarizationService: ObservableObject {
    @Published var isModelLoaded = false

    private var segmentationModel: MLModel?
    private var embeddingModel: MLModel?

    // Pyannote segmentation-3.0 parameters
    private let segmentWindowSamples = 160_000 // 10 seconds at 16kHz
    private let segmentStepSamples = 80_000    // 5 second step (50% overlap)
    private let framesPerWindow = 589          // output frames per 10s window
    private let numPowersetClasses = 7         // powerset multi-class output
    private let numLocalSpeakers = 3           // max local speakers per window
    private let sampleRate = 16_000

    // Powerset mapping: class index -> set of active local speakers (0-indexed)
    // segmentation-3.0 uses powerset with max_speakers_per_frame=2, num_speakers=3
    //   C(3,0)=1 + C(3,1)=3 + C(3,2)=3 = 7 classes
    private let powersetToSpeakers: [[Int]] = [
        [],      // 0: silence
        [0],     // 1: speaker 0 only
        [1],     // 2: speaker 1 only
        [2],     // 3: speaker 2 only
        [0, 1],  // 4: speakers 0 & 1
        [0, 2],  // 5: speakers 0 & 2
        [1, 2],  // 6: speakers 1 & 2
    ]

    // CoreML output feature names
    private let segmentationOutputName = "var_175"
    private let embeddingOutputName = "var_992"

    // Embedding model parameters (ECAPA-TDNN: 192-d)
    private let embeddingDimension = 192
    private let minSpeechFramesForEmbedding = 20 // ~0.34s of speech needed

    static var diarizationModelDir: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport.appendingPathComponent("STTLocal/DiarizationModels", isDirectory: true)
    }

    static var segmentationModelURL: URL {
        diarizationModelDir.appendingPathComponent("PyanoteSegmentation.mlpackage")
    }

    static var embeddingModelURL: URL {
        diarizationModelDir.appendingPathComponent("SpeakerEmbedding.mlpackage")
    }

    static var modelsExist: Bool {
        let fm = FileManager.default
        return fm.fileExists(atPath: segmentationModelURL.path) &&
               fm.fileExists(atPath: embeddingModelURL.path)
    }

    func loadModels() async throws {
        guard Self.modelsExist else {
            throw DiarizationError.modelsNotFound
        }

        let config = MLModelConfiguration()
        config.computeUnits = .cpuAndNeuralEngine

        let segURL = Self.segmentationModelURL
        let embURL = Self.embeddingModelURL

        let segModel = try await Task.detached {
            try MLModel(contentsOf: MLModel.compileModel(at: segURL), configuration: config)
        }.value

        let embModel = try await Task.detached {
            try MLModel(contentsOf: MLModel.compileModel(at: embURL), configuration: config)
        }.value

        self.segmentationModel = segModel
        self.embeddingModel = embModel
        self.isModelLoaded = true
    }

    // MARK: - Main Pipeline

    func diarize(audioSamples: [Float]) async throws -> [(speakerID: Int, startTime: Float, endTime: Float)] {
        guard let segModel = segmentationModel, let embModel = embeddingModel else {
            throw DiarizationError.modelsNotLoaded
        }

        let totalDuration = Float(audioSamples.count) / Float(sampleRate)
        let frameDuration = Float(segmentWindowSamples) / Float(framesPerWindow) / Float(sampleRate)

        // Step 1: Run segmentation per window, decode powerset to local speaker activities
        let windows = try await runSegmentationWindows(samples: audioSamples, model: segModel)
        guard !windows.isEmpty else { return [] }

        // Step 2: Extract embeddings for each (window, localSpeaker) pair
        let embeddingEntries = try await extractPerWindowSpeakerEmbeddings(
            samples: audioSamples,
            windows: windows,
            model: embModel
        )

        guard !embeddingEntries.isEmpty else { return [] }

        // Step 3: Cluster all embeddings to determine global speaker IDs
        let vectors = embeddingEntries.map { $0.embedding }
        let globalIDs = AHClustering.cluster(embeddings: vectors, threshold: 0.30)

        // Step 4: Build local-to-global speaker mapping per window
        var localToGlobal: [Int: [Int: Int]] = [:]
        for (i, entry) in embeddingEntries.enumerated() {
            localToGlobal[entry.windowIndex, default: [:]][entry.localSpeaker] = globalIDs[i]
        }

        // Step 5: Build global frame-level speaker timeline
        let globalFrameCount = Int(ceil(totalDuration / frameDuration))
        var frameSpeaker = [Int](repeating: -1, count: globalFrameCount)
        var frameWeight = [Float](repeating: -1, count: globalFrameCount)

        for (windowIdx, window) in windows.enumerated() {
            guard let mapping = localToGlobal[windowIdx] else { continue }

            let windowStartTime = Float(windowIdx * segmentStepSamples) / Float(sampleRate)
            let windowCenterTime = windowStartTime + Float(segmentWindowSamples) / Float(sampleRate) / 2.0

            for frameInWindow in 0..<window.activities.count {
                let frameTime = windowStartTime + Float(frameInWindow) * frameDuration
                let globalFrameIdx = min(globalFrameCount - 1, Int(frameTime / frameDuration))
                guard globalFrameIdx >= 0 && globalFrameIdx < globalFrameCount else { continue }

                // Center-of-window priority: frames closer to window center get higher weight
                let distToCenter = abs(frameTime - windowCenterTime)
                let weight = 1.0 - distToCenter / (Float(segmentWindowSamples) / Float(sampleRate) / 2.0)

                guard weight > frameWeight[globalFrameIdx] else { continue }

                // Find the dominant local speaker for this frame
                let activities = window.activities[frameInWindow]
                var bestLocal = -1
                var bestActivity: Float = 0.5
                for (spk, activity) in activities.enumerated() {
                    if activity > bestActivity {
                        bestActivity = activity
                        bestLocal = spk
                    }
                }

                if bestLocal >= 0, let globalSpk = mapping[bestLocal] {
                    frameSpeaker[globalFrameIdx] = globalSpk
                    frameWeight[globalFrameIdx] = weight
                }
            }
        }

        // Step 6: Temporal smoothing with median filter
        frameSpeaker = medianFilter(frameSpeaker, windowSize: 11)

        // Step 7: Convert frame-level labels to time segments
        return buildTimeSegments(
            frameSpeaker: frameSpeaker,
            frameDuration: frameDuration,
            totalDuration: totalDuration
        )
    }

    // MARK: - Segmentation

    private struct WindowResult {
        let windowIndex: Int
        let startSample: Int
        // Per-frame local speaker activities: [framesPerWindow][numLocalSpeakers]
        // Values are probabilities (0..1) for each local speaker being active
        let activities: [[Float]]
    }

    private func runSegmentationWindows(samples: [Float], model: MLModel) async throws -> [WindowResult] {
        return try await Task.detached {
            let totalSamples = samples.count
            var windows: [WindowResult] = []
            var windowIdx = 0
            var offset = 0

            while offset < totalSamples {
                let end = min(offset + self.segmentWindowSamples, totalSamples)
                var window = Array(samples[offset..<end])
                if window.count < self.segmentWindowSamples {
                    window.append(contentsOf: [Float](repeating: 0, count: self.segmentWindowSamples - window.count))
                }

                let inputArray = try MLMultiArray(shape: [1, 1, NSNumber(value: self.segmentWindowSamples)], dataType: .float32)
                for (i, sample) in window.enumerated() {
                    inputArray[i] = NSNumber(value: sample)
                }

                let provider = try MLDictionaryFeatureProvider(dictionary: ["audio": MLFeatureValue(multiArray: inputArray)])
                let prediction = try model.prediction(from: provider)

                guard let output = prediction.featureValue(for: self.segmentationOutputName)?.multiArrayValue else {
                    throw DiarizationError.invalidModelOutput
                }

                // Decode powerset output to per-local-speaker activities
                var frameActivities: [[Float]] = []
                for frame in 0..<self.framesPerWindow {
                    // Get log-softmax values for this frame
                    var logProbs = [Float](repeating: 0, count: self.numPowersetClasses)
                    for cls in 0..<self.numPowersetClasses {
                        logProbs[cls] = output[frame * self.numPowersetClasses + cls].floatValue
                    }

                    // Convert to probabilities
                    let probs = logProbs.map { exp($0) }

                    // Marginalize: for each local speaker, sum probabilities of all classes
                    // where that speaker is active
                    var speakerActivity = [Float](repeating: 0, count: self.numLocalSpeakers)
                    for (cls, activeSpeakers) in self.powersetToSpeakers.enumerated() {
                        for spk in activeSpeakers {
                            speakerActivity[spk] += probs[cls]
                        }
                    }

                    frameActivities.append(speakerActivity)
                }

                windows.append(WindowResult(
                    windowIndex: windowIdx,
                    startSample: offset,
                    activities: frameActivities
                ))

                offset += self.segmentStepSamples
                windowIdx += 1
            }

            return windows
        }.value
    }

    // MARK: - Per-Window Speaker Embeddings

    private struct EmbeddingEntry {
        let windowIndex: Int
        let localSpeaker: Int
        let embedding: [Float]
    }

    private func extractPerWindowSpeakerEmbeddings(
        samples: [Float],
        windows: [WindowResult],
        model: MLModel
    ) async throws -> [EmbeddingEntry] {
        return try await Task.detached {
            var entries: [EmbeddingEntry] = []
            let samplesPerFrame = Float(self.segmentWindowSamples) / Float(self.framesPerWindow)

            for window in windows {
                for localSpk in 0..<self.numLocalSpeakers {
                    // Find frames where this local speaker is active (probability > 0.5)
                    var activeFrames: [Int] = []
                    for (frameIdx, activities) in window.activities.enumerated() {
                        if activities[localSpk] > 0.5 {
                            activeFrames.append(frameIdx)
                        }
                    }

                    guard activeFrames.count >= self.minSpeechFramesForEmbedding else { continue }

                    // Find the longest contiguous run of active frames
                    // (avoids choppy concatenation that produces bad embeddings)
                    let bestRun = self.longestContiguousRun(in: activeFrames)
                    guard bestRun.count >= self.minSpeechFramesForEmbedding else { continue }

                    // Extract contiguous audio from the longest run
                    let runStartSample = window.startSample + Int(Float(bestRun.first!) * samplesPerFrame)
                    let runEndSample = min(
                        window.startSample + Int(Float(bestRun.last! + 1) * samplesPerFrame),
                        samples.count
                    )
                    guard runStartSample < samples.count && runEndSample > runStartSample else { continue }

                    let speechSamples = Array(samples[runStartSample..<runEndSample])
                    guard speechSamples.count >= 8_000 else { continue }

                    // Select supported input size for embedding model
                    let supportedSizes = [48_000, 32_000, 16_000]
                    let targetSize = supportedSizes.first { $0 <= speechSamples.count } ?? 16_000

                    // Take center chunk, pad if needed
                    var chunk: [Float]
                    if speechSamples.count >= targetSize {
                        let start = (speechSamples.count - targetSize) / 2
                        chunk = Array(speechSamples[start..<(start + targetSize)])
                    } else {
                        chunk = speechSamples
                        chunk.append(contentsOf: [Float](repeating: 0, count: targetSize - speechSamples.count))
                    }

                    let inputArray = try MLMultiArray(shape: [1, 1, NSNumber(value: targetSize)], dataType: .float32)
                    for (i, sample) in chunk.enumerated() {
                        inputArray[i] = NSNumber(value: sample)
                    }

                    let provider = try MLDictionaryFeatureProvider(dictionary: ["audio": MLFeatureValue(multiArray: inputArray)])
                    let prediction = try model.prediction(from: provider)

                    guard let output = prediction.featureValue(for: self.embeddingOutputName)?.multiArrayValue else {
                        throw DiarizationError.invalidModelOutput
                    }

                    var embedding = [Float](repeating: 0, count: self.embeddingDimension)
                    for i in 0..<self.embeddingDimension {
                        embedding[i] = output[i].floatValue
                    }

                    entries.append(EmbeddingEntry(
                        windowIndex: window.windowIndex,
                        localSpeaker: localSpk,
                        embedding: embedding
                    ))
                }
            }

            return entries
        }.value
    }

    /// Returns the longest contiguous run of consecutive integers from a sorted array.
    nonisolated private func longestContiguousRun(in sortedFrames: [Int]) -> [Int] {
        guard !sortedFrames.isEmpty else { return [] }

        var bestStart = 0, bestLength = 1
        var currentStart = 0, currentLength = 1

        for i in 1..<sortedFrames.count {
            if sortedFrames[i] == sortedFrames[i - 1] + 1 {
                currentLength += 1
            } else {
                if currentLength > bestLength {
                    bestStart = currentStart
                    bestLength = currentLength
                }
                currentStart = i
                currentLength = 1
            }
        }
        if currentLength > bestLength {
            bestStart = currentStart
            bestLength = currentLength
        }

        return Array(sortedFrames[bestStart..<(bestStart + bestLength)])
    }

    // MARK: - Temporal Smoothing

    private func medianFilter(_ labels: [Int], windowSize: Int) -> [Int] {
        guard labels.count > windowSize else { return labels }
        let half = windowSize / 2
        var result = labels

        for i in half..<(labels.count - half) {
            let window = Array(labels[(i - half)...(i + half)])
            // Find most frequent label in window (mode filter)
            var counts: [Int: Int] = [:]
            for label in window where label >= 0 {
                counts[label, default: 0] += 1
            }
            if let (bestLabel, _) = counts.max(by: { $0.value < $1.value }) {
                result[i] = bestLabel
            }
        }

        return result
    }

    // MARK: - Build Time Segments

    private func buildTimeSegments(
        frameSpeaker: [Int],
        frameDuration: Float,
        totalDuration: Float
    ) -> [(speakerID: Int, startTime: Float, endTime: Float)] {
        guard !frameSpeaker.isEmpty else { return [] }

        var segments: [(speakerID: Int, startTime: Float, endTime: Float)] = []
        var currentSpeaker = frameSpeaker[0]
        var segmentStartFrame = 0

        for (i, speaker) in frameSpeaker.enumerated() {
            if speaker != currentSpeaker {
                if currentSpeaker >= 0 {
                    segments.append((
                        speakerID: currentSpeaker,
                        startTime: Float(segmentStartFrame) * frameDuration,
                        endTime: Float(i) * frameDuration
                    ))
                }
                currentSpeaker = speaker
                segmentStartFrame = i
            }
        }

        if currentSpeaker >= 0 {
            segments.append((
                speakerID: currentSpeaker,
                startTime: Float(segmentStartFrame) * frameDuration,
                endTime: totalDuration
            ))
        }

        let filtered = segments.filter { ($0.endTime - $0.startTime) >= 0.3 }
        return mergeAdjacentSameSpeaker(filtered)
    }

    // MARK: - Merge Adjacent

    private func mergeAdjacentSameSpeaker(_ segments: [(speakerID: Int, startTime: Float, endTime: Float)]) -> [(speakerID: Int, startTime: Float, endTime: Float)] {
        guard var current = segments.first else { return [] }
        var merged: [(speakerID: Int, startTime: Float, endTime: Float)] = []

        for segment in segments.dropFirst() {
            if segment.speakerID == current.speakerID && (segment.startTime - current.endTime) < 1.5 {
                current.endTime = segment.endTime
            } else {
                merged.append(current)
                current = segment
            }
        }
        merged.append(current)

        return merged
    }

    func resetModelState() {
        segmentationModel = nil
        embeddingModel = nil
        isModelLoaded = false
    }
}

enum DiarizationError: LocalizedError {
    case modelsNotFound
    case modelsNotLoaded
    case invalidModelOutput

    var errorDescription: String? {
        switch self {
        case .modelsNotFound: return "Diarization models not found. Please run the conversion script first."
        case .modelsNotLoaded: return "Diarization models are not loaded."
        case .invalidModelOutput: return "Unexpected output from diarization model."
        }
    }
}
