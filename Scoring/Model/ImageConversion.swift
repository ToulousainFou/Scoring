import UIKit

extension UIImage {
    /// Copie remise à l'endroit et limitée en taille (en pixels).
    func normalized(maxDimension: CGFloat = 3000) -> UIImage {
        let pixels = CGSize(width: size.width * scale, height: size.height * scale)
        let ratio = min(1, maxDimension / max(pixels.width, pixels.height))
        let newSize = CGSize(
            width: max(1, (pixels.width * ratio).rounded()),
            height: max(1, (pixels.height * ratio).rounded())
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: newSize, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: newSize))
        }
    }
}

extension RasterImage {
    private static let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue

    init?(_ image: UIImage) {
        guard let cg = image.cgImage else { return nil }
        self.init(width: cg.width, height: cg.height)
        let w = width, h = height
        let drawn = data.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: w, height: h,
                bitsPerComponent: 8, bytesPerRow: w * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: RasterImage.bitmapInfo
            ) else { return false }
            context.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        if !drawn { return nil }
    }

    var uiImage: UIImage? {
        guard let provider = CGDataProvider(data: Data(data) as CFData),
              let cg = CGImage(
                width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: RasterImage.bitmapInfo),
                provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
              )
        else { return nil }
        return UIImage(cgImage: cg)
    }
}
