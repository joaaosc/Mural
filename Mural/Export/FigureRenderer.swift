import AppKit
import MuralKit
import SwiftUI

/// O desenho de um cartão de gráfico ou de função numa figura, sempre na aparência clara: ela vai para um papel ou um slide.
enum FigureRenderer {
    private static let fontSize: CGFloat = 11

    static func canRender(_ item: BoardItem) -> Bool { item.plot != nil || item.table?.chart != nil }

    static func figure(of item: BoardItem, options: FigureOptions) -> some View {
        let title = item.table?.chart?.title ?? item.title
        // Desenhada com as letras de sempre e depois reduzida ou ampliada inteira: os números dos eixos, os traços e os símbolos, que o
        // sistema não deixa no tamanho da fonte, acompanham o texto.
        let font = Font.system(size: Self.fontSize)
        let scale = options.size.fontSize / Self.fontSize
        let final = options.size.points
        return VStack(alignment: .leading, spacing: 8) {
            if options.showsTitle, !title.isEmpty {
                Text(title).font(.system(size: Self.fontSize * 1.3, weight: .semibold)).lineLimit(2)
            }
            if let table = item.table, let chart = table.chart {
                TableChart(table: table, chart: chart, font: font)
            } else if let plot = item.plot {
                PlotCurves(plot: plot).font(font)
                PlotLegend(plot: plot).font(font)
            }
        }
        .padding(Self.fontSize)
        .frame(width: final.width / scale, height: final.height / scale)
        .scaleEffect(scale, anchor: .topLeading)
        .frame(width: final.width, height: final.height, alignment: .topLeading)
        .background(options.isTransparent ? .clear : .white)
        .environment(\.colorScheme, .light)
    }

    /// Curvas e letras continuam desenho no PDF: nítidas em qualquer aumento.
    static func pdf(of item: BoardItem, options: FigureOptions) -> Data? {
        let renderer = ImageRenderer(content: figure(of: item, options: options))
        let data = NSMutableData()
        renderer.render { size, draw in
            var box = CGRect(origin: .zero, size: size)
            guard let consumer = CGDataConsumer(data: data), let context = CGContext(consumer: consumer, mediaBox: &box, nil) else {
                return
            }
            context.beginPDFPage(nil)
            draw(context)
            context.endPDFPage()
            context.closePDF()
        }
        return data.isEmpty ? nil : data as Data
    }

    static func image(of item: BoardItem, options: FigureOptions) -> CGImage? {
        let renderer = ImageRenderer(content: figure(of: item, options: options))
        renderer.scale = options.size.pixelScale
        renderer.isOpaque = !options.isTransparent
        return renderer.cgImage
    }
}
