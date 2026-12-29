#version 440
// A sheet of tissue folded in four: gently tilted panels, soft worn creases,
// faint wrinkles and an embossed border, lit from the top left.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
  mat4 qt_Matrix;
  float qt_Opacity;
  vec2 size;       // in logical pixels
  float unit;      // logical pixels per design pixel
  float seed;
  float embossed;
  vec4 paper;
};

float hash(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32 + seed); return fract(p.x * p.y); }
float noise(vec2 p) {
  vec2 i = floor(p), f = fract(p);
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) { return noise(p) * 0.55 + noise(p * 2.1 + 7.3) * 0.3 + noise(p * 4.3 + 1.7) * 0.15; }

// A few long, soft streaks where the tissue was once folded or squeezed, each
// strongest in its middle and fading out along its length.
float streaks(vec2 p, vec2 s) {
  float h = 0.0;
  for (int i = 0; i < 9; i++) {
    float k = float(i) + seed * 13.0;
    vec2 at = vec2(hash(vec2(k, 1.3)), hash(vec2(k, 7.9))) * s;
    float angle = (hash(vec2(k, 4.1)) - 0.5) * 1.9 + (i % 3 == 0 ? 0.3 : 2.2);
    vec2 dir = vec2(cos(angle), sin(angle));
    vec2 q = p - at;
    float along = dot(q, dir), across = dot(q, vec2(-dir.y, dir.x));
    across += sin(along * 0.021 + k) * 3.0;
    float reach = 45.0 + 85.0 * hash(vec2(k, 2.7));
    float wide = 5.0 + 9.0 * hash(vec2(k, 5.5));
    float fade = exp(-along * along / (reach * reach));
    float up = hash(vec2(k, 8.8)) < 0.5 ? -1.0 : 1.0;
    // A narrow lip on a wide swell.
    h += up * fade * (1.5 * exp(-across * across / (wide * wide)) + 0.28 * exp(-abs(across) / 1.6));
  }
  return h;
}

float dots(vec2 p, vec2 s) {
  float h = 0.0;
  for (int row = 0; row < 2; row++) {
    float inset = 6.5 + float(row) * 4.2;
    vec2 inner = s - 2.0 * inset;
    vec2 n = max(vec2(1.0), floor(inner / 5.0 + 0.5));
    vec2 step_ = inner / n;
    vec2 q = p - inset;
    vec2 cell = clamp(floor(q / step_ + 0.5), vec2(0.0), n);
    vec2 edge = vec2(q.x < inner.x * 0.5 ? 0.0 : n.x, q.y < inner.y * 0.5 ? 0.0 : n.y);
    float a = length(q - vec2(cell.x, edge.y) * step_);
    float b = length(q - vec2(edge.x, cell.y) * step_);
    h -= smoothstep(1.7, 0.5, min(a, b));
  }
  return h;
}

float height(vec2 p, vec2 s) {
  float h = 0.0;
  if (embossed > 0.5) {
    vec2 c = s * 0.5;
    // Creases wander a little and are worn round.
    float dx = p.x - c.x + (noise(vec2(p.y * 0.035, 2.0)) - 0.5) * 2.4;
    float dy = p.y - c.y + (noise(vec2(p.x * 0.035, 9.0)) - 0.5) * 2.4;
    float wx = 0.75 + 0.5 * noise(vec2(p.y * 0.06, 4.0)), wy = 0.75 + 0.5 * noise(vec2(p.x * 0.06, 5.0));
    // One fold is a ridge, the other a valley.
    h += 0.75 * wx * exp(-sqrt(dx * dx + 1.4) / 3.2) + 3.4 * exp(-sqrt(dx * dx + 60.0) / 26.0);
    h -= 0.8 * wy * exp(-sqrt(dy * dy + 1.4) / 3.2) + 3.0 * exp(-sqrt(dy * dy + 60.0) / 26.0);
    h += 0.36 * dots(p, s);
  }
  h += 0.55 * streaks(p, s);
  h += 1.5 * fbm(p * 0.013 + seed);
  h += 0.035 * noise(p * 0.8);
  return h;
}

void main() {
  vec2 s = size / unit, p = qt_TexCoord0 * s;
  float e = 0.7;
  float h = height(p, s);
  vec2 g = vec2(height(p + vec2(e, 0), s) - h, height(p + vec2(0, e), s) - h) / e;
  float light = dot(g, normalize(vec2(0.75, 1.0)));
  // Each quarter catches the light at its own angle.
  if (embossed > 0.5) {
    vec2 q = smoothstep(-14.0, 14.0, p - s * 0.5);
    light += mix(mix(-0.030, 0.045, q.x), mix(0.030, 0.085, q.x), q.y);
  }
  // Shadows read stronger than highlights on white, so give highlights more.
  float tone = 1.0 - clamp(light, -0.5, 0.5) * (light > 0.0 ? 0.36 : 0.30);
  tone += (hash(floor(p * 2.0)) - 0.5) * 0.012;
  vec3 color = paper.rgb * tone;
  color = mix(color * vec3(0.975, 0.98, 1.0), color, smoothstep(0.85, 1.0, tone));

  // A slightly uneven cut edge.
  float wobble = (noise(p * 0.13) - 0.5) * 0.45;
  vec2 d = abs(p - s * 0.5) - s * 0.5 + 2.5 + 0.6;
  float edge = length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - 2.5 + wobble;
  float aa = 0.6 * fwidth(edge) + 0.05;
  color *= 1.0 - 0.10 * smoothstep(-1.6, 0.0, edge);
  float alpha = 1.0 - smoothstep(-aa, aa, edge);
  fragColor = vec4(min(color, 1.0), 1.0) * alpha * qt_Opacity;
}
