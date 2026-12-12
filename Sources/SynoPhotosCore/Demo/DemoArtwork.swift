import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Procedural demo artwork. The demo library needs no network or bundled
/// photography, yet still looks like a believable photo library: each seed maps
/// deterministically to a scene, palette and composition.
public enum DemoArtwork {

    public static func jpegData(seed: UInt64, width: Int, height: Int, quality: CGFloat = 0.86) -> Data? {
        guard width > 0, height > 0,
              let image = render(seed: seed, width: width, height: height) else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data, UTType.jpeg.identifier as CFString, 1, nil
        ) else { return nil }
        CGImageDestinationAddImage(destination, image, [
            kCGImageDestinationLossyCompressionQuality: quality
        ] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    public static func render(seed: UInt64, width: Int, height: Int) -> CGImage? {
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        var renderer = Renderer(context: context, width: CGFloat(width), height: CGFloat(height), seed: seed)
        renderer.draw()
        return context.makeImage()
    }

    // MARK: - Palette

    struct Palette {
        var skyTop: CGColor
        var skyMid: CGColor
        var skyBottom: CGColor
        var sun: CGColor
        var glow: CGColor
        var far: CGColor
        var mid: CGColor
        var near: CGColor
        var water: CGColor
        var accent: CGColor
        var haze: CGColor

        static func make(index: Int, rng: inout SplitMix64) -> Palette {
            let palettes: [[String]] = [
                // dusk alpine
                ["#2B3457", "#92618A", "#F4A26B", "#FFE1A8", "#FFB56B", "#6D6E9C", "#4A4B76", "#26263F", "#8B6B8E", "#F7C18D", "#E9B9A0"],
                // tropical ocean
                ["#1E4D6B", "#3C8FA8", "#F4C995", "#FFF2C9", "#FFD79A", "#3A7C8C", "#2B6474", "#173C4B", "#2B7A8C", "#F2D2A0", "#A8D8DC"],
                // desert
                ["#5B4769", "#C97C74", "#F4B77E", "#FFE9B5", "#FFC98F", "#C98A70", "#A86856", "#6E3F3A", "#C98562", "#F3C08B", "#E8B08B"],
                // foggy forest
                ["#25372F", "#4F6E5A", "#93A98C", "#E6E8C9", "#CFE0B8", "#5E7B66", "#3E5C4B", "#1D3228", "#4D6B58", "#D7E2BC", "#A9BFA2"],
                // city night
                ["#0B1026", "#1C2C54", "#425C86", "#FFD489", "#F5A85B", "#23345A", "#182645", "#0A1124", "#12203D", "#FFD08A", "#7E95C4"],
                // aurora
                ["#08131F", "#0E2C3A", "#174A4B", "#D7F9E4", "#8FFFD2", "#143B44", "#0F2F38", "#061720", "#0D2B35", "#9BFFD9", "#4B8C8A"],
                // abstract bloom
                ["#3B2A4D", "#7A4A73", "#D4757A", "#FFE2B8", "#F6B27A", "#7E5C7E", "#5B4168", "#2B2038", "#5D4266", "#F4BB8C", "#C9A2B8"],
                // flower macro
                ["#101B13", "#1F3223", "#3B543A", "#FFD9E0", "#F5A9B8", "#314B36", "#223629", "#0A120D", "#1C2E22", "#F8C6CF", "#5C7A5E"],
                // snow day
                ["#44637F", "#87A9C2", "#D6E4EE", "#FFF9E7", "#F4E4C2", "#9CB4C6", "#7B99B0", "#5D7C94", "#A9C2D2", "#F7EFE0", "#DDE9F0"],
                // golden coast
                ["#2C5C78", "#5A9DB0", "#E8CFA3", "#FFF0C4", "#FFD79A", "#4C8190", "#376C7E", "#254E5C", "#3D7885", "#F2D9AA", "#CFE2D8"],
                // quiet architecture
                ["#5B4B3C", "#A98364", "#E7D3B4", "#FFF5E2", "#F0C994", "#B99777", "#967458", "#6B4F3C", "#A98567", "#E9D2AE", "#E4CBAE"],
                // rainy bokeh
                ["#171C26", "#2C3A4C", "#56697C", "#FFE1A0", "#F2B65E", "#3A4A5B", "#2A3847", "#151C26", "#273646", "#FFD58A", "#7A8FA0"],
            ]
            let colors = palettes[index % palettes.count].map { CGColor.hex($0) }
            return Palette(
                skyTop: colors[0], skyMid: colors[1], skyBottom: colors[2],
                sun: colors[3], glow: colors[4], far: colors[5],
                mid: colors[6], near: colors[7], water: colors[8],
                accent: colors[9], haze: colors[10]
            )
        }
    }

    // MARK: - Renderer

    struct Renderer {
        let context: CGContext
        let w: CGFloat
        let h: CGFloat
        var rng: SplitMix64
        var palette: Palette
        let scene: Int
        /// 0 = wide landscape, 1 = square, 2 = portrait.
        var orientation: Int = 0

        init(context: CGContext, width: CGFloat, height: CGFloat, seed: UInt64) {
            self.context = context
            self.w = width
            self.h = height
            var rng = SplitMix64(seed: seed &+ 0x9E3779B97F4A7C15)
            self.rng = rng
            let aspect = width / max(height, 1)
            if aspect > 1.15 { orientation = 0 }
            else if aspect < 0.87 { orientation = 2 }
            else { orientation = 1 }
            self.scene = Int(rng.next() % 12)
            self.palette = Palette.make(index: Int((seed >> 8) % 12), rng: &rng)
            _ = rng.next()
        }

        mutating func draw() {
            context.setAllowsAntialiasing(true)
            context.setShouldAntialias(true)
            context.interpolationQuality = .high

            switch scene {
            case 0: drawLakeMountains()
            case 1: drawOcean()
            case 2: drawDesert()
            case 3: drawForest()
            case 4: drawCity()
            case 5: drawAurora()
            case 6: drawBloom()
            case 7: drawFlower()
            case 8: drawSnowPeaks()
            case 9: drawCoast()
            case 10: drawArchitecture()
            default: drawRainBokeh()
            }

            drawVignette()
            drawGrain()
            drawColorWash()
        }

        // MARK: scenes

        mutating func drawLakeMountains() {
            let horizon = h * (0.40 + rng.unit() * 0.10)
            drawSkyGradient(horizon: horizon)

            let sunX = w * (0.25 + rng.unit() * 0.5)
            let sunY = horizon + h * (0.02 + rng.unit() * 0.08)
            drawSun(at: CGPoint(x: sunX, y: sunY), radius: min(w, h) * 0.035, glowRadius: min(w, h) * 0.30)

            drawMountainLayer(baseY: horizon + h * 0.04, peak: h * 0.22, color: palette.far, alpha: 0.75, points: 9)
            drawMountainLayer(baseY: horizon + h * 0.015, peak: h * 0.14, color: palette.mid, alpha: 0.88, points: 7)
            drawMountainLayer(baseY: horizon - h * 0.005, peak: h * 0.07, color: palette.near, alpha: 0.95, points: 6)

            // Water.
            drawVerticalGradient(
                rect: CGRect(x: 0, y: 0, width: w, height: horizon),
                colors: [palette.water, palette.skyMid, palette.skyBottom],
                locations: [0, 0.6, 1],
                alpha: 0.94
            )
            drawReflection(sunX: sunX, horizon: horizon)
            drawWaterRipples(horizon: horizon)
            drawForegroundGrass(baseY: 0, height: h * 0.08)
        }

        mutating func drawOcean() {
            let horizon = h * (0.48 + rng.unit() * 0.08)
            drawSkyGradient(horizon: horizon)
            let sunX = w * (0.3 + rng.unit() * 0.4)
            drawSun(at: CGPoint(x: sunX, y: horizon + h * 0.10), radius: min(w, h) * 0.04, glowRadius: min(w, h) * 0.32)
            drawClouds(horizon: horizon)
            drawVerticalGradient(
                rect: CGRect(x: 0, y: 0, width: w, height: horizon),
                colors: [palette.water, palette.skyMid, palette.skyBottom],
                locations: [0, 0.7, 1], alpha: 0.92
            )
            drawReflection(sunX: sunX, horizon: horizon)
            drawWaterRipples(horizon: horizon, count: 90)
            // Distant headland.
            var path = CGMutablePath()
            path.move(to: CGPoint(x: 0, y: horizon))
            path.addCurve(to: CGPoint(x: w * 0.32, y: horizon),
                          control1: CGPoint(x: w * 0.08, y: horizon + h * 0.02),
                          control2: CGPoint(x: w * 0.20, y: horizon + h * 0.005))
            path.addLine(to: CGPoint(x: 0, y: horizon))
            context.addPath(path)
            context.setFillColor(palette.near.copy(alpha: 0.55)!)
            context.fillPath()
        }

        mutating func drawDesert() {
            drawVerticalGradient(
                rect: CGRect(x: 0, y: 0, width: w, height: h),
                colors: [palette.skyBottom, palette.skyMid, palette.skyTop],
                locations: [0, 0.55, 1]
            )
            let sunX = w * (0.25 + rng.unit() * 0.5)
            drawSun(at: CGPoint(x: sunX, y: h * 0.68), radius: min(w, h) * 0.045, glowRadius: min(w, h) * 0.35)

            for layer in 0..<4 {
                let base = h * (0.10 + CGFloat(layer) * 0.075)
                let amp = h * (0.045 + rng.unit() * 0.045)
                var path = CGMutablePath()
                path.move(to: CGPoint(x: 0, y: 0))
                path.addLine(to: CGPoint(x: 0, y: base))
                var x: CGFloat = 0
                while x <= w {
                    let nx = x / w
                    let y = base + sin(nx * .pi * (1.2 + CGFloat(layer) * 0.5) + rng.unit() * 0.8) * amp
                    path.addLine(to: CGPoint(x: x, y: y))
                    x += w / 14
                }
                path.addLine(to: CGPoint(x: w, y: 0))
                path.closeSubpath()
                let color = layer % 2 == 0 ? palette.mid : palette.near
                context.addPath(path)
                context.setFillColor(color.copy(alpha: 0.55 + CGFloat(layer) * 0.12)!)
                context.fillPath()

                // Wind-carved crest highlight.
                context.setStrokeColor(palette.haze.copy(alpha: 0.22)!)
                context.setLineWidth(max(1, h * 0.0015))
                context.strokePath()
            }
        }

        mutating func drawForest() {
            drawVerticalGradient(
                rect: CGRect(x: 0, y: 0, width: w, height: h),
                colors: [palette.skyBottom, palette.skyMid, palette.skyTop],
                locations: [0, 0.5, 1]
            )
            // Fog bands.
            for i in 0..<5 {
                let y = h * (0.15 + CGFloat(i) * 0.12)
                drawRadialGlow(at: CGPoint(x: w * rng.unit(), y: y),
                               radius: w * 0.55, color: palette.haze.copy(alpha: 0.10)!, inner: 0)
            }
            // Trunks.
            for _ in 0..<14 {
                let x = w * rng.unit()
                let width = w * (0.004 + rng.unit() * 0.012)
                let top = h * (0.45 + rng.unit() * 0.45)
                let lean = (rng.unit() - 0.5) * w * 0.05
                var path = CGMutablePath()
                path.move(to: CGPoint(x: x - width / 2, y: 0))
                path.addLine(to: CGPoint(x: x + width / 2, y: 0))
                path.addLine(to: CGPoint(x: x + lean + width / 3, y: top))
                path.addLine(to: CGPoint(x: x + lean - width / 3, y: top))
                path.closeSubpath()
                context.addPath(path)
                let dark = palette.near.copy(alpha: 0.55 + rng.unit() * 0.35)!
                context.setFillColor(dark)
                context.fillPath()
            }
            // Light rays.
            context.saveGState()
            context.setBlendMode(.screen)
            for _ in 0..<4 {
                let x = w * rng.unit()
                var path = CGMutablePath()
                path.move(to: CGPoint(x: x, y: h))
                path.addLine(to: CGPoint(x: x + w * 0.12, y: h))
                path.addLine(to: CGPoint(x: x + w * 0.25, y: 0))
                path.addLine(to: CGPoint(x: x + w * 0.05, y: 0))
                path.closeSubpath()
                context.addPath(path)
                context.setFillColor(palette.haze.copy(alpha: 0.06)!)
                context.fillPath()
            }
            context.restoreGState()
            drawForegroundGrass(baseY: 0, height: h * 0.12)
        }

        mutating func drawCity() {
            drawVerticalGradient(
                rect: CGRect(x: 0, y: 0, width: w, height: h),
                colors: [palette.skyBottom, palette.skyMid, palette.skyTop],
                locations: [0, 0.35, 1]
            )
            // Stars / haze.
            for _ in 0..<70 {
                let x = w * rng.unit()
                let y = h * (0.55 + rng.unit() * 0.45)
                let r = min(w, h) * (0.0006 + rng.unit() * 0.0012)
                context.setFillColor(palette.haze.copy(alpha: 0.25 + rng.unit() * 0.4)!)
                context.fillEllipse(in: CGRect(x: x, y: y, width: r, height: r))
            }
            let baseline = h * 0.22
            var x: CGFloat = 0
            var buildings: [(CGFloat, CGFloat, CGFloat)] = []
            while x < w {
                let bw = w * (0.045 + rng.unit() * 0.07)
                let bh = h * (0.16 + rng.unit() * 0.42)
                buildings.append((x, bw, bh))
                x += bw * (0.85 + rng.unit() * 0.3)
            }
            for (index, building) in buildings.enumerated() {
                let (bx, bw, bh) = building
                let rect = CGRect(x: bx, y: baseline, width: bw, height: bh)
                let color = index % 2 == 0 ? palette.near : palette.mid
                context.setFillColor(color.copy(alpha: 0.92)!)
                context.fill(rect)
                // Windows.
                let cols = max(2, Int(bw / (w * 0.012)))
                let rows = max(3, Int(bh / (h * 0.035)))
                for row in 0..<rows {
                    for col in 0..<cols where rng.unit() > 0.55 {
                        let ww = bw / CGFloat(cols) * 0.45
                        let wh = bh / CGFloat(rows) * 0.32
                        let wx = bx + bw / CGFloat(cols) * (CGFloat(col) + 0.3)
                        let wy = baseline + bh / CGFloat(rows) * (CGFloat(row) + 0.35)
                        context.setFillColor(palette.accent.copy(alpha: 0.35 + rng.unit() * 0.6)!)
                        context.fill(CGRect(x: wx, y: wy, width: ww, height: wh))
                    }
                }
            }
            // Waterfront reflection.
            drawVerticalGradient(
                rect: CGRect(x: 0, y: 0, width: w, height: baseline),
                colors: [palette.water.copy(alpha: 0.95)!, palette.mid.copy(alpha: 0.7)!, palette.skyTop.copy(alpha: 0.9)!],
                locations: [0, 0.5, 1]
            )
            for (index, building) in buildings.enumerated() {
                let (bx, bw, _) = building
                let alpha = 0.12 + rng.unit() * 0.10
                context.setFillColor((index % 2 == 0 ? palette.accent : palette.mid).copy(alpha: alpha)!)
                context.fill(CGRect(x: bx, y: 0, width: bw, height: baseline * (0.4 + rng.unit() * 0.5)))
            }
            drawWaterRipples(horizon: baseline, count: 35, alpha: 0.08)
        }

        mutating func drawAurora() {
            drawVerticalGradient(
                rect: CGRect(x: 0, y: 0, width: w, height: h),
                colors: [palette.skyBottom, palette.skyMid, palette.skyTop],
                locations: [0, 0.45, 1]
            )
            for _ in 0..<130 {
                let x = w * rng.unit()
                let y = h * (0.35 + rng.unit() * 0.65)
                let r = min(w, h) * (0.0005 + rng.unit() * 0.0014)
                context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.2 + rng.unit() * 0.6))
                context.fillEllipse(in: CGRect(x: x, y: y, width: r, height: r))
            }
            context.saveGState()
            context.setBlendMode(.screen)
            context.setShadow(offset: .zero, blur: min(w, h) * 0.03, color: palette.glow.copy(alpha: 0.55))
            for ribbon in 0..<4 {
                let baseY = h * (0.52 + CGFloat(ribbon) * 0.075)
                for strand in 0..<4 {
                    var path = CGMutablePath()
                    path.move(to: CGPoint(x: -w * 0.1, y: baseY))
                    var x: CGFloat = -w * 0.1
                    while x <= w * 1.1 {
                        let t = x / w
                        let y = baseY
                            + sin(t * .pi * (1.0 + CGFloat(ribbon) * 0.4) + CGFloat(strand) * 0.12) * h * (0.08 + rng.unit() * 0.03)
                            + CGFloat(ribbon) * h * 0.01
                        path.addLine(to: CGPoint(x: x, y: y))
                        x += w / 30
                    }
                    context.addPath(path)
                    let color = strand % 2 == 0 ? palette.glow : palette.accent
                    context.setStrokeColor(color.copy(alpha: 0.07 + CGFloat(strand) * 0.035)!)
                    context.setLineWidth(h * (0.02 + CGFloat(strand) * 0.012))
                    context.strokePath()
                }
            }
            context.restoreGState()
            // Silhouette.
            drawMountainLayer(baseY: h * 0.18, peak: h * 0.10, color: CGColor(red: 0.02, green: 0.04, blue: 0.06, alpha: 1), alpha: 0.96, points: 7)
            drawMountainLayer(baseY: h * 0.10, peak: h * 0.06, color: CGColor(red: 0.01, green: 0.02, blue: 0.03, alpha: 1), alpha: 0.98, points: 6)
        }

        mutating func drawBloom() {
            drawVerticalGradient(
                rect: CGRect(x: 0, y: 0, width: w, height: h),
                colors: [palette.skyBottom, palette.skyMid, palette.skyTop],
                locations: [0, 0.5, 1]
            )
            context.saveGState()
            context.setBlendMode(.screen)
            for i in 0..<9 {
                let color = [palette.glow, palette.accent, palette.haze, palette.sun][i % 4]
                let center = CGPoint(x: w * (0.15 + rng.unit() * 0.7),
                                     y: h * (0.2 + rng.unit() * 0.6))
                drawRadialGlow(at: center,
                               radius: min(w, h) * (0.18 + rng.unit() * 0.30),
                               color: color.copy(alpha: 0.20 + rng.unit() * 0.22)!,
                               inner: 0)
            }
            context.restoreGState()
            // Soft petal-like arcs.
            context.saveGState()
            context.setBlendMode(.softLight)
            for _ in 0..<10 {
                let rect = CGRect(x: w * rng.unit(), y: h * rng.unit(),
                                  width: w * (0.15 + rng.unit() * 0.4),
                                  height: h * (0.10 + rng.unit() * 0.3))
                context.setFillColor(palette.haze.copy(alpha: 0.10)!)
                context.fillEllipse(in: rect)
            }
            context.restoreGState()
        }

        mutating func drawFlower() {
            drawVerticalGradient(
                rect: CGRect(x: 0, y: 0, width: w, height: h),
                colors: [palette.near, palette.mid, palette.skyBottom],
                locations: [0, 0.55, 1]
            )
            // Bokeh.
            context.saveGState()
            context.setBlendMode(.screen)
            for _ in 0..<26 {
                let radius = min(w, h) * (0.01 + rng.unit() * 0.055)
                let center = CGPoint(x: w * rng.unit(), y: h * rng.unit())
                drawRadialGlow(at: center, radius: radius,
                               color: palette.accent.copy(alpha: 0.05 + rng.unit() * 0.12)!, inner: 0.2)
            }
            context.restoreGState()

            let center = CGPoint(x: w * (0.42 + rng.unit() * 0.16), y: h * (0.45 + rng.unit() * 0.15))
            let petalCount = 12 + Int(rng.next() % 8)
            let petalLength = min(w, h) * (0.24 + rng.unit() * 0.10)
            for layer in 0..<2 {
                for i in 0..<petalCount {
                    let angle = CGFloat(i) / CGFloat(petalCount) * .pi * 2 + CGFloat(layer) * 0.14
                    let length = petalLength * (layer == 0 ? 1 : 0.68)
                    let width = length * 0.42
                    context.saveGState()
                    context.translateBy(x: center.x, y: center.y)
                    context.rotate(by: angle)
                    let rect = CGRect(x: length * 0.10, y: -width / 2, width: length, height: width)
                    var path = CGMutablePath()
                    path.addEllipse(in: rect)
                    context.addPath(path)
                    let color = layer == 0 ? palette.glow : palette.accent
                    context.setFillColor(color.copy(alpha: layer == 0 ? 0.55 : 0.75)!)
                    context.fillPath()
                    context.restoreGState()
                }
            }
            drawRadialGlow(at: center, radius: petalLength * 0.28, color: palette.sun.copy(alpha: 0.9)!, inner: 0.2)
            drawGrain(amount: 260)
        }

        mutating func drawSnowPeaks() {
            let horizon = h * 0.32
            drawVerticalGradient(
                rect: CGRect(x: 0, y: 0, width: w, height: h),
                colors: [palette.skyTop, palette.skyMid, palette.haze],
                locations: [0, 0.65, 1]
            )
            drawSun(at: CGPoint(x: w * 0.72, y: h * 0.78), radius: min(w, h) * 0.03, glowRadius: min(w, h) * 0.22)
            drawMountainLayer(baseY: horizon + h * 0.16, peak: h * 0.34, color: palette.far, alpha: 0.7, points: 8, snowy: true)
            drawMountainLayer(baseY: horizon + h * 0.05, peak: h * 0.26, color: palette.mid, alpha: 0.9, points: 7, snowy: true)
            drawMountainLayer(baseY: h * 0.12, peak: h * 0.12, color: palette.near, alpha: 0.97, points: 6)
            // Frosty foreground.
            drawVerticalGradient(
                rect: CGRect(x: 0, y: 0, width: w, height: h * 0.13),
                colors: [CGColor.hex("#E8F1F5"), palette.haze],
                locations: [0, 1], alpha: 0.85
            )
        }

        mutating func drawCoast() {
            let horizon = h * 0.46
            drawSkyGradient(horizon: horizon)
            drawClouds(horizon: horizon)
            drawSun(at: CGPoint(x: w * 0.70, y: horizon + h * 0.16), radius: min(w, h) * 0.035, glowRadius: min(w, h) * 0.25)
            drawVerticalGradient(
                rect: CGRect(x: 0, y: 0, width: w, height: horizon),
                colors: [palette.water, palette.skyMid, palette.skyBottom],
                locations: [0, 0.65, 1], alpha: 0.95
            )
            drawWaterRipples(horizon: horizon, count: 45)
            // Cliff.
            var cliff = CGMutablePath()
            cliff.move(to: CGPoint(x: w * 0.34, y: 0))
            cliff.addCurve(to: CGPoint(x: w * 0.66, y: h * 0.26),
                           control1: CGPoint(x: w * 0.50, y: h * 0.06),
                           control2: CGPoint(x: w * 0.52, y: h * 0.22))
            cliff.addCurve(to: CGPoint(x: w, y: h * 0.20),
                           control1: CGPoint(x: w * 0.78, y: h * 0.30),
                           control2: CGPoint(x: w * 0.88, y: h * 0.22))
            cliff.addLine(to: CGPoint(x: w, y: 0))
            cliff.closeSubpath()
            context.addPath(cliff)
            context.setFillColor(palette.near.copy(alpha: 0.95)!)
            context.fillPath()
            context.addPath(cliff)
            context.setFillColor(palette.accent.copy(alpha: 0.08)!)
            context.fillPath()
        }

        mutating func drawArchitecture() {
            drawVerticalGradient(
                rect: CGRect(x: 0, y: 0, width: w, height: h),
                colors: [palette.skyBottom, palette.skyMid, palette.skyTop],
                locations: [0, 0.5, 1]
            )
            // Sunlit wall and window.
            context.setFillColor(palette.haze.copy(alpha: 0.9)!)
            context.fill(CGRect(x: w * 0.48, y: 0, width: w * 0.52, height: h))
            context.setFillColor(palette.mid.copy(alpha: 0.55)!)
            context.fill(CGRect(x: 0, y: 0, width: w * 0.48, height: h))
            let window = CGRect(x: w * 0.15, y: h * 0.18, width: w * 0.22, height: h * 0.55)
            context.setFillColor(CGColor.hex("#2B2B2E").copy(alpha: 0.8)!)
            context.fill(window)
            context.setStrokeColor(palette.accent.copy(alpha: 0.35)!)
            context.setLineWidth(max(2, w * 0.004))
            context.stroke(window)
            // Cast shadow.
            context.saveGState()
            context.setBlendMode(.multiply)
            var shadow = CGMutablePath()
            shadow.move(to: CGPoint(x: w * 0.48, y: 0))
            shadow.addLine(to: CGPoint(x: w * 0.78, y: 0))
            shadow.addLine(to: CGPoint(x: w * 0.92, y: h))
            shadow.addLine(to: CGPoint(x: w * 0.48, y: h))
            shadow.closeSubpath()
            context.addPath(shadow)
            context.setFillColor(palette.near.copy(alpha: 0.16)!)
            context.fillPath()
            context.restoreGState()
            // Plant silhouette.
            for stem in 0..<7 {
                let baseX = w * (0.02 + CGFloat(stem) * 0.035)
                var path = CGMutablePath()
                path.move(to: CGPoint(x: baseX, y: 0))
                path.addQuadCurve(to: CGPoint(x: baseX + w * 0.06, y: h * (0.3 + rng.unit() * 0.4)),
                                  control: CGPoint(x: baseX - w * 0.06, y: h * 0.2))
                context.addPath(path)
                context.setStrokeColor(CGColor(red: 0.10, green: 0.16, blue: 0.10, alpha: 0.8))
                context.setLineWidth(max(1.5, w * 0.003))
                context.strokePath()
            }
        }

        mutating func drawRainBokeh() {
            drawVerticalGradient(
                rect: CGRect(x: 0, y: 0, width: w, height: h),
                colors: [palette.skyBottom, palette.skyMid, palette.skyTop],
                locations: [0, 0.5, 1]
            )
            context.saveGState()
            context.setBlendMode(.screen)
            for _ in 0..<36 {
                let radius = min(w, h) * (0.012 + rng.unit() * 0.075)
                let center = CGPoint(x: w * rng.unit(), y: h * rng.unit())
                let color = rng.unit() > 0.4 ? palette.accent : palette.glow
                drawRadialGlow(at: center, radius: radius,
                               color: color.copy(alpha: 0.05 + rng.unit() * 0.16)!, inner: 0.3)
            }
            context.restoreGState()
            // Glass streaks.
            for _ in 0..<30 {
                let x = w * rng.unit()
                let y = h * rng.unit()
                let length = h * (0.02 + rng.unit() * 0.14)
                var path = CGMutablePath()
                path.move(to: CGPoint(x: x, y: y))
                path.addLine(to: CGPoint(x: x + (rng.unit() - 0.5) * w * 0.01, y: y - length))
                context.addPath(path)
                context.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.04 + rng.unit() * 0.08))
                context.setLineWidth(max(1, w * 0.0018))
                context.strokePath()
            }
        }

        // MARK: drawing helpers

        mutating func drawSkyGradient(horizon: CGFloat) {
            drawVerticalGradient(
                rect: CGRect(x: 0, y: 0, width: w, height: h),
                colors: [palette.skyBottom, palette.skyMid, palette.skyTop],
                locations: [0, 0.75, 1.15]
            )
            // Warm haze near horizon.
            drawVerticalGradient(
                rect: CGRect(x: 0, y: horizon - h * 0.02, width: w, height: h * 0.30),
                colors: [palette.glow.copy(alpha: 0.35)!, palette.glow.copy(alpha: 0.0)!],
                locations: [0.35, 1]
            )
        }

        mutating func drawSun(at center: CGPoint, radius: CGFloat, glowRadius: CGFloat) {
            context.saveGState()
            context.setBlendMode(.screen)
            drawRadialGlow(at: center, radius: glowRadius, color: palette.glow.copy(alpha: 0.45)!, inner: 0)
            drawRadialGlow(at: center, radius: radius * 2.1, color: palette.sun.copy(alpha: 0.55)!, inner: 0)
            context.restoreGState()
            context.setFillColor(palette.sun.copy(alpha: 0.95)!)
            context.fillEllipse(in: CGRect(x: center.x - radius, y: center.y - radius,
                                           width: radius * 2, height: radius * 2))
        }

        mutating func drawClouds(horizon: CGFloat) {
            for _ in 0..<5 {
                let cx = w * rng.unit()
                let cy = horizon + h * (0.06 + rng.unit() * 0.32)
                let cw = w * (0.14 + rng.unit() * 0.3)
                let ch = h * (0.012 + rng.unit() * 0.03)
                context.setFillColor(palette.haze.copy(alpha: 0.06 + rng.unit() * 0.10)!)
                context.fillEllipse(in: CGRect(x: cx - cw / 2, y: cy - ch / 2, width: cw, height: ch))
                context.fillEllipse(in: CGRect(x: cx - cw * 0.3, y: cy + ch * 0.1, width: cw * 0.7, height: ch * 0.9))
            }
        }

        mutating func drawMountainLayer(baseY: CGFloat, peak: CGFloat, color: CGColor,
                                        alpha: CGFloat, points: Int, snowy: Bool = false) {
            var heights: [CGFloat] = []
            for i in 0...points {
                let normalized = CGFloat(i) / CGFloat(points)
                let shape = sin(normalized * .pi)
                let jag = (rng.unit() - 0.35) * peak * 0.65
                heights.append(max(0, shape * peak + jag * shape))
            }
            // Guarantee a dominant peak.
            let mainPeak = 1 + Int(rng.next() % UInt64(max(1, points - 2)))
            heights[mainPeak] = max(heights[mainPeak], peak * (0.8 + rng.unit() * 0.4))

            let path = CGMutablePath()
            path.move(to: CGPoint(x: 0, y: baseY))
            for i in 0...points {
                let x = w * CGFloat(i) / CGFloat(points)
                let y = baseY + heights[i]
                if i == 0 { path.addLine(to: CGPoint(x: x, y: y)) }
                else {
                    let prevX = w * CGFloat(i - 1) / CGFloat(points)
                    let prevY = baseY + heights[i - 1]
                    let midX = (prevX + x) / 2
                    let midY = (prevY + y) / 2
                    path.addQuadCurve(to: CGPoint(x: midX, y: midY),
                                      control: CGPoint(x: prevX, y: prevY))
                }
            }
            path.addLine(to: CGPoint(x: w, y: baseY))
            path.addLine(to: CGPoint(x: w, y: 0))
            path.addLine(to: CGPoint(x: 0, y: 0))
            path.closeSubpath()

            context.saveGState()
            context.addPath(path)
            context.clip()
            drawVerticalGradient(
                rect: CGRect(x: 0, y: 0, width: w, height: baseY + peak + h * 0.1),
                colors: [color.copy(alpha: alpha)!, color.copy(alpha: min(1, alpha + 0.1))!],
                locations: [0.35, 1]
            )
            if snowy {
                // Snow caps around high points.
                for i in 0...points where heights[i] > peak * 0.62 {
                    let x = w * CGFloat(i) / CGFloat(points)
                    let y = baseY + heights[i]
                    var cap = CGMutablePath()
                    cap.move(to: CGPoint(x: x - peak * 0.16, y: y - peak * 0.16))
                    cap.addLine(to: CGPoint(x: x, y: y))
                    cap.addLine(to: CGPoint(x: x + peak * 0.14, y: y - peak * 0.12))
                    cap.closeSubpath()
                    context.addPath(cap)
                    context.setFillColor(CGColor(red: 0.95, green: 0.97, blue: 1, alpha: 0.55))
                    context.fillPath()
                }
            }
            context.restoreGState()

            // Atmospheric haze on the ridge line.
            context.saveGState()
            context.setBlendMode(.screen)
            context.addPath(path)
            context.clip()
            drawLinearGradient(
                colors: [palette.haze.copy(alpha: 0.0)!, palette.haze.copy(alpha: 0.10)!],
                start: CGPoint(x: 0, y: baseY), end: CGPoint(x: 0, y: baseY + peak)
            )
            context.restoreGState()
        }

        mutating func drawReflection(sunX: CGFloat, horizon: CGFloat) {
            context.saveGState()
            context.setBlendMode(.screen)
            let widthFactor = 0.02 + rng.unit() * 0.05
            for _ in 0..<45 {
                let y = CGFloat(rng.unit()) * horizon * 0.95
                let spread = widthFactor * w * (1 - y / horizon * 0.6)
                let x = sunX + (rng.unit() - 0.5) * spread * 2
                let rw = w * (0.01 + rng.unit() * 0.04)
                let rh = max(1, h * 0.002)
                context.setFillColor(palette.sun.copy(alpha: 0.06 + rng.unit() * 0.2)!)
                context.fillEllipse(in: CGRect(x: x - rw / 2, y: y, width: rw, height: rh))
            }
            context.restoreGState()
        }

        mutating func drawWaterRipples(horizon: CGFloat, count: Int = 60, alpha: CGFloat = 0.10) {
            context.saveGState()
            context.setBlendMode(.screen)
            for _ in 0..<count {
                let y = CGFloat(rng.unit()) * horizon
                let length = w * (0.03 + rng.unit() * 0.25)
                let x = w * rng.unit() - length / 2
                var path = CGMutablePath()
                path.move(to: CGPoint(x: x, y: y))
                path.addQuadCurve(to: CGPoint(x: x + length, y: y),
                                  control: CGPoint(x: x + length / 2, y: y + h * 0.004 * rng.unit()))
                context.addPath(path)
                context.setStrokeColor(palette.haze.copy(alpha: alpha * (0.3 + rng.unit()))!)
                context.setLineWidth(max(0.6, h * 0.0012))
                context.strokePath()
            }
            context.restoreGState()
        }

        mutating func drawForegroundGrass(baseY: CGFloat, height: CGFloat) {
            context.saveGState()
            for _ in 0..<120 {
                let x = w * rng.unit()
                let bladeH = height * (0.25 + rng.unit() * 0.75)
                var path = CGMutablePath()
                path.move(to: CGPoint(x: x, y: baseY))
                path.addQuadCurve(to: CGPoint(x: x + (rng.unit() - 0.5) * w * 0.02, y: baseY + bladeH),
                                  control: CGPoint(x: x + (rng.unit() - 0.5) * w * 0.03, y: baseY + bladeH * 0.5))
                context.addPath(path)
                context.setStrokeColor(palette.near.copy(alpha: 0.3 + rng.unit() * 0.5)!)
                context.setLineWidth(max(0.8, w * 0.0015))
                context.strokePath()
            }
            context.restoreGState()
        }

        mutating func drawVignette() {
            guard let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: [CGColor(red: 0, green: 0, blue: 0, alpha: 0),
                         CGColor(red: 0, green: 0, blue: 0, alpha: 0.30)] as CFArray,
                locations: [0.45, 1]
            ) else { return }
            let center = CGPoint(x: w / 2, y: h * 0.52)
            context.drawRadialGradient(
                gradient,
                startCenter: center, startRadius: min(w, h) * 0.25,
                endCenter: center, endRadius: max(w, h) * 0.80,
                options: [.drawsAfterEndLocation]
            )
        }

        mutating func drawColorWash() {
            context.saveGState()
            context.setBlendMode(.softLight)
            context.setFillColor(palette.accent.copy(alpha: 0.10)!)
            context.fill(CGRect(x: 0, y: 0, width: w, height: h))
            context.restoreGState()
        }

        mutating func drawGrain(amount: Int = 700) {
            context.saveGState()
            context.setBlendMode(.overlay)
            for _ in 0..<amount {
                let alpha = rng.unit() * 0.10
                context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: alpha))
                let size = max(0.6, min(w, h) * 0.0012)
                context.fill(CGRect(x: w * rng.unit(), y: h * rng.unit(), width: size, height: size))
            }
            context.restoreGState()
        }

        mutating func drawRadialGlow(at center: CGPoint, radius: CGFloat, color: CGColor, inner: CGFloat) {
            guard radius > 0,
                  let gradient = CGGradient(
                    colorsSpace: CGColorSpaceCreateDeviceRGB(),
                    colors: [color, color.copy(alpha: 0)!] as CFArray,
                    locations: [inner, 1]
                  ) else { return }
            context.drawRadialGradient(
                gradient,
                startCenter: center, startRadius: 0,
                endCenter: center, endRadius: radius,
                options: []
            )
        }

        mutating func drawVerticalGradient(rect: CGRect, colors: [CGColor], locations: [CGFloat], alpha: CGFloat = 1) {
            guard let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: colors.map { $0.copy(alpha: $0.alpha * alpha) ?? $0 } as CFArray,
                locations: locations
            ) else { return }
            context.saveGState()
            context.clip(to: rect)
            context.drawLinearGradient(
                gradient,
                start: CGPoint(x: rect.minX, y: rect.minY),
                end: CGPoint(x: rect.minX, y: rect.maxY),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
            context.restoreGState()
        }

        mutating func drawLinearGradient(colors: [CGColor], start: CGPoint, end: CGPoint) {
            guard let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: colors as CFArray,
                locations: nil
            ) else { return }
            context.drawLinearGradient(gradient, start: start, end: end,
                                       options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
    }
}

// MARK: - Deterministic randomness

struct SplitMix64 {
    var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state = state &+ 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }

    mutating func unit() -> CGFloat {
        CGFloat(next() >> 11) / CGFloat(1 << 53)
    }
}

extension CGColor {
    static func hex(_ hex: String) -> CGColor {
        var value = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        if value.count == 3 {
            value = value.map { "\($0)\($0)" }.joined()
        }
        var number: UInt64 = 0
        Scanner(string: value).scanHexInt64(&number)
        let r = CGFloat((number >> 16) & 0xFF) / 255
        let g = CGFloat((number >> 8) & 0xFF) / 255
        let b = CGFloat(number & 0xFF) / 255
        return CGColor(red: r, green: g, blue: b, alpha: 1)
    }
}
