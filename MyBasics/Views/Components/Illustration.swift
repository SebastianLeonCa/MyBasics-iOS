import SwiftUI

/// Ilustraciones planas dibujadas con vectores en una cuadrícula de 100 × 100.
/// No usan imágenes: se ven nítidas a cualquier tamaño y sirven en claro y oscuro.
struct Illustration: View {
    enum Kind: CaseIterable {
        // Categorías
        case bowl, groceries, car, house, screen, medicine, popcorn, box
        // Pantallas vacías y errores
        case wallet, friends, calendar, cloud

        /// Ilustración para el ícono de una categoría (nil = se usa el símbolo).
        init?(categoryIcon: String) {
            switch categoryIcon {
            case "fork.knife": self = .bowl
            case "cart": self = .groceries
            case "car": self = .car
            case "house": self = .house
            case "repeat": self = .screen
            case "cross.case": self = .medicine
            case "gamecontroller": self = .popcorn
            case "ellipsis.circle": self = .box
            default: return nil
            }
        }
    }

    let kind: Kind

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width, size.height) / 100
            context.translateBy(x: (size.width - 100 * scale) / 2, y: (size.height - 100 * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            Pen(context: context).draw(kind)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// Atajos para dibujar formas rellenas.
private struct Pen {
    let context: GraphicsContext

    private func color(_ hex: String) -> GraphicsContext.Shading { .color(Color(hex: hex) ?? .gray) }

    func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ hex: String, r: CGFloat = 0) {
        context.fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r), with: color(hex))
    }

    func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ hex: String) { oval(x, y, r, r, hex) }

    func oval(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat, _ hex: String) {
        context.fill(Path(ellipseIn: CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2)), with: color(hex))
    }

    func shape(_ hex: String, _ build: (inout Path) -> Void) {
        var path = Path()
        build(&path)
        context.fill(path, with: color(hex))
    }

    func polygon(_ hex: String, _ points: [(CGFloat, CGFloat)]) {
        shape(hex) { p in
            p.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
            p.closeSubpath()
        }
    }

    func line(_ points: [(CGFloat, CGFloat)], _ hex: String, width: CGFloat) {
        var path = Path()
        path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
        context.stroke(path, with: color(hex), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }

    func rotated(_ degrees: Double, around x: CGFloat, _ y: CGFloat, _ draw: (Pen) -> Void) {
        var copy = context
        copy.translateBy(x: x, y: y)
        copy.rotate(by: .degrees(degrees))
        copy.translateBy(x: -x, y: -y)
        draw(Pen(context: copy))
    }

    func coin(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
        dot(x, y, r, "#F2A93B")
        dot(x, y, r * 0.74, "#FFCB66")
        rect(x - r * 0.12, y - r * 0.4, r * 0.24, r * 0.8, "#F2A93B", r: r * 0.12)
    }

    func draw(_ kind: Illustration.Kind) {
        switch kind {
        case .bowl: bowl()
        case .groceries: groceries()
        case .car: car()
        case .house: house()
        case .screen: screen()
        case .medicine: medicine()
        case .popcorn: popcorn()
        case .box: box()
        case .wallet: wallet()
        case .friends: friends()
        case .calendar: calendar()
        case .cloud: cloud()
        }
    }

    // MARK: - Categorías

    private func bowl() {
        rotated(24, around: 74, 30) { $0.rect(71, 6, 4, 46, "#C98B5B", r: 2); $0.rect(79, 6, 4, 46, "#B47746", r: 2) }
        dot(28, 46, 13, "#6BBF59"); dot(42, 38, 14, "#8AD06F"); dot(62, 42, 14, "#58A84A")
        dot(52, 45, 11, "#FF6B57"); dot(49, 42, 3, "#FF9A8A")
        oval(74, 48, 10, 8, "#FFFFFF"); dot(74, 48, 4.5, "#FFC145")
        shape("#FF8F4F") { p in
            p.move(to: CGPoint(x: 10, y: 50))
            p.addLine(to: CGPoint(x: 90, y: 50))
            p.addCurve(to: CGPoint(x: 62, y: 86), control1: CGPoint(x: 90, y: 70), control2: CGPoint(x: 78, y: 82))
            p.addLine(to: CGPoint(x: 38, y: 86))
            p.addCurve(to: CGPoint(x: 10, y: 50), control1: CGPoint(x: 22, y: 82), control2: CGPoint(x: 10, y: 70))
        }
        rect(8, 47, 84, 8, "#FFB07F", r: 4)
        rect(36, 84, 28, 6, "#E0702F", r: 3)
    }

    private func groceries() {
        rotated(14, around: 66, 30) {
            $0.rect(60, 6, 14, 48, "#E0A15C", r: 7)
            $0.line([(63, 18), (70, 15)], "#C2813B", width: 2)
            $0.line([(63, 28), (70, 25)], "#C2813B", width: 2)
        }
        oval(34, 28, 8, 17, "#58A84A"); oval(24, 34, 7, 14, "#8AD06F"); oval(44, 34, 7, 14, "#6BBF59")
        dot(55, 38, 9, "#FF6B57"); line([(55, 30), (58, 26)], "#58A84A", width: 2)
        polygon("#E9C79B", [(16, 42), (84, 42), (79, 92), (21, 92)])
        polygon("#D9B081", [(66, 42), (84, 42), (79, 92), (68, 92)])
        polygon("#F4DAB6", [(16, 42), (84, 42), (83, 50), (17, 50)])
        dot(44, 70, 9, "#FFFFFF"); dot(44, 70, 5, "#58A84A")
    }

    private func car() {
        shape("#3A7BE0") { p in
            p.move(to: CGPoint(x: 24, y: 50))
            p.addLine(to: CGPoint(x: 34, y: 30))
            p.addQuadCurve(to: CGPoint(x: 42, y: 25), control: CGPoint(x: 37, y: 25))
            p.addLine(to: CGPoint(x: 62, y: 25))
            p.addQuadCurve(to: CGPoint(x: 70, y: 30), control: CGPoint(x: 67, y: 25))
            p.addLine(to: CGPoint(x: 82, y: 50))
            p.closeSubpath()
        }
        polygon("#D6ECFF", [(32, 49), (40, 32), (51, 32), (51, 49)])
        polygon("#BFE0FA", [(55, 49), (55, 32), (64, 32), (73, 49)])
        rect(6, 47, 88, 26, "#5A97F2", r: 11)
        rect(6, 62, 88, 11, "#3A7BE0", r: 5)
        rect(86, 53, 8, 6, "#FFD873", r: 3); rect(6, 53, 6, 6, "#FF6B57", r: 3)
        rect(57, 54, 9, 3, "#D6ECFF", r: 1.5)
        for x in [28.0, 72.0] { dot(x, 73, 12, "#2C2C2A"); dot(x, 73, 5.5, "#D9D5CB") }
    }

    private func house() {
        rect(80, 62, 5, 26, "#A9714A", r: 2); dot(82, 52, 14, "#6BBF59"); dot(78, 46, 7, "#8AD06F")
        rect(58, 16, 9, 20, "#B9825C", r: 1)
        rect(16, 44, 56, 44, "#FFE9D2", r: 3)
        polygon("#8E6BE8", [(44, 12), (82, 48), (6, 48)])
        polygon("#7452D0", [(44, 12), (82, 48), (70, 48), (44, 23), (18, 48), (6, 48)])
        rect(37, 60, 15, 28, "#C77B4A", r: 3); dot(48, 75, 1.6, "#FFD873")
        rect(21, 56, 11, 12, "#9FD8F5", r: 2); rect(57, 56, 11, 12, "#9FD8F5", r: 2)
        rect(8, 86, 84, 5, "#8AD06F", r: 2.5)
    }

    private func screen() {
        rect(40, 72, 20, 12, "#4A4BA8"); rect(28, 82, 44, 6, "#6C6ED6", r: 3)
        rect(7, 16, 86, 60, "#4A4BA8", r: 9)
        rect(12, 21, 76, 50, "#8587EE", r: 5)
        dot(50, 44, 15, "#FFFFFF")
        polygon("#FF8F4F", [(45, 36), (45, 52), (59, 44)])
        rect(20, 63, 60, 3, "#B4B5F7", r: 1.5); rect(20, 63, 26, 3, "#FFB07F", r: 1.5)
    }

    private func medicine() {
        rect(20, 30, 40, 60, "#FF7FA6", r: 8)
        rect(24, 14, 32, 18, "#F4F1EA", r: 4); rect(24, 25, 32, 3, "#D9D5CB")
        rect(20, 46, 40, 28, "#FFFFFF")
        rect(37, 50, 6, 20, "#E8386D", r: 1.5); rect(30, 57, 20, 6, "#E8386D", r: 1.5)
        rotated(-38, around: 74, 70) {
            $0.rect(58, 62, 34, 16, "#5A97F2", r: 8)
            $0.rect(75, 62, 17, 16, "#FFFFFF", r: 8); $0.rect(75, 62, 8, 16, "#FFFFFF")
        }
    }

    private func popcorn() {
        for (x, y, r) in [(28.0, 34.0, 10.0), (42, 26, 11), (58, 26, 11), (72, 34, 10), (35, 40, 9), (50, 38, 11), (65, 40, 9)] {
            dot(x, y, r, "#FFE08A"); dot(x - 2, y - 2, r * 0.5, "#FFF3CC")
        }
        polygon("#FFFFFF", [(18, 42), (82, 42), (74, 92), (26, 92)])
        polygon("#FF6B57", [(18, 42), (31, 42), (36, 92), (26, 92)])
        polygon("#FF6B57", [(44, 42), (56, 42), (55, 92), (45, 92)])
        polygon("#FF6B57", [(69, 42), (82, 42), (74, 92), (64, 92)])
        rect(16, 39, 68, 7, "#E2513D", r: 3.5)
    }

    private func box() {
        polygon("#D9A066", [(12, 38), (50, 50), (50, 92), (12, 78)])
        polygon("#C2874C", [(88, 38), (50, 50), (50, 92), (88, 78)])
        polygon("#EBC08D", [(12, 38), (50, 26), (88, 38), (50, 50)])
        polygon("#FFF1DC", [(26, 33.5), (35, 30.7), (73, 42.7), (64, 45.6)])
        polygon("#F1DDBF", [(64, 45.6), (73, 42.7), (73, 56), (64, 59)])
        dot(28, 16, 4, "#FF8F4F"); dot(72, 14, 3, "#8587EE"); dot(50, 9, 3.5, "#6BBF59")
    }

    // MARK: - Pantallas vacías

    private func wallet() {
        dot(50, 52, 44, "#FFE3CF")
        rotated(-10, around: 42, 34) { $0.rect(22, 20, 44, 30, "#8587EE", r: 4); $0.rect(22, 27, 44, 5, "#4A4BA8") }
        rotated(7, around: 58, 34) { $0.rect(36, 22, 42, 28, "#6BBF59", r: 4); $0.rect(41, 28, 14, 3, "#D3F0CB", r: 1.5) }
        rect(16, 36, 68, 44, "#C9653A", r: 9)
        rect(16, 44, 68, 36, "#E37B48", r: 9)
        rect(60, 54, 28, 16, "#C9653A", r: 8); dot(69, 62, 3.6, "#FFD873")
        coin(20, 82, 9); coin(34, 87, 7)
    }

    private func friends() {
        dot(50, 52, 44, "#FFE3CF")
        shape("#5A97F2") { $0.addRoundedRect(in: CGRect(x: 14, y: 56, width: 32, height: 36), cornerSize: CGSize(width: 15, height: 15)) }
        shape("#6BBF59") { $0.addRoundedRect(in: CGRect(x: 54, y: 56, width: 32, height: 36), cornerSize: CGSize(width: 15, height: 15)) }
        dot(30, 40, 13, "#4A2F22"); dot(30, 43, 11, "#F2C09A")
        dot(70, 40, 13.5, "#2C2C2A"); rect(56.5, 40, 27, 16, "#2C2C2A", r: 5); dot(70, 43, 11, "#C98B5B")
        for x in [26.0, 34, 66, 74] { dot(x, 43, 1.4, "#2C2C2A") }
        for x in [30.0, 70] {
            var smile = Path()
            smile.addArc(center: CGPoint(x: x, y: 46), radius: 3.5, startAngle: .degrees(20), endAngle: .degrees(160), clockwise: false)
            context.stroke(smile, with: color("#2C2C2A"), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
        }
        coin(50, 70, 11)
    }

    private func calendar() {
        dot(50, 52, 44, "#FFE3CF")
        rect(20, 24, 60, 58, "#FFFFFF", r: 8)
        rect(20, 24, 60, 17, "#FF8F4F", r: 8); rect(20, 33, 60, 8, "#FF8F4F")
        for x in [34.0, 66.0] { rect(x - 2, 18, 4, 12, "#2C2C2A", r: 2) }
        for row in 0..<3 {
            for column in 0..<4 {
                rect(27 + CGFloat(column) * 12.5, 47 + CGFloat(row) * 11, 8, 7, "#EBE7DD", r: 2)
            }
        }
        rect(52, 58, 8, 7, "#FF8F4F", r: 2)
        coin(76, 76, 13)
    }

    private func cloud() {
        dot(50, 52, 44, "#FFE3CF")
        dot(36, 52, 15, "#FFFFFF"); dot(54, 44, 19, "#FFFFFF"); dot(70, 54, 13, "#FFFFFF")
        rect(24, 50, 58, 17, "#FFFFFF", r: 8.5)
        line([(44, 44), (58, 58)], "#E2513D", width: 5); line([(58, 44), (44, 58)], "#E2513D", width: 5)
        for x in [36.0, 50, 64] { line([(x, 74), (x - 3, 81)], "#5A97F2", width: 3.5) }
    }
}

/// Estado vacío o de error con una ilustración grande.
struct IllustratedMessage<Actions: View>: View {
    let kind: Illustration.Kind
    let title: Text
    let message: Text
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(spacing: 10) {
            Illustration(kind: kind)
                .frame(width: 150, height: 150)
                .padding(.bottom, 6)
            title
                .font(.title3.weight(.semibold))
            message
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
            actions
                .padding(.top, 8)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .padding(.horizontal, 12)
    }
}

extension IllustratedMessage where Actions == EmptyView {
    init(kind: Illustration.Kind, title: Text, message: Text) {
        self.init(kind: kind, title: title, message: message) { EmptyView() }
    }
}

#Preview {
    LazyVGrid(columns: Array(repeating: GridItem(), count: 3)) {
        ForEach(Illustration.Kind.allCases, id: \.self) { Illustration(kind: $0) }
    }
    .padding()
}
