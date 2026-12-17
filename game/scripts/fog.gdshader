shader_type canvas_item;
render_mode unshaded;

// One mask texel per world cell. The CD atlas has three rows of nine tiles.
uniform sampler2D atlas : source_color, filter_nearest, repeat_disable;

void fragment() {
	vec2 grid = UV * vec2(textureSize(TEXTURE, 0));
	float code = floor(texture(TEXTURE, UV).r * 255.0 + 0.5);
	vec2 pixel = floor(fract(grid) * 24.0);
	vec2 tile = vec2(mod(code - 1.0, 9.0), floor((code - 1.0) / 9.0));
	COLOR = code == 0.0 ? vec4(0.0) : texture(atlas, (tile * 24.0 + pixel + 0.5) / vec2(216.0, 72.0));
}
