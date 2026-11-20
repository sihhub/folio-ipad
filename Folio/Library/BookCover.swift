import FolioCore
import SwiftUI

/// 오래된 책 표지(명세 「서재와 책」). 가죽·종이 질감, 빛바랜 금박 제목, 닳은 모서리를 이미지 에셋 없이 코드로 그린다.
/// 같은 책은 늘 같은 얼룩·닳음으로 보이게 책 id로 무늬를 고정한다.
struct BookCover: View {
  let title: String
  let cover: CoverColor
  let seed: UInt64
  /// 뒤에 깔리는 책장 묶음(두께)을 그릴지. 열리는 동작에서는 표지만 따로 돌린다.
  var showsPages = true

  /// 가로 ÷ 세로.
  static let aspect: CGFloat = 0.68

  init(title: String, cover: CoverColor, id: String, showsPages: Bool = true) {
    self.title = title
    self.cover = cover
    self.seed = CoverPalette.seed(id)
    self.showsPages = showsPages
  }

  var body: some View {
    GeometryReader { geo in
      let size = geo.size
      let inset = showsPages ? max(3, size.width * 0.028) : 0
      ZStack(alignment: .topLeading) {
        if showsPages {
          PageBlock()
            .frame(width: size.width - inset, height: size.height - inset)
            .offset(x: inset, y: inset)
        }
        CoverFace(title: title, cover: cover, seed: seed)
          .frame(width: size.width - inset, height: size.height - inset)
      }
      .compositingGroup()
      .shadow(color: .black.opacity(0.55), radius: size.width * 0.05, x: 0, y: size.width * 0.03)
    }
    .aspectRatio(Self.aspect, contentMode: .fit)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("책 「\(title)」, \(cover.label) 표지")
  }
}

/// 표지 색과 금박 색.
enum CoverPalette {
  typealias RGB = (r: Double, g: Double, b: Double)

  static func leather(_ cover: CoverColor) -> RGB {
    let rgb: [Double] =
      switch cover {
      case .rust: [0.55, 0.25, 0.13]
      case .olive: [0.34, 0.34, 0.18]
      case .cream: [0.82, 0.76, 0.62]
      case .navy: [0.14, 0.19, 0.3]
      case .ink: [0.14, 0.13, 0.13]
      }
    return (rgb[0], rgb[1], rgb[2])
  }

  /// 제목·테두리 색(밝은 쪽, 어두운 쪽). 크림 표지에는 금박이 묻히므로 짙은 갈색 압인으로 둔다.
  static func gilt(_ cover: CoverColor) -> (light: RGB, dark: RGB) {
    let light: RGB = cover == .cream ? (0.44, 0.31, 0.17) : (0.88, 0.75, 0.47)
    let dark: RGB = cover == .cream ? (0.3, 0.2, 0.1) : (0.6, 0.46, 0.22)
    return (light, dark)
  }

  static func color(_ c: RGB, _ opacity: Double = 1) -> Color {
    Color(red: c.r, green: c.g, blue: c.b).opacity(opacity)
  }

  static func mix(_ a: RGB, _ b: RGB, _ t: Double) -> RGB {
    (a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t)
  }

  /// 실행할 때마다 바뀌는 `hashValue` 대신 고정된 해시(FNV-1a)를 쓴다 — 다시 열어도 같은 무늬로.
  static func seed(_ id: String) -> UInt64 {
    var hash: UInt64 = 0xcbf2_9ce4_8422_2325
    for byte in id.utf8 {
      hash ^= UInt64(byte)
      hash = hash &* 0x100_0000_01b3
    }
    return hash
  }
}

/// 책 id로 고정한 난수(SplitMix64).
struct SeededRandom: RandomNumberGenerator {
  private var state: UInt64

  init(_ seed: UInt64) { state = seed }

  mutating func next() -> UInt64 {
    state &+= 0x9e37_79b9_7f4a_7c15
    var z = state
    z = (z ^ (z >> 30)) &* 0xbf58_476d_1ce4_e5b9
    z = (z ^ (z >> 27)) &* 0x94d0_49bb_1331_11eb
    return z ^ (z >> 31)
  }

  mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }

  mutating func range(_ a: Double, _ b: Double) -> Double { a + (b - a) * unit() }
}

/// 질감에 쓰는 잡음 그림. 한 번 만들어 모든 표지가 나눠 쓴다.
enum CoverTexture {
  /// 가죽 결: 회색 잡음에 가는 주름을 섞는다.
  static let grain: Image = {
    let size = 160
    var rng = SeededRandom(7)
    var bytes = [UInt8](repeating: 0, count: size * size * 4)
    for y in 0..<size {
      for x in 0..<size {
        // 가로로 늘인 결 — 가죽 주름이 한 방향으로 흐르게.
        let wave = sin(Double(y) * 0.9 + sin(Double(x) * 0.07) * 3) * 18
        let v = UInt8(max(0, min(255, 128 + rng.range(-70, 70) + wave)))
        let i = (y * size + x) * 4
        (bytes[i], bytes[i + 1], bytes[i + 2], bytes[i + 3]) = (v, v, v, 255)
      }
    }
    return image(bytes, size)
  }()

  /// 금박이 벗겨진 자리: 투명한 바탕에 드문드문 불투명한 점.
  static let specks: Image = {
    let size = 128
    var rng = SeededRandom(11)
    var bytes = [UInt8](repeating: 0, count: size * size * 4)
    for i in 0..<(size * size) where rng.unit() < 0.09 {
      let a = UInt8(rng.range(120, 255))
      (bytes[i * 4], bytes[i * 4 + 1], bytes[i * 4 + 2], bytes[i * 4 + 3]) = (a, a, a, a)
    }
    return image(bytes, size)
  }()

  private static func image(_ bytes: [UInt8], _ size: Int) -> Image {
    let provider = CGDataProvider(data: Data(bytes) as CFData)!
    let cg = CGImage(
      width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size * 4,
      space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
      provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
    return Image(decorative: cg, scale: 2)
  }
}

/// 표지 앞면.
struct CoverFace: View {
  let title: String
  let cover: CoverColor
  let seed: UInt64

  var body: some View {
    Canvas { ctx, size in
      draw(&ctx, size)
    }
  }

  private func draw(_ ctx: inout GraphicsContext, _ size: CGSize) {
    let (w, h) = (size.width, size.height)
    var rng = SeededRandom(seed)
    let leather = CoverPalette.leather(cover)
    let gilt = CoverPalette.gilt(cover)
    let dark: CoverPalette.RGB = (0.05, 0.04, 0.03)
    let light: CoverPalette.RGB = (0.98, 0.94, 0.86)
    let body = Path(
      roundedRect: CGRect(origin: .zero, size: size),
      cornerSize: CGSize(width: w * 0.03, height: w * 0.03))
    ctx.clip(to: body)

    // 바탕: 빛이 위 왼쪽에서 오는 가죽.
    ctx.fill(
      body,
      with: .linearGradient(
        Gradient(colors: [
          CoverPalette.color(CoverPalette.mix(leather, light, 0.1)),
          CoverPalette.color(leather),
          CoverPalette.color(CoverPalette.mix(leather, dark, 0.28)),
        ]), startPoint: .zero, endPoint: CGPoint(x: w, y: h)))

    // 얼룩: 오래 만진 가죽의 어둡고 밝은 자리.
    for i in 0..<14 {
      let c = CGPoint(x: rng.range(-0.1, 1.1) * w, y: rng.range(-0.1, 1.1) * h)
      let r = rng.range(0.18, 0.5) * w
      let tone = i.isMultiple(of: 3) ? light : dark
      let alpha = rng.range(0.05, i.isMultiple(of: 3) ? 0.09 : 0.16)
      ctx.fill(
        Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
        with: .radialGradient(
          Gradient(colors: [CoverPalette.color(tone, alpha), CoverPalette.color(tone, 0)]),
          center: c, startRadius: 0, endRadius: r))
    }

    // 가죽 결.
    var grain = ctx
    grain.blendMode = .overlay
    grain.opacity = cover == .cream ? 0.22 : 0.32
    grain.fill(body, with: .tiledImage(CoverTexture.grain, scale: max(0.6, w / 260)))

    // 표지와 책등 사이의 접히는 홈.
    let hinge = w * 0.085
    ctx.stroke(
      Path { p in
        p.move(to: CGPoint(x: hinge, y: 0))
        p.addLine(to: CGPoint(x: hinge, y: h))
      }, with: .color(CoverPalette.color(dark, 0.45)), lineWidth: max(1, w * 0.008))
    ctx.stroke(
      Path { p in
        p.move(to: CGPoint(x: hinge + w * 0.008, y: 0))
        p.addLine(to: CGPoint(x: hinge + w * 0.008, y: h))
      }, with: .color(CoverPalette.color(light, 0.12)), lineWidth: max(0.5, w * 0.004))

    // 빛바랜 금박: 테두리 두 줄, 모서리 장식, 제목, 제목 아래 장식선. 한 겹에 그린 뒤 벗겨진 점을 지운다.
    let giltShading = GraphicsContext.Shading.linearGradient(
      Gradient(colors: [
        CoverPalette.color(gilt.light), CoverPalette.color(gilt.dark),
        CoverPalette.color(gilt.light),
      ]), startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: w, y: h))
    let frame = CGRect(
      x: hinge + w * 0.07, y: h * 0.055, width: w - hinge - w * 0.13, height: h * 0.89)
    let titleRect = CGRect(
      x: frame.minX + w * 0.06, y: frame.minY + h * 0.17, width: frame.width - w * 0.12,
      height: h * 0.34)
    // 한 줄에 들어가면 가운데에 한 줄로, 넘치면 조금 줄여 보고, 그래도 넘치면 여러 줄로 감싼다.
    func resolveTitle(_ size: CGFloat) -> GraphicsContext.ResolvedText {
      var text = ctx.resolve(
        Text(title)
          .font(.system(size: size, weight: .semibold, design: .serif))
          .tracking(size * 0.06))
      text.shading = giltShading
      return text
    }
    let unbounded = CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
    var fontSize = w * 0.095
    var titleText = resolveTitle(fontSize)
    let oneLine = titleText.measure(in: unbounded).width
    if oneLine > titleRect.width {
      fontSize *= max(0.62, titleRect.width / oneLine)
      titleText = resolveTitle(fontSize)
    }
    let measured = titleText.measure(in: titleRect.size)
    let titleWidth = min(measured.width, titleRect.width)
    let titleBox = CGRect(
      x: titleRect.midX - titleWidth / 2,
      y: titleRect.minY + (titleRect.height - measured.height) / 2,
      width: titleWidth, height: measured.height)
    let ornamentY = titleBox.maxY + h * 0.05

    ctx.drawLayer { layer in
      // 눌러 찍은 자국: 금박 아래 어두운 그림자를 조금 비켜 깐다.
      var shadow = layer
      shadow.translateBy(x: 0, y: max(0.6, w * 0.004))
      shadow.opacity = 0.55
      var shadowText = titleText
      shadowText.shading = .color(CoverPalette.color(dark))
      shadow.draw(shadowText, in: titleBox)

      let line = max(0.7, w * 0.006)
      layer.stroke(Path(frame), with: giltShading, lineWidth: line * 1.4)
      layer.stroke(
        Path(frame.insetBy(dx: w * 0.022, dy: w * 0.022)), with: giltShading, lineWidth: line * 0.7)
      for corner in [
        CGPoint(x: frame.minX, y: frame.minY), CGPoint(x: frame.maxX, y: frame.minY),
        CGPoint(x: frame.minX, y: frame.maxY), CGPoint(x: frame.maxX, y: frame.maxY),
      ] {
        layer.fill(diamond(at: corner, radius: w * 0.026), with: giltShading)
      }
      layer.draw(titleText, in: titleBox)
      let mid = frame.midX
      layer.stroke(
        Path { p in
          p.move(to: CGPoint(x: mid - w * 0.16, y: ornamentY))
          p.addLine(to: CGPoint(x: mid - w * 0.035, y: ornamentY))
          p.move(to: CGPoint(x: mid + w * 0.035, y: ornamentY))
          p.addLine(to: CGPoint(x: mid + w * 0.16, y: ornamentY))
        }, with: giltShading, lineWidth: line)
      layer.fill(diamond(at: CGPoint(x: mid, y: ornamentY), radius: w * 0.022), with: giltShading)

      // 닳아 벗겨진 금박.
      var wear = layer
      wear.blendMode = .destinationOut
      wear.opacity = 0.85
      wear.fill(
        Path(CGRect(origin: .zero, size: size)),
        with: .tiledImage(CoverTexture.specks, scale: max(0.5, w / 300)))
    }
    // 금박을 바래게: 가죽 결이 금박 위로도 비친다.
    var tarnish = ctx
    tarnish.blendMode = .multiply
    tarnish.opacity = 0.18
    tarnish.fill(body, with: .tiledImage(CoverTexture.grain, scale: max(0.6, w / 260)))

    // 긁힌 자국 몇 줄.
    for _ in 0..<4 {
      let a = CGPoint(x: rng.range(0.15, 0.9) * w, y: rng.range(0.1, 0.95) * h)
      let length = rng.range(0.08, 0.22) * w
      let angle = rng.range(-0.6, 0.6)
      let bend = rng.range(-0.04, 0.04) * w
      ctx.stroke(
        Path { p in
          p.move(to: a)
          p.addQuadCurve(
            to: CGPoint(x: a.x + cos(angle) * length, y: a.y + sin(angle) * length),
            control: CGPoint(
              x: a.x + cos(angle) * length / 2 + bend, y: a.y + sin(angle) * length / 2 - bend))
        }, with: .color(CoverPalette.color(light, rng.range(0.08, 0.16))),
        lineWidth: max(0.5, w * 0.0035))
    }

    // 가장자리 닳음: 바깥 선을 따라 밝게 쓸린 자리.
    let edgeTone = CoverPalette.mix(leather, light, 0.45)
    var dashes: [CGFloat] = []
    for _ in 0..<10 { dashes += [rng.range(0.02, 0.12) * h, rng.range(0.03, 0.2) * h] }
    ctx.stroke(
      body,
      with: .color(CoverPalette.color(edgeTone, 0.5)),
      style: SwiftUI.StrokeStyle(lineWidth: max(1, w * 0.014), lineCap: .round, dash: dashes))
    // 안쪽 그늘 — 판이 조금 볼록해 보이게.
    ctx.stroke(
      Path(
        roundedRect: CGRect(origin: .zero, size: size).insetBy(dx: w * 0.012, dy: w * 0.012),
        cornerSize: CGSize(width: w * 0.03, height: w * 0.03)),
      with: .color(CoverPalette.color(dark, 0.22)), lineWidth: w * 0.03)

    // 닳은 모서리: 가죽이 벗겨져 판지가 드러난 자리.
    let board = CoverPalette.mix(CoverPalette.mix(leather, (0.62, 0.55, 0.45), 0.6), light, 0.1)
    let corners: [(CGPoint, Double)] = [
      (CGPoint(x: w, y: 0), .pi / 2), (CGPoint(x: w, y: h), .pi),
      (CGPoint(x: 0, y: h), 1.5 * .pi),
    ]
    for (corner, start) in corners {
      let r = rng.range(0.06, 0.11) * w
      var patch = Path()
      let steps = 9
      patch.move(to: corner)
      for k in 0...steps {
        let angle = start + Double(k) / Double(steps) * (.pi / 2)
        let rr = r * rng.range(0.55, 1.15)
        patch.addLine(to: CGPoint(x: corner.x + cos(angle) * rr, y: corner.y - sin(angle) * rr))
      }
      patch.closeSubpath()
      ctx.fill(patch, with: .color(CoverPalette.color(board, rng.range(0.7, 0.9))))
      ctx.stroke(
        patch, with: .color(CoverPalette.color(dark, 0.25)), lineWidth: max(0.5, w * 0.004))
    }
  }

  private func diamond(at c: CGPoint, radius r: CGFloat) -> Path {
    Path { p in
      p.move(to: CGPoint(x: c.x, y: c.y - r))
      p.addLine(to: CGPoint(x: c.x + r, y: c.y))
      p.addLine(to: CGPoint(x: c.x, y: c.y + r))
      p.addLine(to: CGPoint(x: c.x - r, y: c.y))
      p.closeSubpath()
    }
  }
}

/// 표지 뒤로 비치는 책장 묶음(책의 두께).
struct PageBlock: View {
  var body: some View {
    Canvas { ctx, size in
      let rect = CGRect(origin: .zero, size: size)
      let shape = Path(roundedRect: rect, cornerSize: CGSize(width: 3, height: 3))
      ctx.fill(
        shape,
        with: .linearGradient(
          Gradient(colors: [
            Color(red: 0.86, green: 0.81, blue: 0.69), Color(red: 0.72, green: 0.66, blue: 0.53),
          ]), startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)))
      // 오른쪽·아래로 드러난 종이 끝의 결.
      for i in 0..<7 {
        let t = CGFloat(i) / 7
        let x = size.width - 1.5 - t * min(8, size.width * 0.03)
        ctx.stroke(
          Path { p in
            p.move(to: CGPoint(x: x, y: 4))
            p.addLine(to: CGPoint(x: x, y: size.height - 2))
          }, with: .color(.black.opacity(0.12)), lineWidth: 0.5)
      }
    }
  }
}

/// 표지를 넘기면 보이는 첫 장: 종이에 먹으로 쓴 제목.
struct TitlePage: View {
  let title: String

  var body: some View {
    GeometryReader { geo in
      let w = geo.size.width
      ZStack {
        LinearGradient(
          colors: [
            Color(red: 0.93, green: 0.9, blue: 0.82), Color(red: 0.86, green: 0.82, blue: 0.72),
          ], startPoint: .topLeading, endPoint: .bottomTrailing)
        Rectangle().fill(ImagePaint(image: CoverTexture.grain, scale: max(0.3, w / 520)))
          .blendMode(.multiply).opacity(0.1)
        VStack(spacing: w * 0.05) {
          Text(title)
            .font(.system(size: w * 0.085, weight: .medium, design: .serif))
            .multilineTextAlignment(.center)
          Rectangle().frame(width: w * 0.18, height: max(0.5, w * 0.004))
          Text("캐릭터 · 미술 · 메카 · 소품 · 스토리")
            .font(.system(size: w * 0.04, design: .serif))
            .opacity(0.7)
        }
        .foregroundStyle(Color(red: 0.2, green: 0.16, blue: 0.12))
        .padding(w * 0.14)
        .offset(y: -geo.size.height * 0.08)
      }
      .clipShape(RoundedRectangle(cornerRadius: 3))
    }
  }
}

/// 표지 안쪽 면(넘어간 표지의 뒷면).
struct CoverInside: View {
  let cover: CoverColor

  var body: some View {
    let leather = CoverPalette.leather(cover)
    ZStack {
      // 면지: 가죽을 접어 붙인 테두리 안쪽에 종이.
      CoverPalette.color(CoverPalette.mix(leather, (0, 0, 0), 0.25))
      Color(red: 0.8, green: 0.75, blue: 0.64)
        .padding(7)
        .overlay(
          Rectangle().fill(ImagePaint(image: CoverTexture.grain, scale: 0.5)).blendMode(.multiply)
            .opacity(0.14).padding(7))
    }
    .clipShape(RoundedRectangle(cornerRadius: 4))
  }
}
