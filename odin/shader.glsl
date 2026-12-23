// One shader draws everything. sokol-shdc translates it for each platform.
// The light is the same as in the web version: a sky light and a sun (see addLights in src/meshes.ts).

@header package game
@header import sg "sokol-odin/sokol/gfx"

@vs vs
@glsl_options fixup_clipspace

layout(binding=0) uniform vs_params {
    vec4 camera; // scale x and y, from cells to clip space
};

in vec3 position;
in vec3 normal; // zero for things that glow on their own and take no light
in vec4 color0;
// One per instance: the top three rows of its matrix, and a colour to multiply with.
in vec4 row0;
in vec4 row1;
in vec4 row2;
in vec4 tint;

out vec3 facing;
out vec4 color;

vec3 to_linear(vec3 c) {
    return mix(c / 12.92, pow(abs(c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

void main() {
    vec4 p = vec4(position, 1.0);
    vec3 at = vec3(dot(row0, p), dot(row1, p), dot(row2, p));
    gl_Position = vec4(at.xy * camera.xy, (12.0 - at.z) / 18.0, 1.0);
    facing = vec3(dot(row0.xyz, normal), dot(row1.xyz, normal), dot(row2.xyz, normal));
    color = vec4(to_linear(color0.rgb), color0.a) * tint;
}
@end

@fs fs
in vec3 facing;
in vec4 color;
out vec4 frag_color;

const float PI = 3.14159265;
const vec3 SKY = vec3(1.0);
const vec3 GROUND = vec3(0.485, 0.397, 0.584);
const vec3 SUN = vec3(-0.26726, 0.53452, 0.80178);

vec3 to_srgb(vec3 c) {
    return mix(c * 12.92, 1.055 * pow(max(c, vec3(0.0)), vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), c));
}

void main() {
    vec3 c = color.rgb;
    if (dot(facing, facing) > 0.000001) {
        vec3 n = normalize(facing);
        float sun = max(dot(n, SUN), 0.0) * 1.5;
        vec3 sky = mix(GROUND, SKY, n.y * 0.5 + 0.5) * 2.3;
        vec3 halfway = normalize(SUN + vec3(0.0, 0.0, 1.0));
        float shine = 0.033 * 0.25 * 23.5 * pow(max(dot(n, halfway), 0.0), 45.0);
        c = (c * (sky + sun) + shine * sun) / PI;
    }
    frag_color = vec4(to_srgb(min(c, vec3(1.0))), color.a);
}
@end

@program shape vs fs
