// Cuts an item's picture out of the bar behind it (docs/ENGINE.md stage 2d): a capture of the
// real bar carries the wallpaper's colour, which looks like a tile on our own panel. Pure.

public enum Cutout {
    /// Makes the background of an RGBA picture (8 bits, premultiplied, opaque to begin with)
    /// transparent. The background of each row runs between its two edges, where an item has
    /// only margin. What has no colour of its own takes `ink`: the bar draws plain icons white
    /// or black to suit the wallpaper, which may not suit our panel.
    public static func cut(_ pixels: inout [UInt8], width: Int, height: Int, ink: RGBA) {
        guard width > 4, height > 0, pixels.count >= width * height * 4 else { return }
        func background(_ x: Int, _ row: Int, _ channel: Int, _ source: [UInt8]) -> Double {
            let left = Double(source[row + 4 + channel]), right = Double(source[row + (width - 2) * 4 + channel])
            return left + (right - left) * Double(x) / Double(width - 1)
        }
        let source = pixels
        func distance(_ x: Int, _ row: Int) -> Double {
            (0..<3).map { abs(Double(source[row + x * 4 + $0]) - background(x, row, $0, source)) }.max()!
        }
        var strongest = 0.0
        for y in 0..<height { for x in 0..<width { strongest = max(strongest, distance(x, y * width * 4)) } }
        // Small differences are the bar's own shading; the strongest is a fully drawn pixel.
        let floor = 10.0, full = max(strongest * 0.95, 70)
        let inks = [ink.red * 255, ink.green * 255, ink.blue * 255]
        for y in 0..<height {
            let row = y * width * 4
            for x in 0..<width {
                let index = row + x * 4
                let alpha = min(max((distance(x, row) - floor) / (full - floor), 0), 1)
                guard alpha > 0 else {
                    for channel in 0..<4 { pixels[index + channel] = 0 }
                    continue
                }
                // The colour that, at this strength over the background, gives the pixel seen.
                var colour = (0..<3).map { channel -> Double in
                    let behind = background(x, row, channel, source)
                    return min(max(behind + (Double(source[index + channel]) - behind) / alpha, 0), 255)
                }
                if colour.max()! - colour.min()! < 60 { colour = inks }
                for channel in 0..<3 { pixels[index + channel] = UInt8((colour[channel] * alpha).rounded()) }
                pixels[index + 3] = UInt8((alpha * 255).rounded())
            }
        }
    }
}
