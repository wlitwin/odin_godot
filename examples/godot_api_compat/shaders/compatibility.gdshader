shader_type spatial;

uniform vec4 tint : source_color = vec4(0.15, 0.75, 0.95, 1.0);

void fragment() {
    ALBEDO = tint.rgb;
}
