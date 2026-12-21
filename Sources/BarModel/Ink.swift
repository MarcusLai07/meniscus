// Recolours an item's picture for our own panels (docs/ENGINE.md 4.8). The bar's window is
// captured alone, so a picture comes with a clear background; but the bar draws plain icons
// white or black to suit the wallpaper, which may not suit a panel. Pure.

public enum Ink {
    /// Gives what has no colour of its own in an RGBA picture (8 bits, premultiplied) the
    /// colour `ink`, and leaves the rest. Light and dark inside an icon keep their contrast:
    /// its main tone becomes `ink` and the opposite one black. `strength` is the bar's own:
    /// below 1 on a bar without focus, which draws everything half clear.
    public static func tint(_ pixels: inout [UInt8], ink: RGBA, strength: Double = 1) {
        let scale = 1 / min(max(strength, 0.05), 1)
        func isPlain(_ index: Int) -> Bool {
            let red = Int(pixels[index]), green = Int(pixels[index + 1]), blue = Int(pixels[index + 2])
            return max(red, green, blue) - min(red, green, blue) <= Int(pixels[index + 3]) * 60 / 255 + 2
        }
        func lightness(_ index: Int) -> Double {
            let sum = Double(pixels[index]) * 0.2126 + Double(pixels[index + 1]) * 0.7152 + Double(pixels[index + 2]) * 0.0722
            return min(sum / Double(pixels[index + 3]), 1)
        }
        let drawn = stride(from: 0, to: pixels.count - 3, by: 4).filter { pixels[$0 + 3] > 0 }
        let plain = drawn.filter(isPlain)
        var light = 0.0, weight = 0.0
        for index in plain {
            light += lightness(index) * Double(pixels[index + 3])
            weight += Double(pixels[index + 3])
        }
        let mainlyLight = weight == 0 || light / weight >= 0.5

        let plainSet = Set(plain)
        for index in drawn {
            let alpha = min(Double(pixels[index + 3]) * scale, 255)
            if plainSet.contains(index) {
                let tone = mainlyLight ? lightness(index) : 1 - lightness(index)
                for (channel, value) in [ink.red, ink.green, ink.blue].enumerated() {
                    pixels[index + channel] = UInt8((value * tone * alpha).rounded())
                }
            } else {
                for channel in 0..<3 {
                    pixels[index + channel] = UInt8(min(Double(pixels[index + channel]) * scale, alpha).rounded())
                }
            }
            pixels[index + 3] = UInt8(alpha.rounded())
        }
    }

    /// The columns of an RGBA picture `width` pixels wide where something is drawn, from the first to the last; nil where
    /// nothing is. What is almost clear doesn't count: a shadow's edge, or the bar showing through.
    public static func drawn(_ pixels: [UInt8], width: Int, from alpha: UInt8 = 24) -> Range<Int>? {
        guard width > 0 else { return nil }
        var first = width, last = -1
        for index in stride(from: 3, to: pixels.count, by: 4) where pixels[index] >= alpha {
            let column = index / 4 % width
            (first, last) = (min(first, column), max(last, column))
        }
        return last < 0 ? nil : first ..< last + 1
    }

    /// The strongest alpha in a picture of a whole bar, from 0 to 1.
    public static func strength(_ pixels: [UInt8]) -> Double {
        var strongest: UInt8 = 0
        for index in stride(from: 3, to: pixels.count, by: 4) { strongest = max(strongest, pixels[index]) }
        return Double(strongest) / 255
    }
}
