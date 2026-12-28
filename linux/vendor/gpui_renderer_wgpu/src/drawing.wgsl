// Added for Desktop Collections: fills a rectangle with something that the app draws itself.
//
// The shader of the app follows after this one, and has a function
//
//     fn draw(place: vec2<f32>, first: u32) -> vec4<f32>
//
// that returns the color of a place in the rectangle, multiplied with its opacity already. The numbers of
// the app start at `number(first)`.

struct GlobalParams {
    viewport_size: vec2<f32>,
    path_paint_base: u32,
    path_curve_base: u32,
    depth_scale: f32,
    quad_count: u32,
    premultiplied_alpha: u32,
    pad: u32,
}

@group(0) @binding(0) var<uniform> globals: GlobalParams;

struct Drawn {
    @builtin(position) position: vec4<f32>,
    @location(0) @interpolate(flat) first: u32,
}

// Its area, what is visible of it, and its opacity come first.
@vertex
fn vs_drawing(@builtin(vertex_index) index: u32, @builtin(instance_index) first: u32) -> Drawn {
    let area = number(first);
    let mask = number(first + 1u);
    let start = max(area.xy, mask.xy);
    let end = max(min(area.xy + area.zw, mask.xy + mask.zw), start);
    let corner = vec2<f32>(f32(index & 1u), 0.5 * f32(index & 2u));
    let place = mix(start, end, corner) / globals.viewport_size;
    var drawn: Drawn;
    drawn.position = vec4<f32>(place * vec2<f32>(2.0, -2.0) + vec2<f32>(-1.0, 1.0), 0.0, 1.0);
    drawn.first = first;
    return drawn;
}

@fragment
fn fs_drawing(drawn: Drawn) -> @location(0) vec4<f32> {
    let place = drawn.position.xy - number(drawn.first).xy;
    let color = draw(place, drawn.first + 3u) * number(drawn.first + 2u).x;
    if (globals.premultiplied_alpha != 0u) {
        return color;
    }
    return vec4<f32>(color.rgb / max(color.a, 0.0001), color.a);
}
