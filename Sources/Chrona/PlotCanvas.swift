import AppKit
import SwiftUI

/// Both renderers consume the same chart geometry. Some virtual Intel GPUs abort when SwiftUI creates a Canvas.
struct PlotCanvas: View {
    let render: (PlotContext, CGSize) -> Void

    private var useQuartz: Bool {
        #if arch(x86_64)
            true
        #else
            #if DEBUG
                ProcessInfo.processInfo.environment["CHRONA_QUARTZ"] == "1"
            #else
                false
            #endif
        #endif
    }

    var body: some View {
        if useQuartz {
            GeometryReader { proxy in
                // Resolve model and selection state during the SwiftUI update, never in AppKit's drawing pass.
                let buffer = PlotBuffer()
                let _ = render(PlotContext(buffer: buffer), proxy.size)
                ZStack(alignment: .topLeading) {
                    QuartzLayer(marks: buffer.marks)
                    ForEach(buffer.labels.indices, id: \.self) { index in
                        let (text, point) = buffer.labels[index]
                        text.fixedSize().position(point)
                    }
                }.frame(width: proxy.size.width, height: proxy.size.height).allowsHitTesting(false)
            }
        } else {
            Canvas { context, size in render(PlotContext(native: context), size) }
        }
    }
}

private final class PlotBuffer {
    var marks = [QuartzMark]()
    var labels = [(Text, CGPoint)]()
}

struct PlotContext {
    enum Paint {
        case color(Color)
        case linearGradient(Gradient, startPoint: CGPoint, endPoint: CGPoint)

        var native: GraphicsContext.Shading {
            switch self {
            case .color(let value): .color(value)
            case .linearGradient(let gradient, let start, let end):
                .linearGradient(gradient, startPoint: start, endPoint: end)
            }
        }
    }
    fileprivate var native: GraphicsContext? = nil
    fileprivate var buffer: PlotBuffer? = nil
    var opacity = 1.0
    fileprivate var mask: Path? = nil

    mutating func clip(to path: Path) { mask = path }

    func draw(_ text: Text, at point: CGPoint) {
        if let native { native.draw(text, at: point) } else { buffer?.labels.append((text, point)) }
    }

    func fill(_ path: Path, with paint: Paint) {
        draw(path, paint, nil)
    }

    func stroke(_ path: Path, with paint: Paint, lineWidth: CGFloat) {
        draw(path, paint, StrokeStyle(lineWidth: lineWidth))
    }

    func stroke(_ path: Path, with paint: Paint, style: StrokeStyle) {
        draw(path, paint, style)
    }

    private func draw(_ path: Path, _ paint: Paint, _ style: StrokeStyle?) {
        if var native {
            if opacity != 1 { native.opacity *= opacity }
            if let mask { native.clip(to: mask) }
            if let style {
                native.stroke(path, with: paint.native, style: style)
            } else {
                native.fill(path, with: paint.native)
            }
        } else {
            buffer?.marks.append(QuartzMark(path: path, paint: paint, style: style, opacity: opacity, mask: mask))
        }
    }
}

private struct QuartzMark {
    let path: Path
    let paint: PlotContext.Paint
    let style: StrokeStyle?
    let opacity: Double
    let mask: Path?

    func draw(in context: CGContext, environment: EnvironmentValues) {
        context.saveGState()
        defer { context.restoreGState() }
        context.setAlpha(opacity)
        if let mask {
            context.addPath(mask.cgPath)
            context.clip()
        }
        context.addPath(path.cgPath)
        if let style {
            context.setLineWidth(style.lineWidth)
            context.setLineCap(style.lineCap)
            context.setLineJoin(style.lineJoin)
            context.setMiterLimit(style.miterLimit)
            context.setLineDash(phase: style.dashPhase, lengths: style.dash)
        }
        switch paint {
        case .color(let color):
            let value = color.resolve(in: environment).cgColor
            if style != nil {
                context.setStrokeColor(value)
                context.strokePath()
            } else {
                context.setFillColor(value)
                context.fillPath()
            }
        case .linearGradient(let gradient, let start, let end):
            if style != nil { context.replacePathWithStrokedPath() }
            context.clip()
            let colors = gradient.stops.map { $0.color.resolve(in: environment).cgColor }
            let locations = gradient.stops.map(\.location)
            if let fill = CGGradient(
                colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray,
                locations: locations)
            {
                context.drawLinearGradient(
                    fill, start: start, end: end,
                    options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }
        }
    }
}

private struct QuartzLayer: NSViewRepresentable {
    let marks: [QuartzMark]

    final class Layer: NSView {
        var marks = [QuartzMark]()
        var environment = EnvironmentValues()
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func draw(_ dirtyRect: NSRect) {
            guard let context = NSGraphicsContext.current?.cgContext else { return }
            context.saveGState()
            defer { context.restoreGState() }
            context.clip(to: bounds)
            for mark in marks { mark.draw(in: context, environment: environment) }
        }
    }
    func makeNSView(context: Context) -> Layer { Layer(frame: .zero) }
    func updateNSView(_ view: Layer, context: Context) {
        view.marks = marks
        view.environment = context.environment
        view.needsDisplay = true
    }
}
