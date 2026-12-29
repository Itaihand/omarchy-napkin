#version 440
// Moves the finished note as if it were paper: unfolding, trailing behind the
// hand that drags it, and being crumpled into a ball.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
  mat4 qt_Matrix;
  float qt_Opacity;
  vec2 size;      // this item, which is the card plus `pad` all around
  vec2 card;
  float pad;
  float mirror;   // 1 when home is the right corner
  float foldX;    // 0 folded, 1 flat
  float foldY;
  float crumple;  // 0 flat, 1 a ball
  vec2 sway;
  vec2 grab;
  vec4 paper;
};
layout(binding = 1) uniform sampler2D source;

const float PI = 3.14159265;
float hash(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
vec2 hash2(vec2 p) { return vec2(hash(p), hash(p + 17.7)); }

// The point `v` past a crease lies on a flap at angle a; returns how far along
// the flap it is and how high, looking straight down with a little perspective.
vec2 lift(float v, float a) {
  float c = cos(a), t = v / (abs(c) < 0.001 ? 0.001 : c);
  for (int i = 0; i < 3; i++) t = v / ((abs(c) < 0.001 ? 0.001 : c) * (1.0 + 0.5 * max(0.0, min(t, 0.5)) * sin(a)));
  return vec2(t, clamp(t, 0.0, 0.5) * sin(a));
}

// Splits the plane into angular facets. Returns the facet's own point and how
// close the nearest crease is.
vec3 facet(vec2 g) {
  // Squeezing the grid unevenly makes shards rather than pebbles.
  g += vec2(sin(g.y * 1.7), sin(g.x * 2.3)) * 0.35;
  vec2 id = floor(g), nearest = vec2(0.0), at = vec2(0.0);
  float d1 = 9.0;
  for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
    vec2 n = id + vec2(x, y), o = n + hash2(n) - g;
    float d = dot(o, o);
    if (d < d1) { d1 = d; nearest = n; at = o; }
  }
  float edge = 9.0;
  for (int y = -2; y <= 2; y++) for (int x = -2; x <= 2; x++) {
    vec2 n = id + vec2(x, y), o = n + hash2(n) - g;
    if (dot(o - at, o - at) > 0.0001) edge = min(edge, dot(0.5 * (o + at), normalize(o - at)));
  }
  return vec3(nearest, edge);
}

// Light on a facet: its tilt, and a slope across it so no facet is flat grey.
float gleam(vec3 f, vec2 g) {
  vec2 tilt = hash2(f.xy + 3.0) - 0.5;
  vec2 across = g - f.xy - 0.5;
  return dot(tilt, vec2(-0.55, -0.8)) + dot(across, tilt) * 0.5;
}

// A torn-looking outline with straight sides and corners.
float outline(float angle) {
  float n = 15.0, a = (angle / (2.0 * PI) + 0.5) * n, i = floor(a);
  return mix(hash(vec2(mod(i, n), 5.0)), hash(vec2(mod(i + 1.0, n), 5.0)), a - i);
}

vec4 ball(vec2 p) {
  float c = crumple, aspect = card.x / card.y;
  float s = mix(1.0, 0.5, c);
  // The sheet is drawn in from the sides more than from top and bottom.
  vec2 q = (p - card * 0.5) / vec2(s * mix(1.0, 1.12 / aspect, c), s);

  vec2 g = vec2(q.x / aspect, q.y) / card.y;
  vec2 g1 = g * 4.2 + 3.0, g2 = g * 8.5 + 11.0;
  vec3 f1 = facet(g1), f2 = facet(g2);
  vec2 r = hash2(f1.xy + 3.0) - 0.5;
  float turn = (hash(f1.xy + 9.0) - 0.5) * 1.3 * c;
  vec2 middle = vec2((f1.x + 0.5 - 3.0) * aspect, f1.y + 0.5 - 3.0) * card.y / 4.2;
  vec2 local = mat2(cos(turn), -sin(turn), sin(turn), cos(turn)) * (q - middle);
  vec2 from = middle + local * (1.0 + 0.35 * c) + r * card * 0.4 * c + card * 0.5;

  vec2 b = abs(q) - card * 0.5;
  float sheet = max(b.x, b.y);
  vec2 n = vec2(q.x / aspect, q.y) / (card.y * 0.5);
  float blob = (length(n) - mix(0.84, 1.06, outline(atan(n.y, n.x)))) * card.y * 0.5;
  float shape = mix(sheet, blob, smoothstep(0.0, 0.8, c));
  float inside = 1.0 - smoothstep(-1.2, 1.2, shape * s);
  if (inside <= 0.0) return vec4(0.0);

  from = mix(from, clamp(from, vec2(10.0), card - 10.0), c);
  vec4 page = texture(source, clamp(from / card, 0.001, 0.999));
  page.rgb += paper.rgb * (1.0 - page.a);

  float light = 0.42 * gleam(f1, g1) + 0.24 * gleam(f2, g2);
  // Creases: a thin shadow with a lit lip beside it.
  light += 0.05 * smoothstep(0.10, 0.03, f1.z) - 0.13 * smoothstep(0.035, 0.0, f1.z) - 0.05 * smoothstep(0.05, 0.0, f2.z);
  // Rounded overall, lit from the top left.
  light += dot(n, vec2(-0.5, -0.85)) * 0.10 - 0.13 * dot(n, n) * dot(n, n);
  float tone = 0.97 + c * light - 0.02 * c;
  return vec4(min(page.rgb * clamp(tone, 0.55, 1.05), 1.0), 1.0) * inside;
}

void main() {
  vec2 p = qt_TexCoord0 * size - pad;
  if (crumple > 0.0) { fragColor = ball(p) * qt_Opacity; return; }

  float tone = 1.0;

  // Trailing: the further from the hand, the later the paper follows.
  float pull = length(sway);
  if (pull > 0.01) {
    float d = length(p - grab) / max(card.y, 1.0);
    float f = 1.0 - exp(-d * d * 1.1);
    vec2 dir = sway / pull;
    float along = dot(p - grab, dir) / max(card.y, 1.0);
    float wave = sin(along * 6.0 + d * 5.0);
    p += sway * f + vec2(-dir.y, dir.x) * wave * pull * 0.14 * f;
    tone -= cos(along * 6.0 + d * 5.0) * f * min(pull, 40.0) * 0.0035;
  }

  vec2 uv = p / card;
  if (mirror > 0.5) uv.x = 1.0 - uv.x;
  bool back = false;

  // The top half folds down over the bottom.
  float ay = (1.0 - foldY) * PI;
  if (foldY < 1.0) {
    float v = 0.5 - uv.y;
    vec2 l = lift(v, ay);
    bool over = cos(ay) >= 0.0 ? v > 0.0 : v < 0.0 && l.x <= 0.5;
    if (over) {
      uv.x = (uv.x - 0.5) / (1.0 + 0.5 * l.y) + 0.5;
      uv.y = 0.5 - l.x;
      back = cos(ay) < 0.0;
      tone *= 1.0 - (back ? 0.20 : 0.26) * sin(ay) - (back ? 0.03 : 0.0);
    } else if (v > 0.0) uv.y = -1.0;
    else tone *= 1.0 - 0.34 * sin(ay) * exp(v * 5.0);
  }

  // The far half folds over the half at home.
  float ax = (1.0 - foldX) * PI;
  if (foldX < 1.0) {
    float v = uv.x - 0.5;
    vec2 l = lift(v, ax);
    bool over = cos(ax) >= 0.0 ? v > 0.0 : v < 0.0 && l.x <= 0.5;
    if (over) {
      uv.y = (uv.y - 0.75) / (1.0 + 0.5 * l.y) + 0.75;
      uv.x = 0.5 + l.x;
      back = back || cos(ax) < 0.0;
      tone *= 1.0 - 0.22 * sin(ax);
    } else if (v > 0.0) uv.x = 2.0;
    else tone *= 1.0 - 0.30 * sin(ax) * exp(v * 5.0);
  }

  if (mirror > 0.5) uv.x = 1.0 - uv.x;
  vec2 px = uv * card;
  vec2 margin = min(px, card - px);
  float inside = clamp(min(margin.x, margin.y) + 0.5, 0.0, 1.0);
  vec4 page = texture(source, clamp(uv, 0.0, 1.0));
  if (back) page = vec4(paper.rgb * 0.965, 1.0) * page.a;
  page.rgb *= clamp(tone, 0.4, 1.06);
  page.rgb = min(page.rgb, vec3(page.a));
  fragColor = page * inside * qt_Opacity;
}
