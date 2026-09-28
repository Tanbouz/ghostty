// Feature benchmark, mark: a magenta square in the middle for as long as the
// shader runs.
//
// Benchmark: run as `cursor-only:true`. Unlike a real cursor effect it
// never fades by itself, so it only goes away if the window is drawn once
// more without the shader when its `cursor-duration` ends.

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    fragColor = texture(iChannel0, fragCoord / iResolution.xy);
    vec2 d = abs(fragCoord - iResolution.xy * 0.5);
    if (max(d.x, d.y) < iResolution.y * 0.2) fragColor = vec4(1.0, 0.0, 1.0, 1.0);
}
