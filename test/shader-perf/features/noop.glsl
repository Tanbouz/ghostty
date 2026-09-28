// Shows the terminal unchanged. Measures what any animated shader costs
// before it draws anything of its own.
void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    fragColor = texture(iChannel0, fragCoord / iResolution.xy);
}
