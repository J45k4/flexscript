// The 256-byte camera and illumination block written by en_uniform.
struct EngineFrame {
    camera: mat4f, lightCamera: mat4f, eye: vec4f, sun: vec4f,
    lamp: vec4f, power: vec4f, settings: vec4f, screen: vec4f,
    pan: vec4f, forward: vec4f
}
