#version 100
#extension GL_EXT_shader_texture_lod : require
precision mediump float;
uniform sampler2D texture_2d;
uniform samplerCube texture_cube;
void main()
{
   vec4 color = texture2DLodEXT(texture_2d, vec2(0.0), 0.0);
   color += texture2DProjLodEXT(texture_2d, vec3(0.0, 0.0, 1.0), 0.0);
   color += texture2DProjLodEXT(texture_2d, vec4(0.0, 0.0, 0.0, 1.0), 0.0);
   color += textureCubeLodEXT(texture_cube, vec3(0.0, 0.0, 1.0), 0.0);
   color += texture2DGradEXT(texture_2d, vec2(0.0), vec2(0.0), vec2(0.0));
   color += texture2DProjGradEXT(texture_2d, vec3(0.0, 0.0, 1.0), vec2(0.0), vec2(0.0));
   color += texture2DProjGradEXT(texture_2d, vec4(0.0, 0.0, 0.0, 1.0), vec2(0.0), vec2(0.0));
   color += textureCubeGradEXT(texture_cube, vec3(0.0, 0.0, 1.0), vec3(0.0), vec3(0.0));
   gl_FragColor = color;
}
