import Accelerate
import Foundation

struct AHClustering {
    static func cluster(embeddings: [[Float]], threshold: Float = 0.30) -> [Int] {
        let n = embeddings.count
        guard n > 0 else { return [] }
        if n == 1 { return [0] }

        // Compute pairwise cosine distance matrix
        var distMatrix = [[Float]](repeating: [Float](repeating: 0, count: n), count: n)
        for i in 0..<n {
            for j in (i + 1)..<n {
                let dist = cosineDistance(embeddings[i], embeddings[j])
                distMatrix[i][j] = dist
                distMatrix[j][i] = dist
            }
        }

        // Each element starts as its own cluster
        var clusterMembers = (0..<n).map { [$0] }
        var active = Set(0..<n)

        // Average linkage agglomerative clustering
        while active.count > 1 {
            var minDist: Float = .infinity
            var mergeA = -1
            var mergeB = -1

            let activeArray = Array(active).sorted()
            for i in 0..<activeArray.count {
                for j in (i + 1)..<activeArray.count {
                    let a = activeArray[i]
                    let b = activeArray[j]
                    let dist = averageLinkage(clusterA: clusterMembers[a], clusterB: clusterMembers[b], distMatrix: distMatrix)
                    if dist < minDist {
                        minDist = dist
                        mergeA = a
                        mergeB = b
                    }
                }
            }

            if minDist > threshold { break }

            // Merge B into A
            clusterMembers[mergeA].append(contentsOf: clusterMembers[mergeB])
            active.remove(mergeB)
        }

        // Assign cluster IDs
        var assignments = [Int](repeating: 0, count: n)
        for (clusterID, activeIdx) in active.sorted().enumerated() {
            for memberIdx in clusterMembers[activeIdx] {
                assignments[memberIdx] = clusterID
            }
        }

        return assignments
    }

    private static func averageLinkage(clusterA: [Int], clusterB: [Int], distMatrix: [[Float]]) -> Float {
        var sum: Float = 0
        for a in clusterA {
            for b in clusterB {
                sum += distMatrix[a][b]
            }
        }
        return sum / Float(clusterA.count * clusterB.count)
    }

    static func cosineDistance(_ a: [Float], _ b: [Float]) -> Float {
        let count = min(a.count, b.count)
        guard count > 0 else { return 1.0 }

        var dotProduct: Float = 0
        var normA: Float = 0
        var normB: Float = 0

        vDSP_dotpr(a, 1, b, 1, &dotProduct, vDSP_Length(count))
        vDSP_dotpr(a, 1, a, 1, &normA, vDSP_Length(count))
        vDSP_dotpr(b, 1, b, 1, &normB, vDSP_Length(count))

        let denom = sqrt(normA) * sqrt(normB)
        guard denom > 0 else { return 1.0 }

        let similarity = dotProduct / denom
        return 1.0 - similarity
    }
}
