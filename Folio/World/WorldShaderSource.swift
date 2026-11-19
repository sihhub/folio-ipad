// 세계 보기 셰이더. 붓 엔진처럼 앱이 시작할 때 문자열로 컴파일한다 — 빌드에 Metal 툴체인이 필요 없게.
// 두 번 그린다: 덩어리·땅의 법선·깊이·덩어리 번호를 텍스처에 담고(G 버퍼), 화면 한 장에서 이웃 칸과 견줘 윤곽선을 뽑는다.
let worldShaderSource = """
  #include <metal_stdlib>
  using namespace metal;

  // FolioCore WorldRenderMesh와 배치가 같아야 한다(실수 8개).
  struct WorldVertex {
    packed_float3 position;
    float shape;
    packed_float3 normal;
    float pad;
  };

  // WorldRenderer.swift의 구조체와 배치가 같아야 한다.
  struct SceneUniforms {
    float4x4 clip;
    float4 eye;      // xyz 눈
    float4 forward;  // xyz 앞
    float4 grid;     // x 칸, y 격자가 사라지는 반지름
  };

  struct CompositeUniforms {
    float4 paper;    // rgb 종이
    float4 ink;      // rgb 선, a 진하기
    float4 horizon;  // 드로어블 px 직선 ax + by + c = 0 (a² + b² = 1), w > 0이면 긋는다
    float4 frame;    // 프레임 사각형 x0 y0 x1 y1 (드로어블 px)
    float4 fade;     // x 옅어지기 시작, y 가장 옅음(미터), z 선 굵기(px)
    float4 light;    // xyz 빛 방향
  };

  struct GOut {
    float4 position [[position]];
    float3 world;
    float3 normal;
    float depth;
    float shape;
  };

  struct GBuffer {
    float4 normalGrid [[color(0)]];
    float2 depthShape [[color(1)]];
  };

  vertex GOut worldVertex(uint vid [[vertex_id]], const device WorldVertex *vertices [[buffer(0)]],
                          constant SceneUniforms &u [[buffer(1)]]) {
    WorldVertex v = vertices[vid];
    float3 p = float3(v.position);
    GOut o;
    o.position = u.clip * float4(p, 1);
    o.world = p;
    o.normal = float3(v.normal);
    o.depth = dot(p - u.eye.xyz, u.forward.xyz);
    o.shape = v.shape;
    return o;
  }

  fragment GBuffer worldFragment(GOut in [[stage_in]]) {
    GBuffer g;
    g.normalGrid = float4(normalize(in.normal), 0);
    g.depthShape = float2(in.depth, in.shape);
    return g;
  }

  constant float2 groundCorners[4] = {float2(-1, -1), float2(1, -1), float2(-1, 1), float2(1, 1)};

  // 땅은 눈 둘레의 큰 판 하나. 깊이를 거꾸로 두어 멀리까지 정밀하다.
  vertex GOut groundVertex(uint vid [[vertex_id]], constant SceneUniforms &u [[buffer(1)]]) {
    float2 c = groundCorners[vid] * 20000.0;
    float3 p = float3(u.eye.x + c.x, 0, u.eye.z + c.y);
    GOut o;
    o.position = u.clip * float4(p, 1);
    o.world = p;
    o.normal = float3(0, 1, 0);
    o.depth = dot(p - u.eye.xyz, u.forward.xyz);
    o.shape = 0;
    return o;
  }

  // 바닥 격자: 칸이 화면에서 촘촘해지는 먼 곳은 지워 뭉개지지 않게 한다.
  fragment GBuffer groundFragment(GOut in [[stage_in]], constant SceneUniforms &u [[buffer(1)]]) {
    float2 q = in.world.xz / u.grid.x;
    float2 w = max(fwidth(q), float2(1e-5));
    float2 d = abs(fract(q - 0.5) - 0.5) / w;
    float line = 1.0 - min(min(d.x, d.y), 1.0);
    line *= 1.0 - smoothstep(0.12, 0.4, max(w.x, w.y));
    float r = length(in.world.xz - u.eye.xz) / u.grid.y;
    line *= max(0.0, 1.0 - r * r);
    GBuffer g;
    g.normalGrid = float4(0, 1, 0, line);
    g.depthShape = float2(in.depth, 0);
    return g;
  }

  struct QuadOut {
    float4 position [[position]];
  };

  vertex QuadOut fullscreenVertex(uint vid [[vertex_id]]) {
    float2 p = float2((vid << 1) & 2, vid & 2);
    QuadOut o;
    o.position = float4(p * 2.0 - 1.0, 0, 1);
    return o;
  }

  static float inverseDepth(float d) { return d > 0.0 ? 1.0 / d : 0.0; }

  // 가이드(FolioCore worldGuide)와 같은 로그 옅어지기.
  static float fadeAt(float d, float near, float far) {
    if (d <= near) return 1.0;
    return clamp(1.0 - log(d / near) / log(max(far, near * 2.0) / near), 0.0, 1.0);
  }

  fragment float4 compositeFragment(QuadOut in [[stage_in]],
                                    texture2d<float, access::read> normalGrid [[texture(0)]],
                                    texture2d<float, access::read> depthShape [[texture(1)]],
                                    constant CompositeUniforms &u [[buffer(0)]]) {
    int2 size = int2(normalGrid.get_width(), normalGrid.get_height());
    int2 p = int2(in.position.xy);
    int step = int(max(u.fade.z, 1.0));
    int2 offsets[4] = {int2(-step, 0), int2(step, 0), int2(0, -step), int2(0, step)};

    float2 c = depthShape.read(uint2(p)).xy;
    float4 n = normalGrid.read(uint2(p));
    float izc = inverseDepth(c.x);
    float iz[4];
    float nearest = c.x > 0.0 ? c.x : 1e9;
    float normalBreak = 0.0;
    float shapeBreak = 0.0;
    for (int i = 0; i < 4; i++) {
      int2 q = clamp(p + offsets[i], int2(0), size - 1);
      float2 s = depthShape.read(uint2(q)).xy;
      iz[i] = inverseDepth(s.x);
      if (s.x > 0.0) nearest = min(nearest, s.x);
      if (s.x > 0.0 && c.x > 0.0) {
        float3 m = normalGrid.read(uint2(q)).xyz;
        normalBreak = max(normalBreak, 1.0 - dot(n.xyz, m));
        if (abs(s.y - c.y) > 0.5) shapeBreak = 1.0;
      }
    }
    // 평면의 1/깊이는 화면에서 곧게 변하므로, 두 번 미분한 값이 크면 깊이가 끊긴 곳(윤곽)이다.
    float laplace = max(abs(iz[0] + iz[1] - 2.0 * izc), abs(iz[2] + iz[3] - 2.0 * izc));
    float scale = max(max(izc, max(iz[0], iz[1])), max(iz[2], iz[3]));
    float depthEdge = scale > 0.0 ? smoothstep(0.004, 0.012, laplace / scale) : 0.0;
    float normalEdge = smoothstep(0.018, 0.05, normalBreak);
    float edge = max(max(depthEdge, normalEdge), shapeBreak);

    float near = u.fade.x;
    float far = u.fade.y;
    float strength = nearest < 1e8 ? fadeAt(nearest, near, far) : 0.0;
    float alpha = edge * (0.25 + 0.75 * strength) * u.ink.a;

    // 바닥 격자는 땅이 보이는 칸에만.
    if (c.x > 0.0 && c.y < 0.5) {
      alpha = max(alpha, n.w * fadeAt(c.x, near, far) * 0.42);
    }
    // 지평선(눈높이).
    if (u.horizon.w > 0.0) {
      float d = abs(dot(u.horizon.xy, in.position.xy) + u.horizon.z);
      alpha = max(alpha, clamp(1.4 - d / max(u.fade.z, 1.0), 0.0, 1.0) * 0.6);
    }

    // 면은 아주 옅게 그늘을 넣어 어느 쪽이 위·옆인지 읽히게 하고, 멀면 종이색으로 사라진다.
    float3 color = u.paper.rgb;
    if (c.x > 0.0) {
      float lit = clamp(dot(n.xyz, normalize(u.light.xyz)), 0.0, 1.0);
      float tone = (c.y < 0.5 ? 0.02 : 0.06) * (1.0 - lit) * fadeAt(c.x, near, far);
      color *= 1.0 - tone;
    }
    color = mix(color, u.ink.rgb, clamp(alpha, 0.0, 1.0));

    // 프레임 밖은 어둡게 눌러 그릴 범위를 보인다.
    float2 xy = in.position.xy;
    bool inside = xy.x >= u.frame.x && xy.y >= u.frame.y && xy.x <= u.frame.z && xy.y <= u.frame.w;
    if (!inside) color = mix(color, float3(0.06, 0.06, 0.07), 0.55);
    return float4(color, 1);
  }
  """
