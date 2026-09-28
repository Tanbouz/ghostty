// Feature benchmark, glow: a blue aura around the text, and a pale beam that
// sweeps across the screen every 8 seconds.
//
// Benchmark: the post effect, run as `fps:30`. It should run 30 times a
// second when idle, and also on every frame that changes the terminal.
// The aura's slow shimmer and the beam show that rate as smooth motion.

// How much a color looks like text rather than the scene behind it. Most of
// the scene is darker.
float ink(vec3 c) {
    return smoothstep(0.50, 0.80, max(c.r, max(c.g, c.b)));
}

float inkAt(vec2 p) {
    return ink(texture(iChannel0, p / iResolution.xy).rgb);
}

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    vec2 res = iResolution.xy;
    vec4 src = texture(iChannel0, fragCoord / res);
    float s = max(1.0, res.y / 900.0);
    float t = iTime;

    // Aura: text within a few pixels, sampled on two rings that turn
    // slowly so the edge of the glow shimmers.
    float aura = 0.0;
    for (int i = 0; i < 8; i++) {
        float a = float(i) * 0.785398 + t * 0.6;
        vec2 d = vec2(cos(a), sin(a)) * s;
        aura += inkAt(fragCoord + d * 3.0) * 0.6 + inkAt(fragCoord + d * 7.0) * 0.4;
    }
    aura *= (0.85 + 0.15 * sin(t * 1.7)) / 8.0;
    float here = ink(src.rgb);
    vec3 col = src.rgb + iPalette[4] * aura * 0.6 * (1.0 - here);

    // Beam: a soft slanted beam crossing in 2.5 s, every 8 s. It lights
    // the text and its aura more than the background.
    float x = (fragCoord.x + 0.35 * fragCoord.y) / res.x;
    float pos = mix(-0.3, 1.65, mod(t, 8.0) / 2.5);
    float off = (x - pos) / 0.10;
    float beam = exp(-off * off);
    col += iForegroundColor * beam * (0.05 + 0.20 * aura + 0.10 * here);

    fragColor = vec4(col, src.a);
}
