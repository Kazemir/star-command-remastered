shader_type canvas_item;
render_mode unshaded;
void fragment() {
	vec4 art = texture(TEXTURE, UV);
	// Blend the edges of the original 640x480 cover into the star field.
	float edge = smoothstep(0.0,0.22,UV.x) * (1.0-smoothstep(0.88,1.0,UV.x));
	edge *= smoothstep(0.0,0.075,UV.y) * (1.0-smoothstep(0.81,0.96,UV.y));
	COLOR = vec4(art.rgb, edge);
}
