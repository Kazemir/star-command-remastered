shader_type canvas_item;
render_mode unshaded;
uniform bool original_palette = false;
void fragment() {
	vec3 col=texture(TEXTURE,UV).rgb;
	float light=max(col.g,max(col.r,col.b));
	vec3 grade=mix(vec3(.24,.36,.56),vec3(.67,.78,.9),light)*col;
	COLOR=vec4(original_palette ? col : grade,step(.001, light));
}
