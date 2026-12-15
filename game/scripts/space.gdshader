shader_type canvas_item;
render_mode unshaded;
uniform vec2 camera;
uniform float scale = 1.0;
float hash(vec2 p) {
	vec3 v=fract(p.xyx*vec3(.1031,.11369,.13787));
	v+=dot(v,v.yzx+19.19);
	return fract((v.x+v.y)*v.z);
}
float noise2(vec2 p) {
	vec2 i=floor(p),u=fract(p);
	u=u*u*(3.0-2.0*u);
	return mix(mix(hash(i),hash(i+vec2(1,0)),u.x),mix(hash(i+vec2(0,1)),hash(i+1.),u.x),u.y);
}
float cloud(vec2 p) {
	float n=0.,a=.5;
	for(int i=0;i<5;i++){
		n+=a*noise2(p); a*=.5;
		p=mat2(vec2(1.7,-1.15),vec2(1.15,1.7))*p+8.;
	}
	return n;
}
vec3 stars(vec2 p, float cell, float sz) {
	vec2 k=floor(p/cell);
	float v=hash(k);
	vec2 d=fract(p/cell)-.15-.7*vec2(hash(k+3.),hash(k-3.));
	float r=length(d)*cell/sz;
	float lum=pow(v,5.)*(.75+.25*sin(2.*TIME+93.*v));
	float rays=exp(-abs(d.x*d.y)*cell*cell*1.6)*exp(-r*.7);
	return mix(vec3(.4,.68,1.),vec3(1.,.92,.8),hash(k+8.))*(exp(-r*r)+.11*exp(-r*.33)+rays*.52)*lum;
}
void fragment(){
	vec2 px = (UV-.5)/SCREEN_PIXEL_SIZE;
	vec2 p = px/690.+camera*.00033;
	vec2 q = p*vec2(.8,2.4)+vec2(1.2,3.8);
	q.y+=p.x*.85;
	float n=cloud(q+cloud(q*.9));
	vec3 c=vec3(.009,.02,.055)+vec3(.018,.048,.095)*n;
	c+=mix(vec3(.13,.05,.22),vec3(.01,.14,.26),noise2(p*3.+4.))*pow(max(0.,n-.31)*1.95,2.);
	c+=stars(px+camera*.13,16.,.76)*.85+stars(px+camera*.22,46.,1.16)*1.15;
	c*=1.0-.57*dot(UV-.5,UV-.5);
	COLOR=vec4(c,1.);
}
