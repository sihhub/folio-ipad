import FolioCore
import Observation
import SwiftUI
import UIKit

/// 포즈 라이브러리(명세 6단계): 앱에 들어 있는 포즈 40개를 분류별 엇갈린 카드로 보인다. 카드 그림은 우리 마네킹(보통 체형
/// 7등신)을 대표 앵글로 그린 가이드다. 카드를 누르면 6가지 앵글을 넘겨 보고, 캐릭터를 골라 그 자세로 스토리 스케치를 시작한다.
struct PoseLibraryView: View {
  let app: AppModel
  @State private var selected: PoseSelection?

  var body: some View {
    GeometryReader { geo in
      ScrollView {
        // 카드가 설정화·장면 카드보다 작아도 몸이 읽히는 폭: 11인치 세로에서 네 줄, 13인치 가로에서 여섯 줄.
        let columns = max(2, Int((geo.size.width - 48 + 16) / 186))
        VStack(alignment: .leading, spacing: 28) {
          ForEach(MotionCategory.allCases) { category in
            VStack(alignment: .leading, spacing: 12) {
              HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(category.label).font(.title3.weight(.bold)).foregroundStyle(Theme.text)
                Text("\(category.motions.count)").font(.subheadline)
                  .foregroundStyle(Theme.tertiaryText)
              }
              MasonryLayout(columns: columns, spacing: 16) {
                ForEach(category.motions, id: \.self) { motion in
                  card(motion)
                }
              }
            }
          }
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 40)
      }
      .scrollIndicators(.hidden)
    }
    .sheet(item: $selected) { selection in
      PoseDetailSheet(app: app, motion: selection.motion)
    }
  }

  private func card(_ motion: Motion) -> some View {
    let key = PoseImageKey(motion: motion, angle: motion.representativeAngle, card: true)
    let image = app.poseImages.images[key]
    return VStack(alignment: .leading, spacing: 7) {
      // 그림이 오기 전에는 서 있는 몸 비율의 빈 카드를 둔다.
      Color.clear
        .aspectRatio(image.map { $0.size.width / max($0.size.height, 1) } ?? 0.6, contentMode: .fit)
        .overlay {
          if let image {
            Image(uiImage: image).resizable().scaledToFill()
          } else {
            Theme.surface
          }
        }
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
      HStack(alignment: .firstTextBaseline, spacing: 6) {
        Text(motion.label).font(.footnote).foregroundStyle(Theme.secondaryText).lineLimit(1)
        Text(motion.representativeAngle.label).font(.caption2).foregroundStyle(Theme.tertiaryText)
          .lineLimit(1)
      }
    }
    .contentShape(Rectangle())
    .onTapGesture { selected = PoseSelection(motion: motion) }
    .task { await app.poseImages.load(key) }
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isButton)
    .accessibilityAction { selected = PoseSelection(motion: motion) }
  }
}

/// 참고 탭 위쪽의 작은 전환: 담은 참고 그림 · 앱에 들어 있는 포즈.
struct ReferenceShelfPicker: View {
  @Binding var showsPoses: Bool

  var body: some View {
    Picker("참고", selection: $showsPoses) {
      Text("참고 그림").tag(false)
      Text("포즈").tag(true)
    }
    .pickerStyle(.segmented)
    .fixedSize()
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, 24)
    .padding(.bottom, 4)
  }
}

struct PoseSelection: Identifiable {
  let motion: Motion
  var id: String { motion.rawValue }
}

/// 포즈 하나: 6가지 앵글을 넘겨 보고, 캐릭터와 화면 비율을 골라 「이 자세로 시작하기」.
struct PoseDetailSheet: View {
  let app: AppModel
  let motion: Motion
  @State private var angle: PoseAngle
  @State private var characterID: String?
  @State private var aspect: FrameAspect = .wide
  @State private var working = false
  @State private var error: String?
  @Environment(\.dismiss) private var dismiss

  init(app: AppModel, motion: Motion) {
    self.app = app
    self.motion = motion
    _angle = State(initialValue: motion.representativeAngle)
  }

  private var characters: [SketchCard] { app.contents.characters }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        header
        pager
        angleChips
        startSection
        if let error {
          Text(error).font(.callout).foregroundStyle(Theme.danger)
        }
        HStack {
          Spacer()
          Button("닫기") { dismiss() }
            .buttonStyle(PillButtonStyle())
          Button("이 자세로 시작하기", systemImage: "figure.stand") { start() }
            .buttonStyle(PillButtonStyle(prominent: true))
            .disabled(characterID == nil || working)
        }
      }
      .padding(28)
    }
    .scrollBounceBehavior(.basedOnSize)
    .frame(width: 620)
    .background(Theme.surface)
    .presentationBackground(Theme.surface)
    .onAppear {
      if characterID == nil { characterID = characters.compactMap(characterIDOf).first }
    }
  }

  private var header: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        Text(motion.label).font(.title2.weight(.bold)).foregroundStyle(Theme.text)
        Text(motion.category.label).font(.subheadline).foregroundStyle(Theme.tertiaryText)
      }
      Text("행동선 \(motion.lineOfAction) · 무게 \(motion.weight)")
        .font(.subheadline).foregroundStyle(Theme.secondaryText)
    }
  }

  private var pager: some View {
    TabView(selection: $angle) {
      ForEach(PoseAngle.allCases) { option in
        let key = PoseImageKey(motion: motion, angle: option, card: false)
        Group {
          if let image = app.poseImages.images[key] {
            Image(uiImage: image).resizable().scaledToFit()
          } else {
            ZStack {
              Color.white
              ProgressView().tint(.gray)
            }
          }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .task { await app.poseImages.load(key) }
        .tag(option)
        .accessibilityLabel("\(motion.label), \(option.label)")
      }
    }
    .tabViewStyle(.page(indexDisplayMode: .never))
    .aspectRatio(1, contentMode: .fit)
  }

  private var angleChips: some View {
    HStack(spacing: 6) {
      ForEach(PoseAngle.allCases) { option in
        let selected = option == angle
        Button {
          withAnimation(.easeOut(duration: 0.2)) { angle = option }
        } label: {
          Text(option.label)
            .font(.caption.weight(selected ? .semibold : .regular))
            .foregroundStyle(selected ? Color.black : Theme.secondaryText)
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(Capsule().fill(selected ? Color.white : Theme.raised))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
      }
    }
  }

  private var startSection: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("시작 카메라 · \(cameraLine)").font(.caption).foregroundStyle(Theme.tertiaryText)
      Text("캐릭터").font(.subheadline).foregroundStyle(Theme.secondaryText)
      if characters.isEmpty {
        Text("이 책에 캐릭터가 없습니다. 먼저 캐릭터 스케치를 만드세요.")
          .font(.callout).foregroundStyle(Theme.secondaryText)
      } else {
        ScrollView(.horizontal) {
          HStack(spacing: 12) {
            ForEach(characters) { card in
              characterButton(card)
            }
          }
          .padding(2)
        }
        .scrollIndicators(.hidden)
        HStack(spacing: 10) {
          Text("화면 비율").font(.subheadline).foregroundStyle(Theme.secondaryText)
          Picker("화면 비율", selection: $aspect) {
            ForEach(FrameAspect.allCases, id: \.self) { Text($0.label).tag($0) }
          }
          .pickerStyle(.segmented)
        }
        Text("고른 캐릭터의 비율·체형·과장으로 마네킹이 서고, 그 캐릭터의 스토리 스케치로 저장됩니다.")
          .font(.caption).foregroundStyle(Theme.tertiaryText)
      }
    }
  }

  private var cameraLine: String {
    let start = motion.startCamera
    let pitch = start.pitch == 0 ? "눈높이" : "높이각 \(start.pitch > 0 ? "+" : "")\(Int(start.pitch))°"
    var parts = [start.use.label, start.shot.label, pitch, start.lens.label]
    if start.roll != 0 { parts.append("더치 \(Int(start.roll))°") }
    if start.distanceScale > 1 { parts.append("멀리") }
    return parts.joined(separator: " · ")
  }

  private func characterButton(_ card: SketchCard) -> some View {
    let id = characterIDOf(card)
    let selected = id != nil && id == characterID
    return Button {
      characterID = id
    } label: {
      VStack(spacing: 6) {
        Color.clear
          .frame(width: 64, height: 80)
          .overlay {
            if let image = app.thumbnail(card.ref) {
              Image(uiImage: image).resizable().scaledToFill()
            } else {
              Theme.raised
            }
          }
          .clipShape(RoundedRectangle(cornerRadius: 4))
          .overlay(
            RoundedRectangle(cornerRadius: 4).strokeBorder(Color.white, lineWidth: selected ? 2 : 0)
          )
        Text(card.name).font(.caption).lineLimit(1)
          .foregroundStyle(selected ? Theme.text : Theme.secondaryText)
          .frame(width: 72)
      }
    }
    .buttonStyle(.plain)
    .accessibilityLabel("캐릭터 \(card.name)")
    .accessibilityAddTraits(selected ? .isSelected : [])
  }

  private func characterIDOf(_ card: SketchCard) -> String? {
    if case .character(let id) = card.ref { return id }
    return nil
  }

  private func start() {
    guard let characterID, !working else { return }
    working = true
    let (motion, aspect) = (motion, aspect)
    Task {
      let failure = await app.createStory(
        named: motion.label, aspect: aspect, characterID: characterID, startingPose: motion)
      working = false
      if let failure {
        error = failure
      } else {
        dismiss()
      }
    }
  }
}

/// 포즈 그림 하나: 카드(대표 앵글, 몸 둘레로 잘라 높이가 다른 카드)이거나 넘겨 보는 큰 그림.
nonisolated struct PoseImageKey: Hashable, Sendable {
  let motion: Motion
  let angle: PoseAngle
  let card: Bool

  var fileName: String { "\(motion.rawValue)-\(angle.rawValue)\(card ? "-card" : "").png" }
}

/// 포즈 그림을 만들어 둔다. 한 번 그린 것은 기기 안 캐시 폴더에도 두어 다음에 앱을 열 때 바로 보인다.
@Observable
final class PoseImages {
  private(set) var images: [PoseImageKey: UIImage] = [:]
  @ObservationIgnored private var loading: Set<PoseImageKey> = []

  func load(_ key: PoseImageKey) async {
    guard images[key] == nil, !loading.contains(key) else { return }
    loading.insert(key)
    let image = await Task.detached(priority: .userInitiated) { PoseImageRenderer.image(key) }.value
    loading.remove(key)
    if let image { images[key] = image }
  }
}

nonisolated enum PoseImageRenderer {
  /// 카드는 긴 변을 이만큼으로 그린 정사각 프레임에서 몸 둘레를 잘라 낸다. 넘겨 보는 그림은 정사각 그대로다.
  static let cardSide = 900
  static let viewSide = 1400

  /// 실행 파일이 바뀌면(새로 설치하면) 포즈가 바뀌었을 수 있어 예전 그림을 버리고 다시 그린다.
  static let directory: URL? = {
    let fm = FileManager.default
    guard let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
    let root = caches.appending(path: "PoseLibrary")
    let built =
      (try? Bundle.main.executableURL?.resourceValues(forKeys: [.contentModificationDateKey]))?
      .contentModificationDate
    let dir = root.appending(path: "\(Int(built?.timeIntervalSince1970 ?? 0))")
    if !fm.fileExists(atPath: dir.path) {
      try? fm.removeItem(at: root)
      try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    return dir
  }()

  static func image(_ key: PoseImageKey) -> UIImage? {
    let url = directory?.appending(path: key.fileName)
    if let url, let data = try? Data(contentsOf: url), let image = UIImage(data: data) {
      return image.preparingForDisplay() ?? image
    }
    guard let data = render(key) else { return nil }
    if let url { try? data.write(to: url, options: .atomic) }
    return UIImage(data: data).map { $0.preparingForDisplay() ?? $0 }
  }

  /// 종이 위에 가이드(구도선은 빼고 지평선·바닥과 마네킹)를 그린 PNG.
  static func render(_ key: PoseImageKey) -> Data? {
    let settings = SceneSettings.library(key.motion, angle: key.angle, aspect: .square)
    var guide = sceneGuide(settings, proportions: .library)
    guide.strokes.removeAll { $0.kind == .composition }
    let side = key.card ? cardSide : viewSide
    let scale = Double(side) / guide.canvasSize.width
    let image = SceneGuideImage.render(guide, scale: scale)
    guard image.width > 0 else { return nil }
    var crop: CGRect?
    var size = (width: image.width, height: image.height)
    if key.card {
      let body = guide.strokes.filter { ![.horizon, .floor].contains($0.kind) }.flatMap(\.points)
      guard let first = body.first else { return nil }
      var box = CGRect(origin: first, size: .zero)
      for p in body { box = box.union(CGRect(origin: p, size: .zero)) }
      let pad = 0.06 * guide.canvasSize.width
      let rect = CGRect(
        x: box.minX * scale - pad * scale, y: box.minY * scale - pad * scale,
        width: (box.width + 2 * pad) * scale, height: (box.height + 2 * pad) * scale
      ).intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height)).integral
      crop = rect
      size = (Int(rect.width), Int(rect.height))
    }
    let rgba = Thumbnail.compose(
      image.rgba, width: image.width, height: image.height, crop: crop, into: size)
    return PNG.encode(rgba: rgba, width: size.width, height: size.height)
  }
}
