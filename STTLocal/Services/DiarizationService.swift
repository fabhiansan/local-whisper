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
    private let numSpeakerClasses = 7          // output speaker classes
    private let nonSpeechClassIndex = 0        // class 0 is non-speech / empty
    private let sampleRate = 16_000

    // CoreML output feature names (auto-generated during conversion)
    private let segmentationOutputName = "var_175"
    private let embeddingOutputName = "var_992"

    // Embedding model parameters (ECAPA-TDNN: 192-d)
    private let embeddingDimension = 192
    private let minSpeechSamples = 8_000       // minimum 0.5s of speech for embedding
    private let embeddingChunkSamples = 32_000  // 2 seconds for embedding extraction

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

    func diarize(audioSamples: [Float]) async throws -> [(speakerID: Int, startTime: Float, endTime: Float)] {
        guard let segModel = segmentationModel, let embModel = embeddingModel else {
            throw DiarizationError.modelsNotLoaded
        }

        // Step 1: Run segmentation to get per-frame speaker activity
        let speakerActivity = try await runSegmentation(samples: audioSamples, model: segModel)

        // Step 2: Extract speech regions from speaker activity
        let speechRegions = extractSpeechRegions(activity: speakerActivity, totalSamples: audioSamples.count)

        guard !speechRegions.isEmpty else { return [] }

        // Step 3: Extract speaker embeddings for each region
        let embeddings = try await extractEmbeddings(
            samples: audioSamples,
            regions: speechRegions,
            model: embModel
        )

        guard !embeddings.isEmpty else { return [] }

        // Step 4: Cluster embeddings to identify speakers
        let embeddingVectors = embeddings.map { $0.embedding }
        let clusterIDs = AHClustering.cluster(embeddings: embeddingVectors, threshold: 0.3)

        // Step 5: Map clusters back to time regions
        var result: [(speakerID: Int, startTime: Float, endTime: Float)] = []
        for (i, embedding) in embeddings.enumerated() {
            result.append((
                speakerID: clusterIDs[i],
                startTime: embedding.startTime,
                endTime: embedding.endTime
            ))
        }

        return mergeAdjacentSameSpeaker(result)
    }

    // MARK: - Segmentation

    private func runSegmentation(samples: [Float], model: MLModel) async throws -> [[Float]] {
        return try await Task.detached {
            let totalSamples = samples.count
            let frameDurationSamples = Float(self.segmentWindowSamples) / Float(self.framesPerWindow)
            let timelineFrameCount = max(1, Int(ceil(Float(totalSamples) / frameDurationSamples)))
            var accumulatedFrames = Array(
                repeating: Array(repeating: Float.zero, count: self.numSpeakerClasses),
                count: timelineFrameCount
            )
            var frameCounts = Array(repeating: 0, count: timelineFrameCount)
            var offset = 0

            while offset < totalSamples {
                let end = min(offset + self.segmentWindowSamples, totalSamples)
                var window = Array(samples[offset..<end])

                // Pad with zeros if the last window is shorter
                if window.count < self.segmentWindowSamples {
                    window.append(contentsOf: [Float](repeating: 0, count: self.segmentWindowSamples - window.count))
                }

                let inputArray = try MLMultiArray(shape: [1, 1, NSNumber(value: self.segmentWindowSamples)], dataType: .float32)
                for (i, sample) in window.enumerated() {
                    inputArray[i] = NSNumber(value: sample)
                }

                let provider = try MLDictionaryFeatureProvider(dictionary: ["audio": MLFeatureValue(multiArray: inputArray)])
                let prediction = try model.prediction(from: provider)

                // Output shape: [1, framesPerWindow, numSpeakerClasses]
                guard let output = prediction.featureValue(for: self.segmentationOutputName)?.multiArrayValue else {
                    throw DiarizationError.invalidModelOutput
                }

                let numSpeakers = self.numSpeakerClasses
                for frame in 0..<self.framesPerWindow {
                    let absoluteSample = Float(offset) + Float(frame) * frameDurationSamples
                    if absoluteSample >= Float(totalSamples) {
                        break
                    }

                    let timelineIndex = min(
                        timelineFrameCount - 1,
                        Int(round(absoluteSample / frameDurationSamples))
                    )

                    for speaker in 0..<numSpeakers {
                        let outputIndex = frame * numSpeakers + speaker
                        accumulatedFrames[timelineIndex][speaker] += output[outputIndex].floatValue
                    }
                    frameCounts[timelineIndex] += 1
                }

                offset += self.segmentStepSamples
            }

            return zip(accumulatedFrames, frameCounts).map { frameValues, count in
                guard count > 0 else {
                    var emptyFrame = Array(repeating: Float(-20), count: self.numSpeakerClasses)
                    emptyFrame[self.nonSpeechClassIndex] = 0
                    return emptyFrame
                }
                return frameValues.map { $0 / Float(count) }
            }
        }.value
    }

    // MARK: - Speech Region Extraction

    private struct SpeechRegion {
        let startTime: Float
        let endTime: Float
        let dominantSpeaker: Int
    }

    private func extractSpeechRegions(activity: [[Float]], totalSamples: Int) -> [SpeechRegion] {
        let totalDuration = Float(totalSamples) / Float(sampleRate)
        let frameStep = totalDuration / Float(max(activity.count, 1))

        var regions: [SpeechRegion] = []
        var regionStart: Float?
        var currentSpeaker = -1

        for (i, frame) in activity.enumerated() {
            guard frame.count > 1 else { continue }
            let time = Float(i) * frameStep
            var maxSpeechClass = frame.startIndex == nonSpeechClassIndex ? frame.startIndex + 1 : frame.startIndex
            var maxSpeechProb = frame[maxSpeechClass]
            for classIndex in frame.indices where classIndex != nonSpeechClassIndex {
                let score = frame[classIndex]
                if score > maxSpeechProb {
                    maxSpeechProb = score
                    maxSpeechClass = classIndex
                }
            }

            // Values are log-softmax, convert to probability
            let isSpeech = exp(maxSpeechProb) > 0.5

            if isSpeech {
                let speaker = maxSpeechClass
                if regionStart == nil || speaker != currentSpeaker {
                    // Close previous region if speaker changed
                    if let start = regionStart {
                        regions.append(SpeechRegion(startTime: start, endTime: time, dominantSpeaker: currentSpeaker))
                    }
                    regionStart = time
                    currentSpeaker = speaker
                }
            } else {
                if let start = regionStart {
                    regions.append(SpeechRegion(startTime: start, endTime: time, dominantSpeaker: currentSpeaker))
                    regionStart = nil
                    currentSpeaker = -1
                }
            }
        }

        // Close final region
        if let start = regionStart {
            regions.append(SpeechRegion(startTime: start, endTime: totalDuration, dominantSpeaker: currentSpeaker))
        }

        // Filter out very short regions
        return regions.filter { ($0.endTime - $0.startTime) >= 0.3 }
    }

    // MARK: - Embedding Extraction

    private struct EmbeddingResult {
        let startTime: Float
        let endTime: Float
        let embedding: [Float]
    }

    private func extractEmbeddings(samples: [Float], regions: [SpeechRegion], model: MLModel) async throws -> [EmbeddingResult] {
        return try await Task.detached {
            var results: [EmbeddingResult] = []

            for region in regions {
                let startSample = Int(region.startTime * Float(self.sampleRate))
                let endSample = min(Int(region.endTime * Float(self.sampleRate)), samples.count)
                let regionSamples = Array(samples[startSample..<endSample])

                guard regionSamples.count >= self.minSpeechSamples else { continue }

                // Select a supported input size (16000, 32000, or 48000)
                let supportedSizes = [48_000, 32_000, 16_000]
                let targetSize = supportedSizes.first { $0 <= regionSamples.count } ?? 16_000

                // Take a chunk from the middle, pad with zeros if needed
                var chunk: [Float]
                if regionSamples.count >= targetSize {
                    let chunkStart = (regionSamples.count - targetSize) / 2
                    chunk = Array(regionSamples[chunkStart..<(chunkStart + targetSize)])
                } else {
                    chunk = regionSamples
                    chunk.append(contentsOf: [Float](repeating: 0, count: targetSize - regionSamples.count))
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

                var embedding: [Float] = []
                for i in 0..<self.embeddingDimension {
                    embedding.append(output[i].floatValue)
                }

                results.append(EmbeddingResult(
                    startTime: region.startTime,
                    endTime: region.endTime,
                    embedding: embedding
                ))
            }

            return results
        }.value
    }

    // MARK: - Merge Adjacent

    private func mergeAdjacentSameSpeaker(_ segments: [(speakerID: Int, startTime: Float, endTime: Float)]) -> [(speakerID: Int, startTime: Float, endTime: Float)] {
        guard var current = segments.first else { return [] }
        var merged: [(speakerID: Int, startTime: Float, endTime: Float)] = []

        for segment in segments.dropFirst() {
            if segment.speakerID == current.speakerID && (segment.startTime - current.endTime) < 1.0 {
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
