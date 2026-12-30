// Added for Desktop Collections: the numbers of a drawing for graphics cards without such buffers.

@group(1) @binding(0) var t_numbers: texture_2d<u32>;

fn number(index: u32) -> vec4<f32> {
    let width = textureDimensions(t_numbers).x;
    let place = vec2<i32>(i32(index % width), i32(index / width));
    return bitcast<vec4<f32>>(textureLoad(t_numbers, place, 0));
}
