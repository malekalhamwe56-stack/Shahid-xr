import Metal
import UIKit

enum TestPattern: String, CaseIterable, Identifiable {
    case alignment = "RGB align"
    case grid = "Grid"
    case fineLines = "Fine lines"
    case greys = "Grey steps"

    var id: String { rawValue }
}

/// Test patterns drawn at the exact pixel size of the target: one pattern pixel is one output pixel.
@MainActor
enum PatternRenderer {
    static func texture(for pattern: TestPattern, width: Int, height: Int, core: MetalCore) -> (any MTLTexture)? {
        guard width > 0, height > 0,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }

        // Top-left origin, so row 0 in memory is the top of the picture.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        let w = CGFloat(width)
        let h = CGFloat(height)
        fill(context, .black, 0, 0, w, h)
        switch pattern {
        case .alignment: alignment(context, w, h)
        case .grid: grid(context, w, h)
        case .fineLines: fineLines(context, w, h)
        case .greys: greys(context, w, h)
        }

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: MetalCore.pixelFormat, width: width, height: height, mipmapped: false)
        descriptor.usage = .shaderRead
        guard let data = context.data, let texture = core.device.makeTexture(descriptor: descriptor)
        else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0,
                        withBytes: data, bytesPerRow: context.bytesPerRow)
        return texture
    }

    private static func fill(_ context: CGContext, _ color: UIColor,
                             _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) {
        context.setFillColor(color.cgColor)
        context.fill(CGRect(x: x.rounded(), y: y.rounded(), width: width, height: height))
    }

    /// Centre, corners and edge midpoints.
    private static func anchors(_ w: CGFloat, _ h: CGFloat) -> [CGPoint] {
        [110, w / 2, w - 110].flatMap { x in
            [110, h / 2, h - 110].map { y in CGPoint(x: x.rounded(), y: y.rounded()) }
        }
    }

    /// White crosses plus bars: green, red, green, blue, green. Aligned channels line up.
    private static func alignment(_ context: CGContext, _ w: CGFloat, _ h: CGFloat) {
        let sequence: [UIColor] = [.green, .red, .green, .blue, .green]
        let segment: CGFloat = 18
        for point in anchors(w, h) {
            fill(context, .white, point.x - 30, point.y, 61, 1)
            fill(context, .white, point.x, point.y - 30, 1, 61)
            for (index, color) in sequence.enumerated() {
                let along = CGFloat(index) * segment - 2.5 * segment
                fill(context, color, point.x - 55, point.y + along, 2, segment)
                fill(context, color, point.x + along, point.y + 55, segment, 2)
            }
        }
    }

    private static func grid(_ context: CGContext, _ w: CGFloat, _ h: CGFloat) {
        let step: CGFloat = 60
        for x in stride(from: (w / 2).truncatingRemainder(dividingBy: step), to: w, by: step) {
            fill(context, .white, x, 0, 1, h)
        }
        for y in stride(from: (h / 2).truncatingRemainder(dividingBy: step), to: h, by: step) {
            fill(context, .white, 0, y, w, 1)
        }
        // All four sides of the frame must be visible, otherwise the picture is cropped.
        fill(context, .white, 0, 0, w, 1)
        fill(context, .white, 0, h - 1, w, 1)
        fill(context, .white, 0, 0, 1, h)
        fill(context, .white, w - 1, 0, 1, h)
    }

    /// 1 px line blocks. Uneven bands mean the picture is being rescaled.
    private static func fineLines(_ context: CGContext, _ w: CGFloat, _ h: CGFloat) {
        for point in anchors(w, h) {
            for offset in stride(from: CGFloat(0), to: 60, by: 2) {
                fill(context, .white, point.x - 65 + offset, point.y - 30, 1, 60)
                fill(context, .white, point.x + 5, point.y - 30 + offset, 60, 1)
            }
        }
    }

    /// Black to white in 17 steps, for black level, white level and gamma.
    private static func greys(_ context: CGContext, _ w: CGFloat, _ h: CGFloat) {
        let count = 17
        let band = (w / CGFloat(count)).rounded(.up)
        for step in 0..<count {
            let level = CGFloat(step) / CGFloat(count - 1)
            fill(context, UIColor(red: level, green: level, blue: level, alpha: 1),
                 CGFloat(step) * band, h * 0.3, band, h * 0.4)
        }
    }
}
