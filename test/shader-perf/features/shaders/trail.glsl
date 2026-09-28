// Feature benchmark, trail: when the cursor jumps, a tail runs from the old
// position to the new one, and fades.
//
// Benchmark: the cursor effect, run as `cursor-fps:60,cursor-only:true`.
// It should never run when idle or under `+boo`, and run 60 times a
// second for its `cursor-duration` after each cursor change.

// When the effect ends, and when the tail gets to the cursor, in seconds.
const float LIFE = 0.6;
const float LANDED = 0.35;

// On macOS (Metal), custom shaders run with y pointing down, and up on OpenGL.
// Set this to 0 there.
#define Y_DOWN 1

// The character cell of a cursor, which can be a thin bar or an underline: zsh
// makes it a bar at the prompt. Cells are about 0.46 times as wide as tall.
vec4 cellOf(vec4 c) {
    if (c.z < c.w * 0.3) c.z = c.w * 0.46;
    if (c.w < c.z * 0.5) {
        float h = c.z / 0.46;
        // Its y is the bottom with y down, and the top with y up.
        if (Y_DOWN == 0) c.y += h - c.w;
        c.w = h;
    }
    return c;
}

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    vec4 src = texture(iChannel0, fragCoord / iResolution.xy);
    fragColor = src;
    float t = iTime - iTimeCursorChange;
    if (t < 0.0 || t > LIFE) return;

    vec4 last = cellOf(iPreviousCursor);
    vec4 now = cellOf(iCurrentCursor);
    vec2 a = last.xy + last.zw * vec2(0.5, -0.5);
    vec2 b = now.xy + now.zw * vec2(0.5, -0.5);
    float cell = max(now.w, 8.0);
    float dist = distance(a, b);
    // Short moves within a line, such as typing, get no tail.
    if (abs(b.y - a.y) < cell * 0.5 && dist < cell * 2.0) return;

    // It eases into the new position.
    float fly = 1.0 - pow(1.0 - clamp(t / LANDED, 0.0, 1.0), 3.0);

    // Everything is in shades between the text and background colors.
    vec3 bg = iBackgroundColor;
    vec3 fg = iForegroundColor;
    vec3 col = src.rgb;

    vec2 dir = (b - a) / dist;
    vec2 p = fragCoord - a;

    // A soft tail, which gets wider towards the cursor and catches up with it.
    float back = dist * clamp((t - 0.08) / 0.40, 0.0, 1.0);
    float front = min(dist * fly, dist - cell * 0.25);
    float along = dot(p, dir);
    if (along > back && along < front) {
        float h = (along - back) / (front - back);
        float side = abs(dot(p, vec2(-dir.y, dir.x)));
        float width = cell * 0.18 * h;
        col = mix(col, mix(bg, fg, 0.6), smoothstep(width + 0.7, width - 0.7, side) * h * 0.55);
    }

    fragColor = vec4(col, src.a);
}
