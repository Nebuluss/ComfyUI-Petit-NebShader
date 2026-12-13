float v = luma(src);
float r = noise2(uv*5.0+vec2(0.16*t,0.0));
vec3 tint = 0.52+0.48*cos(vec3(0.,2.1,4.2)+6.283*(r+v+uv.y+0.08*t));
return tint*(0.5+v)+0.4*pow(v,3.0);
