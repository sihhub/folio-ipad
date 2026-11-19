import FolioCore
import SwiftUI

/// 장면의 구도 상태에서만 아래에 떠 있는 막대(명세 「화면 구성」): 모션 · 렌즈 · 빠른 구도 · 가이드 · 「이 구도로 그리기」.
/// 카메라는 캔버스 위 손동작으로 움직이므로 여기에는 출발점(빠른 구도)과 렌즈·가이드만 둔다.
struct FramingBar: View {
  @Bindable var model: EditorModel

  static let directionPresets: [(label: String, degrees: Double)] = [
    ("정면", 0), ("3/4", 45), ("옆", 90), ("뒤", 180),
  ]

  private var settings: SceneSettings { model.sceneSettings }

  var body: some View {
    // 넓으면 제목까지, 좁으면(11인치 세로) 아이콘과 값만, 그래도 좁으면 아이콘만.
    ViewThatFits(in: .horizontal) {
      bar(.full)
      bar(.compact)
      bar(.iconOnly)
    }
    .padding(.horizontal, EditorLayout.edge)
  }

  private enum Density { case full, compact, iconOnly }

  private func bar(_ density: Density) -> some View {
    HStack(spacing: density == .full ? 10 : 6) {
      motionMenu(density)
      lensMenu(density)
      quickMenu(density)
      guideMenu(density)
      cameraValues(stacked: density != .full)
      Button {
        model.startDrawingScene()
      } label: {
        if density == .iconOnly {
          Label("이 구도로 그리기", systemImage: "pencil.tip").labelStyle(.iconOnly)
        } else {
          Label("이 구도로 그리기", systemImage: "pencil.tip")
        }
      }
      .buttonStyle(PillButtonStyle(prominent: true))
      .fixedSize()
    }
    .padding(.horizontal, 10)
    .frame(height: EditorLayout.barHeight)
    .floatingPanel(cornerRadius: EditorLayout.barHeight / 2)
    .fixedSize()
  }

  private func chip(_ title: String, _ value: String?, _ icon: String, _ density: Density)
    -> some View
  {
    ChipLabel(
      title: title, value: density == .iconOnly ? nil : value, systemImage: icon,
      compact: density != .full)
  }

  /// 포즈 라이브러리와 같은 네 분류(명세 6단계). 포즈를 바꿔도 카메라(구도)는 그대로 둔다 — 시작 카메라는 포즈 카드에서만 쓴다.
  private func motionMenu(_ density: Density) -> some View {
    Menu {
      ForEach(MotionCategory.allCases) { category in
        Menu {
          ForEach(category.motions, id: \.self) { motion in
            Button {
              model.setSceneMotion(motion)
            } label: {
              checkLabel(motion.label, motion == settings.motion)
            }
          }
        } label: {
          checkLabel(category.label, category == settings.motion.category)
        }
      }
    } label: {
      chip("모션", settings.motion.label, "figure.walk", density)
    }
  }

  private func lensMenu(_ density: Density) -> some View {
    let lens = model.sceneCamera?.lens ?? .standard
    return Menu {
      ForEach(Lens.allCases, id: \.self) { option in
        Button {
          model.setSceneLens(option)
        } label: {
          checkLabel("\(option.label)", option == lens)
        }
      }
    } label: {
      chip("렌즈", lens.label, "camera.aperture", density)
    }
  }

  /// 샷·앵글·방향은 카메라를 그 구도로 한 번에 옮기는 출발점이다. 같은 값을 다시 골라도 부른다 — 빠른 구도로 되돌리려고.
  private func quickMenu(_ density: Density) -> some View {
    Menu {
      Section("샷") {
        ForEach(ShotSize.allCases, id: \.self) { shot in
          Button {
            model.applyQuickFraming(shot: shot)
          } label: {
            checkLabel(shot.label, shot == settings.shot)
          }
        }
      }
      Section("앵글") {
        ForEach(CameraAngle.allCases, id: \.self) { angle in
          Button {
            model.applyQuickFraming(angle: angle)
          } label: {
            checkLabel(angle.label, angle == settings.angle)
          }
        }
      }
      Section("방향") {
        ForEach(Self.directionPresets, id: \.degrees) { preset in
          Button {
            model.applyQuickFraming(direction: preset.degrees)
          } label: {
            checkLabel("\(preset.label) \(Int(preset.degrees))°", matches(preset.degrees))
          }
        }
      }
    } label: {
      chip("빠른 구도", "\(settings.shot.label) · \(directionLabel)", "rectangle.dashed", density)
    }
  }

  private func guideMenu(_ density: Density) -> some View {
    Menu {
      Picker("구도선", selection: setting(\.composition)) {
        ForEach(CompositionGrid.allCases, id: \.self) { Text($0.label).tag($0) }
      }
      Toggle("바닥 원근선", isOn: setting(\.showsFloor))
    } label: {
      chip("가이드", settings.composition.label, "squareshape.split.3x3", density)
    }
  }

  @ViewBuilder private func cameraValues(stacked: Bool) -> some View {
    if let camera = model.sceneCamera {
      let direction = "방향 \(degrees(camera.direction))"
      // 기울기는 손으로 돌렸을 때만 적는다 — 늘 0이면 자리만 차지한다.
      let pitch =
        "높이각 \(degrees(camera.pitch))"
        + (abs(camera.roll) >= 0.5 ? " · 기울기 \(degrees(camera.roll))" : "")
      Group {
        if stacked {
          VStack(alignment: .leading, spacing: 0) {
            Text(direction)
            Text(pitch)
          }
        } else {
          Text("\(direction) · \(pitch)")
        }
      }
      .font(.caption2.monospacedDigit())
      .foregroundStyle(.secondary)
      .fixedSize()
      .accessibilityElement(children: .combine)
      .accessibilityLabel("카메라 \(direction), \(pitch)")
    }
  }

  private var directionLabel: String {
    let current = model.sceneCamera?.direction ?? settings.direction
    return Self.directionPresets.first { matches($0.degrees) }?.label ?? degrees(current)
  }

  private func matches(_ preset: Double) -> Bool {
    guard let direction = model.sceneCamera?.direction else { return false }
    let d = abs(normalizedDegrees(direction - preset + 180) - 180)
    return d < 0.5
  }

  private func degrees(_ value: Double) -> String { "\(Int(value.rounded()))°" }

  private func setting<T>(_ key: WritableKeyPath<SceneSettings, T>) -> Binding<T> {
    Binding(
      get: { model.sceneSettings[keyPath: key] },
      set: { value in model.updateSceneSettings { $0[keyPath: key] = value } })
  }
}
