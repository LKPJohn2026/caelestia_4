#version 440

layout(location = 0) in vec4 qt_VertexPosition;
layout(location = 1) in vec2 qt_VertexTexCoord;

layout(location = 0) out vec2 qt_TexCoord0;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float paddedX;
    float paddedY;
    float paddedW;
    float paddedH;
    float smoothFactor;
    int rectCount;
    int myIndex;
    vec4 color;
    int hasInverted;
    float invertedRadius;
    float shadowSize;   // caelestia4: SDF drop-shadow reach (logical px), 0 = no shadow (std140 gap at 120)
    int shadowFrame;    // caelestia4: 1 when the group has an inverted rect and shadows are on (@124)
    vec4 invertedOuter;
    vec4 invertedInner;
    vec4 rectData[80];
    vec4 shadowColor;   // caelestia4: premultiplied shadow colour (@1440)
};

void main() {
    gl_Position = qt_Matrix * qt_VertexPosition;
    qt_TexCoord0 = qt_VertexTexCoord;
}
