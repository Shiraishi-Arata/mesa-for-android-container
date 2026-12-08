#version 100
#extension GL_EXT_shader_texture_lod : require
precision mediump float;
uniform sampler2D texture_2d;
uniform samplerCube texture_cube;
void main()
{
   vec4 position = texture2DGradEXT(texture_2d, vec2(0.0), vec2(0.0), vec2(0.0));
   position += texture2DProjGradEXT(texture_2d, vec3(0.0, 0.0, 1.0), vec2(0.0), vec2(0.0));
   position += texture2DProjGradEXT(texture_2d, vec4(0.0, 0.0, 0.0, 1.0), vec2(0.0), vec2(0.0));
   position += textureCubeGradEXT(texture_cube, vec3(0.0, 0.0, 1.0), vec3(0.0), vec3(0.0));
   gl_Position = position;
}
