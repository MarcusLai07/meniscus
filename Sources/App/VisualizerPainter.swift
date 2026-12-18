// Draws the Visualizer's light with Metal (docs/VISUALIZER.md §3). What it draws is mostly clear: light is
// added to the wallpaper, and covers a little of it too, so that it also shows on a bright one.

import BarModel
import MetalKit

enum VisualizerLook: String, CaseIterable {
    case off, aurora, curtain, tide

    /// How much of the display's height it can reach, and so how high its window is.
    var reach: Double {
        switch self {
        case .off, .aurora: 1
        case .curtain, .tide: 0.36
        }
    }
}

/// One moment of the light, as the shader gets it.
struct VisualizerMoment {
    var look = VisualizerLook.aurora
    var spectrum = Spectrum()
    /// Seconds of movement so far; it stands still with the music.
    var time = 0.0
    var glow: [RGBA] = Theme.classic.glow
    /// Where the curtain spreads from, as a part of the width.
    var middle = 0.5

    /// In the order the shader counts them.
    func values(_ size: CGSize) -> [Float] {
        let colours = (0 ..< 3).flatMap { index in
            let colour = glow.isEmpty ? RGBA(0xFFFFFF) : glow[min(index, glow.count - 1)]
            return [colour.red, colour.green, colour.blue]
        }
        return ([size.width, size.height, time, spectrum.presence, spectrum.beat, middle] + colours + spectrum.thirds + spectrum.bands + [spectrum.sea / look.reach])
            .map { Float($0) }
    }
}

@MainActor
final class VisualizerPainter {
    static let pixels = MTLPixelFormat.bgra8Unorm
    let device: MTLDevice
    private let commands: MTLCommandQueue
    private let pipelines: [VisualizerLook: MTLRenderPipelineState]

    /// Compiled once, when the light is first turned on.
    static let shared = VisualizerPainter()

    private init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let commands = device.makeCommandQueue() else { return nil }
        do {
            let library = try device.makeLibrary(source: Self.source, options: nil)
            func pipeline(_ name: String) throws -> MTLRenderPipelineState {
                let parts = MTLRenderPipelineDescriptor()
                parts.vertexFunction = library.makeFunction(name: "corner")
                parts.fragmentFunction = library.makeFunction(name: name)
                parts.colorAttachments[0].pixelFormat = Self.pixels
                return try device.makeRenderPipelineState(descriptor: parts)
            }
            pipelines = try [.aurora: pipeline("aurora"), .curtain: pipeline("curtain"), .tide: pipeline("tide")]
        } catch {
            print("The visualizer can't draw: \(error)")
            return nil
        }
        (self.device, self.commands) = (device, commands)
    }

    func draw(_ moment: VisualizerMoment, in view: MTKView) {
        guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable, let buffer = commands.makeCommandBuffer() else { return }
        encode(moment, view.drawableSize, pass, buffer)
        buffer.present(drawable)
        buffer.commit()
    }

    private func encode(_ moment: VisualizerMoment, _ size: CGSize, _ pass: MTLRenderPassDescriptor, _ buffer: MTLCommandBuffer) {
        guard let pipeline = pipelines[moment.look], let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        let values = moment.values(size)
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(values, length: values.count * MemoryLayout<Float>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    /// For pictures.
    func picture(_ moment: VisualizerMoment, _ size: CGSize) -> CGImage? {
        let shape = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.pixels, width: Int(size.width), height: Int(size.height), mipmapped: false)
        shape.usage = .renderTarget
        shape.storageMode = .shared
        let pass = MTLRenderPassDescriptor(), row = Int(size.width) * 4
        guard let texture = device.makeTexture(descriptor: shape), let buffer = commands.makeCommandBuffer() else { return nil }
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        encode(moment, size, pass, buffer)
        buffer.commit()
        buffer.waitUntilCompleted()
        var bytes = [UInt8](repeating: 0, count: row * Int(size.height))
        texture.getBytes(&bytes, bytesPerRow: row, from: MTLRegionMake2D(0, 0, Int(size.width), Int(size.height)), mipmapLevel: 0)
        return CGDataProvider(data: Data(bytes) as CFData).flatMap {
            CGImage(width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: row,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                    provider: $0, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        }
    }

    /// `u` holds width, height, time, presence, beat and the curtain's middle, then three colours from 6, the
    /// loudness of bass, middle and treble from 15, the bands from 18, and at 50 how high Tide's sea stands, as a part of
    /// the height.
    private static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct Corner { float4 at [[position]]; float2 uv; };

    vertex Corner corner(uint index [[vertex_id]]) {
        float2 p = float2((index << 1) & 2, index & 2);
        Corner out;
        out.at = float4(p.x * 2 - 1, 1 - p.y * 2, 0, 1);
        out.uv = p;
        return out;
    }

    static float scatter(float2 p) {
        float3 q = fract(float3(p.xyx) * 0.1031);
        q += dot(q, q.yzx + 33.33);
        return fract((q.x + q.y) * q.z);
    }

    // Smooth, between 0 and 1.
    static float drift(float x, float y) {
        float2 p = float2(x, y), cell = floor(p), f = p - cell;
        f = f * f * (3 - 2 * f);
        return mix(mix(scatter(cell), scatter(cell + float2(1, 0)), f.x),
                   mix(scatter(cell + float2(0, 1)), scatter(cell + 1), f.x), f.y);
    }

    static float3 colour(constant float *u, float at) {
        at = clamp(at, 0.0, 1.0) * 2;
        int i = min(int(at), 1);
        float3 a = float3(u[6 + i * 3], u[7 + i * 3], u[8 + i * 3]), b = float3(u[9 + i * 3], u[10 + i * 3], u[11 + i * 3]);
        return mix(a, b, smoothstep(0.0, 1.0, at - i));
    }

    static float band(constant float *u, float at) {
        at = clamp(at, 0.0, 1.0) * 31;
        int i = min(int(at), 30);
        return mix(u[18 + i], u[19 + i], smoothstep(0.0, 1.0, at - i));
    }

    // Light that gets brighter without ever being cut off or turning white, and hides as much of the wallpaper
    // as makes it show on a bright one. The grain keeps dim light from showing steps.
    static float4 shown(float3 light, float2 pixel) {
        float most = max(light.r, max(light.g, light.b)), strength = 1 - exp(-most);
        float3 c = light / max(most, 0.0001) * strength;
        c = mix(c, float3(strength), 0.22 * strength * strength);
        float grain = (scatter(pixel) - 0.5) / 255;
        return float4(clamp(c + (strength > 0.004 ? grain : 0), 0.0, 1.0), strength * 0.85);
    }

    // Three ribbons, for bass, middle and treble. Each has a bright lower edge that folds and drifts, and
    // rays that fade upwards.
    fragment float4 aurora(Corner in [[stage_in]], constant float *u [[buffer(0)]]) {
        float across = in.uv.x * u[0] / u[1], t = u[2];
        float3 light = 0;
        for (int r = 0; r < 3; r++) {
            float loud = u[15 + r], seed = r * 17.3, slow = t * (0.05 + 0.014 * r);
            float fold = drift(across * 1.5 + seed, slow) - 0.5;
            float wave = drift(across * 4.2 - slow * 1.7 + seed, slow * 2 + 40) - 0.5;
            float edge = 0.80 - 0.14 * r + fold * 0.42 + wave * 0.15 - 0.06 * loud;
            float above = edge - in.uv.y;
            // The light is seen through folds: rays crowd where the edge is steep.
            float bent = across + fold * 1.7 + wave * 0.6;
            float rays = drift(bent * 15 + seed, t * 0.22) * 0.6 + drift(bent * 44 - seed, t * 0.5) * 0.4;
            float own = band(u, (r + fract(bent * 0.35 + r * 0.31)) / 3);
            float tall = (0.045 + 0.11 * loud + 0.04 * own) * (0.35 + 1.7 * rays * rays * 1.6);
            float body = above > 0 ? exp(-above / tall) : exp(above * 90);
            // Each comes and goes along its way.
            float part = smoothstep(0.22, 0.72, drift(across * 1.1 - seed * 1.3 + slow, slow * 1.4 + 9));
            float strength = (0.2 + 1.7 * loud + 0.8 * own * u[3] + (r == 0 ? 0.6 * u[4] : 0)) * (0.2 + 0.8 * part) * (0.3 + 1.4 * rays * rays * 1.5);
            light += mix(colour(u, r * 0.5), colour(u, r * 0.5 + 0.4), smoothstep(0.0, 0.22, above)) * body * strength;
        }
        // The menu bar stays as it is.
        return shown(light * smoothstep(0.04, 0.22, in.uv.y), in.at.xy);
    }

    // Light that hangs from the bar: bass where it spreads from, treble at the sides.
    fragment float4 curtain(Corner in [[stage_in]], constant float *u [[buffer(0)]]) {
        float x = in.uv.x * u[0], y = in.uv.y * u[1], t = u[2], middle = u[5] * u[0];
        float away = abs(x - middle) / max(middle, u[0] - middle);
        float fold = drift(x / 190, t * 0.16) - 0.5;
        float loud = band(u, pow(saturate(away + fold * 0.05), 0.85));
        float bent = x + fold * 150;
        float rays = drift(bent / 38, t * 0.3) * 0.55 + drift(bent / 12, t * 0.65 + 7) * 0.45;
        rays = smoothstep(0.12, 0.85, rays);
        float tall = (0.035 + 0.34 * loud * loud + 0.09 * u[4] * (1 - away)) * (0.3 + 1.5 * rays) * (1 - 0.25 * away);
        float body = exp(-in.uv.y / tall) * smoothstep(1.0, 0.5, in.uv.y);
        float hem = exp(-y / 2.5) * (0.3 * u[3] + 1.2 * loud);
        float strength = (0.14 * u[3] + 1.9 * loud) * (0.2 + 0.9 * rays);
        return shown((body * strength + hem) * colour(u, away * 1.1 + fold * 0.3), in.at.xy);
    }

    // Waves one on top of the other: how far they lift the surface at x, and how steep it is there.
    static float2 waves(float x, float3 count, float3 tall, float3 phase) {
        float3 k = count * (2 * M_PI_F / 1440), at = k * x + phase;
        return float2(dot(tall, sin(at)), dot(tall * k, cos(at)));
    }

    // One layer of the sea: paint, not light, so it shows on any wallpaper, with a pale line on its surface.
    static float4 water(float3 tint, float cover, float under, float steep) {
        under /= sqrt(1 + steep * steep);
        float line = saturate(1.5 - abs(under - 0.75)) * 0.75, body = saturate(under + 0.5) * cover;
        return float4(mix(tint, float3(1), 0.6) * line + tint * body * (1 - line), line + body * (1 - line));
    }

    // A sea at the foot of the desktop that stands higher the fuller the music is: bass in its long swells, treble in the
    // ripples of its near layer. It stays within a third of the display: 0.30 of 956 points at most, and 31 of waves.
    fragment float4 tide(Corner in [[stage_in]], constant float *u [[buffer(0)]]) {
        // Drawn for a display 956 points high, of which this is the lower 344.
        float scale = u[1] / 344, x = in.uv.x * u[0] / scale, up = (1 - in.uv.y) * 344, sea = u[50] * 344, t = u[2];
        float swell = 0.25 + 0.75 * u[15];
        float2 far = waves(x, float3(2, 5, 9), float3(18, 8, 5) * swell, float3(1 - t * 0.21, 2 - t * 0.33, 0.4 - t * 0.5));
        float2 near = waves(x, float3(3, 7, 11), float3(15, 8, 5) * swell, float3(t * 0.3, 1 + t * 0.5, 2 + t * 0.75));
        // They come and go along the way, as a breeze would make them.
        float breeze = smoothstep(0.2, 0.8, drift(x / 210 - t * 0.12, t * 0.1));
        near += waves(x, float3(19, 26, 37), float3(4, 3, 1.5) * u[17] * breeze, float3(t * 1.7, 4 - t * 2.3, 1 + t * 3.1));
        float3 tint = colour(u, in.uv.x);
        float4 front = water(tint, 0.5, (sea * 0.72 + near.x - up) * scale, near.y);
        float4 all = front + water(tint, 0.3, (sea + far.x - up) * scale, far.y) * (1 - front.a);
        float grain = (scatter(in.at.xy) - 0.5) / 255;
        return float4(clamp(all.rgb + (all.a > 0.004 ? grain : 0), 0.0, 1.0), all.a);
    }
    """
}
