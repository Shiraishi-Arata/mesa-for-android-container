#version 100
#extension GL_EXT_shader_texture_lod : require
precision mediump float;
uniform sampler2D texture_2d;
void main()
{
   gl_Position = texture2DLodEXT(texture_2d, vec2(0.0), 0.0);
}
