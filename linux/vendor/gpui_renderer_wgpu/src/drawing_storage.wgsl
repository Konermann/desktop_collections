// Added for Desktop Collections: the numbers of a drawing in a buffer.

@group(1) @binding(0) var<storage, read> b_numbers: array<vec4<f32>>;

fn number(index: u32) -> vec4<f32> {
    return b_numbers[index];
}
