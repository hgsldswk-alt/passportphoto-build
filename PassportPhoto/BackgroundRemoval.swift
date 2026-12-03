import CoreImage
import Foundation
import Vision

enum BackgroundRemoval {
    private static let kernel: Result<CIColorKernel, Error> = Result {
        guard let url = Bundle.main.url(forResource: "default", withExtension: "metallib") else {
            throw PhotoIssue.render
        }
        return try CIColorKernel(functionName: "passportDecontaminate", fromMetalLibraryData: Data(contentsOf: url))
    }

    static func personMask(for image: CIImage) throws -> CIImage {
        let request = VNGeneratePersonSegmentationRequest()
        request.qualityLevel = .accurate
        request.outputPixelFormat = kCVPixelFormatType_OneComponent8
        try VNImageRequestHandler(ciImage: image).perform([request])
        guard let pixels = request.results?.first?.pixelBuffer else { throw PhotoIssue.noMask }
        let mask = CIImage(cvPixelBuffer: pixels)
        let extent = image.extent
        return mask.transformed(by: CGAffineTransform(scaleX: extent.width / mask.extent.width,
                                                       y: extent.height / mask.extent.height))
            .transformed(by: CGAffineTransform(translationX: extent.minX, y: extent.minY))
            .cropped(to: extent)
    }

    static func replace(image: CIImage, mask: CIImage, with color: Backdrop) throws -> CIImage {
        guard color != .original else { return image }
        let extent = image.extent
        let rgb = color.rgb
        let fill = CIImage(color: CIColor(red: rgb.0, green: rgb.1, blue: rgb.2)).cropped(to: extent)
        let grown = mask.applyingFilter("CIMorphologyMaximum", parameters: [kCIInputRadiusKey: 6]).cropped(to: extent)
        let inverse = grown.applyingFilter("CIColorInvert").cropped(to: extent)
        let black = CIImage(color: .black).cropped(to: extent)
        let weighted = black.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: image, kCIInputMaskImageKey: grown
        ]).cropped(to: extent)
        let numerator = weighted.clampedToExtent().applyingGaussianBlur(sigma: 6).cropped(to: extent)
        let denominator = inverse.clampedToExtent().applyingGaussianBlur(sigma: 6).cropped(to: extent)
        let background = denominator.applyingFilter("CIDivideBlendMode", parameters: [
            kCIInputBackgroundImageKey: numerator
        ]).cropped(to: extent)
        return try Self.apply(image: image, background: background, mask: mask, fill: fill)
    }

    static func apply(image: CIImage, background: CIImage, mask: CIImage, fill: CIImage) throws -> CIImage {
        guard let output = try Self.kernel.get().apply(extent: image.extent,
                                                       arguments: [image, background, mask, fill]) else {
            throw PhotoIssue.render
        }
        return output
    }
}
