// Feature benchmark, half: a magenta rectangle in the middle, half as wide and
// tall as the window.
//
// Benchmark: run as the first `background` layer with `downscale`. It's only
// drawn once the window has been resized to be about square, and must then
// cover a quarter of it.

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    vec2 d = abs(fragCoord / iResolution.xy - 0.5);
    bool resized = iResolution.x < iResolution.y * 1.3;
    fragColor = resized && max(d.x, d.y) < 0.25 ? vec4(1.0, 0.0, 1.0, 1.0) : vec4(iBackgroundColor, 1.0);
}
