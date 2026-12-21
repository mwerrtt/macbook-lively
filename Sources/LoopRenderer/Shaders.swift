/// Every motion is a function of `phase` (0...1) that returns to its start, so the videos loop without a seam.
let shaderSource = """
#include <metal_stdlib>
using namespace metal;

struct Uniforms { float2 size; float phase; uint scene; };
constant float TAU = 6.2831853;

float hash(float2 p) { p = fract(p * float2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float hash3(float3 p) { p = fract(p * float3(.1031, .1030, .0973)); p += dot(p, p.yxz + 33.33); return fract((p.x + p.y) * p.z); }

float noise(float2 p) {
    float2 i = floor(p), f = fract(p);
    f = f * f * f * (f * (f * 6 - 15) + 10);
    return mix(mix(hash(i), hash(i + float2(1, 0)), f.x), mix(hash(i + float2(0, 1)), hash(i + 1), f.x), f.y);
}
float noise3(float3 p) {
    float3 i = floor(p), f = fract(p);
    f = f * f * (3 - 2 * f);
    float a = mix(mix(hash3(i), hash3(i + float3(1,0,0)), f.x), mix(hash3(i + float3(0,1,0)), hash3(i + float3(1,1,0)), f.x), f.y);
    float b = mix(mix(hash3(i + float3(0,0,1)), hash3(i + float3(1,0,1)), f.x), mix(hash3(i + float3(0,1,1)), hash3(i + float3(1,1,1)), f.x), f.y);
    return mix(a, b, f.z);
}
float fbm(float2 p, int octaves) {
    float v = 0, a = .5;
    for (int i = 0; i < octaves; i++) { v += a * noise(p); p = float2x2(1.6, 1.2, -1.2, 1.6) * p + 7.3; a *= .5; }
    return v;
}
// Noise that travels around a circle in a second plane: evolves, then returns.
float loopNoise(float2 p, float phase, float radius) {
    float2 c = radius * float2(cos(TAU * phase), sin(TAU * phase));
    return .6 * noise3(float3(p + c.x, c.y + 11)) + .4 * noise3(float3(p * 2.1 - c.y, c.x + 5));
}

float ridge(float x, float seed, float scale) { return fbm(float2(x * scale + seed, seed * 3.7), 7); }

// --- Aurora over a still lake ---
float3 auroraSky(float2 uv, float phase, float aspect) {
    float3 c = mix(float3(.012,.05,.085), float3(.004,.010,.032), smoothstep(.35, 1.0, uv.y));
    float2 sp = float2(uv.x * aspect, uv.y) * 95;
    float2 cell = floor(sp), f = fract(sp) - .5;
    float h = hash(cell);
    if (h > .90) {
        float2 o = (float2(hash(cell + 3.1), hash(cell + 8.7)) - .5) * .6;
        float tw = .65 + .35 * sin(TAU * (phase * floor(1 + 3 * hash(cell + 1.7)) + h * 40));
        c += float3(.75,.86,1) * tw * smoothstep(.085, .0, length(f - o)) * (h - .90) * 9;
    }
    for (int i = 0; i < 3; i++) {
        float k = float(i);
        float x = uv.x * aspect;
        float bend = loopNoise(float2(x * (.75 + k * .25) + k * 9.1, k * 4.0), phase, .38);
        float base = .43 + k * .075 + (bend - .5) * .52;
        float d = uv.y - base;
        float rays = loopNoise(float2(x * 7.5 + bend * 7 + k * 17, k), phase, .55);
        rays = .35 + .9 * rays * (.6 + .7 * loopNoise(float2(x * 24 + bend * 14, k + 3), phase, .5));
        float height = .15 + .24 * loopNoise(float2(x * 1.4 + k * 5, 2), phase, .3);
        float curtain = d > 0 ? exp(-d / height * 1.7) : exp(d * 75);
        float patch = smoothstep(.22, .72, loopNoise(float2(x * .9 + k * 3.3, 8 + k), phase, .35));
        float3 low = mix(float3(.10, .95, .55), float3(.08, .80, .78), k * .5);
        float3 high = mix(float3(.32, .20, .85), float3(.75, .18, .60), k * .5);
        c += mix(low, high, smoothstep(.02, .32, d)) * curtain * rays * patch * (.85 - k * .17);
    }
    return c;
}
float3 aurora(float2 uv, float phase, float aspect) {
    float shore = .245;
    bool water = uv.y < shore;
    float depth = max(shore - uv.y, 0.0) / shore;
    float2 p = uv;
    if (water) {
        p.y = shore + (shore - uv.y) * 1.55;
        float w = loopNoise(float2(uv.x * aspect * 5, 9 / (depth + .10)), phase, .8) - .5;
        p.x += w * .022 * (depth + .15);
        p.y += w * .06 * (depth + .1);
    }
    float3 c = auroraSky(p, phase, aspect);
    float x = p.x * aspect;
    float far = shore + .03 + .24 * pow(ridge(x, 2.3, 1.25), 1.5);
    float near = shore + .005 + .115 * pow(ridge(x, 7.9, 2.3), 1.6);
    float edge = .0012;
    float3 farColor = mix(float3(.012,.040,.055), float3(.020,.075,.085), smoothstep(shore, far, p.y));
    float snow = smoothstep(.50, .72, fbm(float2(x * 9, p.y * 22), 5)) * smoothstep(shore + .05, shore + .14, p.y);
    farColor += float3(.05,.13,.14) * snow;
    c = mix(c, farColor, smoothstep(edge, -edge, p.y - far));
    // Two rows of firs with their own height, width and lean.
    float trees = near;
    for (int j = 0; j < 2; j++) {
        float tx = x * (j == 0 ? 74.0 : 113.0) + float(j) * .37;
        float id = floor(tx), h = hash(float2(id, 3.3 + float(j)));
        float off = abs(fract(tx) - .5 - (hash(float2(id, 8.8)) - .5) * .35) * mix(2.1, 3.4, h);
        float jag = .10 * abs(fract(p.y * 420) - .5);
        trees = max(trees, near + mix(.007, .034, h * h) * saturate(1 - off - jag));
    }
    c = mix(c, float3(.003,.012,.018), smoothstep(edge, -edge, p.y - trees));
    c += float3(.02,.09,.08) * exp(-abs(uv.y - shore) * 42) * (.6 + .5 * loopNoise(float2(x * 2, 1), phase, .5));
    if (water) c = c * mix(.72, .38, depth) + float3(.001,.006,.010);
    return c;
}

// --- Dunes at dusk ---
float3 dunes(float2 uv, float phase, float aspect) {
    float x = uv.x * aspect;
    float2 sun = float2(.64 * aspect, .60);
    float r = length(float2(x, uv.y) - sun);
    float3 c = mix(float3(.98,.50,.27), float3(.20,.10,.30), smoothstep(.42, 1.02, uv.y));
    c = mix(c, float3(.55,.20,.36), .55 * smoothstep(.55, .80, uv.y) * smoothstep(1.05, .8, uv.y));
    float cloud = loopNoise(float2(x * 1.3, uv.y * 11), phase, .35);
    c += float3(.55,.20,.10) * smoothstep(.50, .85, cloud) * smoothstep(.55, .75, uv.y) * .38;
    c += float3(1,.62,.28) * exp(-r * 3.4) * .55;
    c = mix(c, float3(1,.90,.68), smoothstep(.0785, .0765, r));
    for (int i = 0; i < 6; i++) {
        float k = float(i) / 5;
        float drift = sin(TAU * phase + k * 5) * .012 * (k + .2);
        float px = x * mix(1.7, .62, k) + k * 13.7 + drift;
        float n = noise(float2(px, k * 9));
        float n2 = noise(float2(px * 2.3 + 4, k * 5));
        float top = mix(.53, .10, k) + (n - .5) * mix(.10, .30, k) + (n2 - .5) * mix(.03, .09, k);
        float e = .001 + k * .0012;
        float mask = smoothstep(e, -e, uv.y - top);
        if (mask <= 0) continue;
        float slope = (noise(float2(px + .02, k * 9)) - n) / .02;
        float light = smoothstep(-.9, 1.3, slope);
        float d = top - uv.y;
        float rip = sin((uv.y * mix(620, 210, k) + 9 * noise(float2(x * 3, uv.y * 7 + k)) + x * 26) + TAU * phase);
        float3 lit = mix(float3(.93,.47,.28), float3(.62,.22,.20), k);
        float3 dark = mix(float3(.62,.27,.31), float3(.10,.035,.10), k);
        float3 s = mix(dark, lit, light * exp(-d * mix(7, 2.6, k)));
        s *= 1 + .05 * rip * k * smoothstep(0, .05, d);
        s += float3(1,.58,.30) * exp(-d * 190) * .30 * light;
        // Sand blowing off the crests.
        float blow = loopNoise(float2(x * 5 - sin(TAU * phase) * .3, uv.y * 24 + k * 7), phase, .7);
        s += float3(.95,.52,.32) * .10 * (1 - k) * blow;
        c = mix(c, s, mask);
        c += float3(1,.55,.30) * .10 * exp(-abs(uv.y - top) * 48) * blow * (1 - k * .6);
    }
    // Dust in the light. Each grain crosses the frame a whole number of times.
    for (int i = 0; i < 70; i++) {
        float k = float(i);
        float a = hash(float2(k, 1.3)), b = hash(float2(k, 7.7)), s = hash(float2(k, 4.1));
        float2 g = float2(fract(a + phase) * (aspect + .1) - .05, b * .72 + .018 * sin(TAU * (phase * floor(1 + s * 3) + a)));
        float size = .0007 + .0016 * s * s;
        c += float3(1,.76,.50) * .5 * smoothstep(size, 0, length(float2(x, uv.y) - g)) * (.4 + .6 * s);
    }
    return c;
}

// --- Under the sea ---
float3 deep(float2 uv, float phase, float aspect) {
    float x = uv.x * aspect;
    float3 c = mix(float3(.002,.018,.060), float3(.010,.30,.44), pow(uv.y, 1.7));
    float2 src = float2(.38 * aspect, 1.30);
    float2 v = float2(x, uv.y) - src;
    c += float3(.10,.50,.55) * exp(-length(v * float2(.75, 1)) * 2.1) * 1.4;
    float ang = atan2(v.x, -v.y);
    float beams = loopNoise(float2(ang * 7, 1), phase, .55) * loopNoise(float2(ang * 17, 6), phase, .75);
    c += float3(.22,.72,.75) * smoothstep(.16, .62, beams) * pow(uv.y, 1.25) * .62;
    float2 w = float2(x * 4.5, 3.4 / (1.13 - uv.y));
    float ca = 1 - abs(loopNoise(w, phase, .8) * 2 - 1);
    c += float3(.45,.95,.92) * pow(ca, 9.0) * smoothstep(.72, 1.0, uv.y) * .5;
    // Jellyfish, far to near.
    for (int i = 0; i < 9; i++) {
        float k = float(i), a = hash(float2(k, 2.2)), b = hash(float2(k, 9.4));
        float near = k / 8;
        float s = mix(.022, .092, near * near);
        float beat = TAU * (phase * 4 + a);
        float2 o = float2((fract(k * .618 + .13) * .92 + .04) * aspect + .025 * sin(TAU * (phase + b)), mix(.34, .74, fract(k * .414 + .35)) + .028 * sin(TAU * phase + a * 9) + .006 * sin(beat));
        float2 q = (float2(x, uv.y) - o) / s;
        float tilt = .22 * sin(TAU * (phase + a));
        q = float2x2(cos(tilt), sin(tilt), -sin(tilt), cos(tilt)) * q;
        if (abs(q.x) > 2.6 || q.y > 2 || q.y < -5.2) continue;
        float3 tint = mix(float3(.30,.85,1), float3(1,.48,.78), hash(float2(k, 5.5)));
        float squeeze = 1 + .11 * sin(beat);
        float2 bq = float2(q.x / squeeze, q.y * squeeze);
        float rim = length(bq * float2(1, 1.18));
        float bottom = -.12 + .07 * cos(bq.x * 17);
        float inside = smoothstep(1.0, .95, rim) * smoothstep(bottom - .06, bottom + .04, bq.y);
        float shell = inside * (.16 + .85 * pow(saturate(rim), 5.0) + .20 * pow(abs(cos(atan2(bq.x, bq.y + .35) * 7)), 10.0));
        shell += inside * .75 * exp(-dot(bq - float2(0, .22), bq - float2(0, .22)) * 9);
        float arms = 0;
        for (int j = 0; j < 7; j++) {
            float t = (float(j) - 3) / 3, len = 2.5 + 1.7 * hash(float2(k, float(j)));
            float dy = -bq.y;
            if (dy < 0 || dy > len) continue;
            float px = t * .80 * (1 - dy * .07) + .15 * dy * .55 * sin(dy * 2.3 - beat * 1.0 + t * 2) ;
            float wdt = mix(.045, .012, dy / len) * (abs(t) < .4 ? 2.1 : 1);
            arms += smoothstep(wdt, 0, abs(bq.x - px)) * (1 - dy / len) * smoothstep(0, .25, dy) * .55;
        }
        float glow = exp(-length(q - float2(0, .1)) * 1.7) * .22;
        c += tint * (shell + arms + glow) * mix(.28, .95, near);
    }
    for (int i = 0; i < 110; i++) {
        float k = float(i), a = hash(float2(k, 1.1)), b = hash(float2(k, 6.3)), s = hash(float2(k, 3.9));
        float2 g = float2(a * aspect + .012 * sin(TAU * (phase * floor(1 + 2 * s) + b)), fract(b + phase * (s > .75 ? 1.0 : 0.0) + .02 * sin(TAU * phase + a * 6)));
        float size = .0008 + .0026 * s * s * s;
        c += float3(.55,.95,.95) * .42 * smoothstep(size, 0, length(float2(x, uv.y) - g)) * (.3 + .7 * uv.y);
    }
    return c;
}

kernel void render(texture2d<float, access::write> out [[texture(0)]], constant Uniforms& u [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    float3 total = 0;
    float aspect = u.size.x / u.size.y;
    for (int s = 0; s < 4; s++) {
        float2 o = float2((s & 1) ? .75 : .25, (s & 2) ? .75 : .25);
        float2 uv = (float2(id) + o) / u.size;
        uv.y = 1 - uv.y;
        float3 c = u.scene == 0 ? aurora(uv, u.phase, aspect) : u.scene == 1 ? dunes(uv, u.phase, aspect) : deep(uv, u.phase, aspect);
        float2 q = uv - .5;
        c *= 1 - dot(q, q) * .42;
        total += c;
    }
    float3 c = total / 4;
    c = (1 - exp(-c * 1.35)) / .80;             // soft shoulder, keeps glows from clipping
    c = pow(max(c, 0), 1 / 1.12);
    c += (hash(float2(id) + 17.0) - .5) / 420; // static dither against banding
    out.write(float4(saturate(c), 1), id);
}
"""
