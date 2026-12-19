import Foundation
import ImageIO
import UIKit
import Vision

enum ReceiptOCRError: LocalizedError, Sendable {
    case invalidImage
    case noTextDetected

    var errorDescription: String? {
        switch self {
        case .invalidImage:
            return "Could not read the selected image."
        case .noTextDetected:
            return "No readable text was detected on this receipt. Try a clearer photo with better lighting."
        }
    }
}

enum ReceiptOCRService {
    static func recognizeText(from images: [UIImage]) async throws -> String {
        var pageTexts: [String] = []

        for image in images {
            guard let cgImage = image.cgImage else { continue }
            let orientation = cgImageOrientation(for: image.imageOrientation)
            let lines = try await Task.detached(priority: .userInitiated) {
                try extractLines(cgImage: cgImage, orientation: orientation)
            }.value

            if !lines.isEmpty {
                pageTexts.append(lines.joined(separator: "\n"))
            }
        }

        let combined = pageTexts.joined(separator: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !combined.isEmpty else {
            throw ReceiptOCRError.noTextDetected
        }
        return combined
    }

    nonisolated static func extractLines(
        cgImage: CGImage,
        orientation: CGImagePropertyOrientation
    ) throws -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true

        let handler = VNImageRequestHandler(
            cgImage: cgImage,
            orientation: orientation,
            options: [:]
        )
        try handler.perform([request])

        let observations = request.results ?? []
        guard !observations.isEmpty else { return [] }

        struct Token {
            let text: String
            let minX: CGFloat
            let midY: CGFloat
        }

        let tokens: [Token] = observations.compactMap { observation in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            let text = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            return Token(
                text: text,
                minX: observation.boundingBox.minX,
                midY: observation.boundingBox.midY
            )
        }

        // Sort top-to-bottom (Vision normalized Y=1 is top)
        let sortedByY = tokens.sorted { $0.midY > $1.midY }

        var rows: [[Token]] = []
        let rowTolerance: CGFloat = 0.015

        for token in sortedByY {
            if let lastRowIndex = rows.indices.last {
                let rowMidY = rows[lastRowIndex].reduce(0.0) { $0 + $1.midY } / CGFloat(rows[lastRowIndex].count)
                if abs(token.midY - rowMidY) <= rowTolerance {
                    rows[lastRowIndex].append(token)
                    continue
                }
            }
            rows.append([token])
        }

        return rows.map { row in
            row.sorted { $0.minX < $1.minX }
                .map(\.text)
                .joined(separator: "   ")
        }
    }

    private static func cgImageOrientation(for uiOrientation: UIImage.Orientation) -> CGImagePropertyOrientation {
        switch uiOrientation {
        case .up: return .up
        case .down: return .down
        case .left: return .left
        case .right: return .right
        case .upMirrored: return .upMirrored
        case .downMirrored: return .downMirrored
        case .leftMirrored: return .leftMirrored
        case .rightMirrored: return .rightMirrored
        @unknown default: return .up
        }
    }
}
