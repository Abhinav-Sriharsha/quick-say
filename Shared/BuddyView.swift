import SwiftUI

extension Color {
    static let qsAccent = Color(red: 1.0, green: 0.757, blue: 0.271)
    static let qsInk = Color(red: 0.102, green: 0.075, blue: 0)
    static let qsMuted = Color(red: 0.639, green: 0.663, blue: 0.714)
    static let qsTrack = Color(red: 0.165, green: 0.18, blue: 0.22)
}

/// One still picture of the chosen buddy. Every buddy is drawn in a 24 x 19 box.
struct BuddyView: View {
    var buddy: Buddy
    var mood: Mood
    var width: CGFloat

    private var height: CGFloat { width * 19 / 24 }

    var body: some View {
        Group {
            if buddy == .eyes {
                EyesShape(mood: mood)
                    .fill(Color.white)
                    .frame(width: width, height: width * 0.6)
            } else {
                Image(Self.imageName(buddy, mood))
                    .resizable()
                    .interpolation(.none)
            }
        }
        .frame(width: width, height: height)
        .accessibilityHidden(true)
    }

    static func imageName(_ buddy: Buddy, _ mood: Mood) -> String {
        let frame: String
        switch mood {
        case .resting, .thinking: frame = "rest"
        case .listening: frame = "listen"
        case .happy, .wink: frame = "happy"
        case .worried, .shocked: frame = "worry"
        case .sleeping: frame = "sleep"
        }
        return "\(buddy.rawValue)_\(frame)"
    }
}

/// The closed-eye frame, used for blinking.
struct BuddyBlinkFrame: View {
    var buddy: Buddy
    var width: CGFloat

    var body: some View {
        Group {
            if buddy == .eyes {
                ZStack {
                    Color.black
                    EyesShape(mood: .resting, closed: true)
                        .fill(Color.white)
                        .frame(width: width, height: width * 0.6)
                }
            } else {
                Image("\(buddy.rawValue)_blink")
                    .resizable()
                    .interpolation(.none)
            }
        }
        .frame(width: width, height: width * 19 / 24)
        .accessibilityHidden(true)
    }
}

/// The "just the eyes" buddy, drawn in a 40 x 24 space.
struct EyesShape: Shape {
    var mood: Mood
    var closed = false

    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width / 40, rect.height / 24)
        let dx = rect.midX - 20 * scale
        let dy = rect.midY - 12 * scale
        let move = CGAffineTransform(translationX: dx, y: dy).scaledBy(x: scale, y: scale)
        return drawing.applying(move)
    }

    private var drawing: Path {
        if closed {
            return join(eye(12, 12, 12, 3, 1.5), eye(28, 12, 12, 3, 1.5))
        }
        switch mood {
        case .resting:
            return join(eye(12, 12, 11, 14, 5), eye(28, 12, 11, 14, 5))
        case .listening:
            return join(eye(11.5, 12, 13, 19, 6.5), eye(28.5, 12, 13, 19, 6.5))
        case .thinking:
            return join(eye(15, 9, 11, 13, 5), eye(31, 10, 11, 8, 4))
        case .happy:
            return join(smile(11), smile(29))
        case .wink:
            return join(eye(12, 12, 11, 14, 5), smile(28))
        case .worried:
            let left = eye(12, 12.5, 12, 15, 5.5).subtracting(lid(outer: 4, inner: 19))
            let right = eye(28, 12.5, 12, 15, 5.5).subtracting(lid(outer: 36, inner: 21))
            return join(left, right)
        case .shocked:
            return join(join(eye(11, 12, 5.6, 5.6, 2.8), eye(29, 12, 5.6, 5.6, 2.8)), join(ring(11), ring(29)))
        case .sleeping:
            return join(eye(12, 16, 12, 4, 2), eye(28, 16, 12, 4, 2))
        }
    }

    private func join(_ a: Path, _ b: Path) -> Path {
        var all = a
        all.addPath(b)
        return all
    }

    private func eye(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> Path {
        Path(roundedRect: CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h), cornerRadius: r)
    }

    private func smile(_ x: CGFloat) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: x - 5.5, y: 15))
        p.addQuadCurve(to: CGPoint(x: x + 5.5, y: 15), control: CGPoint(x: x, y: 6))
        return p.strokedPath(StrokeStyle(lineWidth: 3.8, lineCap: .round))
    }

    private func ring(_ x: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: x - 7, y: 5, width: 14, height: 14))
            .strokedPath(StrokeStyle(lineWidth: 2))
    }

    private func lid(outer: CGFloat, inner: CGFloat) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: outer, y: 3))
        p.addLine(to: CGPoint(x: inner, y: 3))
        p.addLine(to: CGPoint(x: inner, y: 5.5))
        p.addLine(to: CGPoint(x: outer, y: 13))
        p.closeSubpath()
        return p
    }
}
