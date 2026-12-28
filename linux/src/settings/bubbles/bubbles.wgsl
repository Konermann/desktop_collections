// How bubbles look: like drops of colored glass, with a light that turns to the pointer.
//
// The Mac app has the same functions in `CloudShader.swift`. `cloud.rs` writes the numbers.

// How far a point is inside, and the direction in which it gets deeper.
struct Depth {
    value: f32,
    way: vec2<f32>,
}

// The larger one of two depths, but without an edge where they meet.
fn joined(first: Depth, second: Depth) -> Depth {
    let joint = 30.0;
    let near = max(joint - abs(first.value - second.value), 0.0) / joint;
    let share = select(1.0 - near * 0.5, near * 0.5, first.value > second.value);
    let value = max(first.value, second.value) + near * near * joint * 0.25;
    return Depth(value, mix(first.way, second.way, share));
}

fn turned(first: vec2<f32>, second: vec2<f32>) -> vec2<f32> {
    return vec2<f32>(
        first.x * second.x - first.y * second.y,
        first.y * second.x + first.x * second.y,
    );
}

// A disc with two, three and five waves around it.
fn lobe_depth(point: vec2<f32>, disc: vec4<f32>, waves: vec4<f32>, last: vec2<f32>) -> Depth {
    let way = point - disc.xy;
    let away = max(length(way), 0.001);
    // The angle of each wave follows from the one before, without any trigonometry.
    let one = way / away;
    let two = turned(one, one);
    let three = turned(two, one);
    let five = turned(three, two);
    let wave = dot(waves.xy, two) + dot(waves.zw, three) + dot(last, five);
    let slope = 2.0 * (waves.y * two.x - waves.x * two.y)
        + 3.0 * (waves.w * three.x - waves.z * three.y)
        + 5.0 * (last.y * five.x - last.x * five.y);
    let around = vec2<f32>(-one.y, one.x) * slope * disc.z / max(away, disc.z * 0.5);
    return Depth(disc.z * (1.0 + wave) - away, around - one);
}

// The straight outline around two discs of different sizes.
fn bridge_depth(point: vec2<f32>, line: vec4<f32>, shape: vec4<f32>) -> Depth {
    let way = line.zw;
    let slope = shape.xy;
    let start = point - line.xy;
    let end = start - way;
    let square = dot(way, way);
    let along = dot(start, way) / square;
    let across = (start.x * way.y - start.y * way.x) / square;
    let position = slope.x * along - slope.y * abs(across);
    if (position < 0.0) {
        return Depth(shape.z - length(start), -start / max(length(start), 0.001));
    }
    if (position > slope.x) {
        return Depth(shape.w - length(end), -end / max(length(end), 0.001));
    }
    let side = vec2<f32>(way.y, -way.x) * sign(across);
    let value = shape.z - slope.x * abs(across) - slope.y * along;
    return Depth(value, -(slope.x * side + slope.y * way) / square);
}

// 1 at a depth, and 0 farther away from it than its width.
fn band(depth: f32, middle: f32, width: f32) -> f32 {
    let x = (depth - middle) / width;
    let y = saturate(1.0 - x * x);
    return y * y;
}

// What falls on all bubbles, and how the page shows them.
struct Light {
    // The number of pixels per point.
    scale: f32,
    // 1 on a dark page, and 0 on a light one.
    dark: f32,
    // How far the outlines come closer to the pointer here.
    pull: f32,
    // How much light the bubbles reflect.
    reflection: f32,
    // The time for the streams of color.
    time: f32,
    // No glow ends suddenly at the edge of the page.
    border: f32,
}

// What a bubble adds to a pixel.
struct Look {
    color: vec3<f32>,
    weight: f32,
    shine: f32,
}

fn look(depth: Depth, point: vec2<f32>, bubble: u32, light: Light) -> Look {
    let d = depth.value + light.pull;
    if (d < -30.0) {
        return Look(vec3<f32>(0.0), 0.0, 0.0);
    }
    let dark = light.dark;
    let color = number(bubble);
    let second = number(bubble + 1u);
    let turn = number(bubble + 2u);
    let opacity = color.w;
    let emphasis = second.w;
    let seed = turn.z;

    // Slow streams of a second color, like in a soap bubble.
    var flow = point / 105.0 + vec2<f32>(seed * 3.1, seed * 1.7);
    flow += 0.6 * sin(flow.yx * 1.6 + light.time * 0.16 + seed);
    flow += 0.6 * sin(flow.yx * 1.6 + light.time * 0.16 + seed + 1.9);
    let stream = 0.5 + 0.5 * sin(flow.x + flow.y);
    let edge = 1.0 - saturate(d / 34.0);
    var body = mix(color.rgb, second.rgb, stream * (0.20 + 0.25 * edge));
    var weight = mix(0.13, 0.18, dark) + 0.12 * emphasis + 0.04 * stream;
    var shine = 0.0;

    if (edge > 0.0) {
        let pixel = 0.7 / light.scale;
        let inside = smoothstep(-pixel, pixel, d);
        let facing = -dot(depth.way, turn.xy) / max(length(depth.way), 0.001);
        let rim = edge * edge * edge
            * (mix(0.12, 0.14, dark) + 0.05 * light.reflection + 0.16 * emphasis);
        // The far side of a glass ball collects the light.
        let back = saturate(-facing) * edge * edge * (0.08 + 0.11 * dark) * light.reflection;
        let line = band(d, 0.9, 2.0) * (0.34 + 0.26 * emphasis);
        var glow = 1.0 + min(d, 0.0) / 30.0;
        glow *= glow * glow * (1.0 - inside)
            * (mix(0.05, 0.07, dark) * light.reflection + 0.14 * emphasis);
        weight = inside * (weight + rim + back + line) + glow * light.border;
        body = mix(body, vec3<f32>(1.0), saturate(back + line * 0.5) * 0.25 * dark);
        let mirror = band(d, 2.4, 2.9) * smoothstep(0.35, 1.0, facing) * 0.32
            + band(d, 9.0, 9.0) * smoothstep(0.6, 1.0, facing) * 0.08;
        shine = inside * mirror * mix(0.9, 0.62, dark) * light.reflection * opacity;
    }
    weight = saturate(weight) * opacity;
    return Look(body * weight, weight, shine);
}

// Hides the steps between similar colors.
fn grain(pixel: vec2<f32>) -> f32 {
    let noise = fract(52.9829189 * fract(dot(pixel, vec2<f32>(0.06711056, 0.00583715))));
    return (noise - 0.5) / 255.0;
}

fn draw(place: vec2<f32>, first: u32) -> vec4<f32> {
    let page = number(first);
    let setting = number(first + 1u);
    let now = number(first + 2u);
    let scale = setting.x;

    let point = place / scale;
    let to_pointer = page.zw - point;
    let closeness = 1.0 / (1.0 + dot(to_pointer, to_pointer) / 2700.0);
    let space = min(point, page.xy - point);
    let light = Light(
        scale,
        setting.y,
        setting.z * closeness * closeness,
        setting.w,
        now.x,
        smoothstep(0.0, 16.0, min(space.x, space.y)),
    );
    let pixel = 0.7 / scale;

    // Where bubbles overlap, their colors mix evenly, no matter which one comes first.
    var colors = vec3<f32>(0.0);
    var weights = 0.0;
    var clear = 1.0;
    var shine = 0.0;
    var next = first + 3u;
    for (var count = 0.0; count < now.y; count += 1.0) {
        let bubble = next;
        let counts = number(bubble + 4u);
        var lobe = bubble + 5u;
        let bridges = lobe + 3u * u32(counts.x);
        let covers = bridges + 2u * u32(counts.y);
        next = covers + 3u * u32(counts.z);
        let frame = number(bubble + 3u);
        if (any(point < frame.xy) || any(point > frame.zw)) {
            continue;
        }
        var depth = Depth(-1000.0, vec2<f32>(0.0));
        for (; lobe < bridges; lobe += 3u) {
            let part = lobe_depth(point, number(lobe), number(lobe + 1u), number(lobe + 2u).xy);
            depth = joined(depth, part);
        }
        // Narrow bridges go behind other bubbles. This is the bubble with all of them that are not hidden
        // completely.
        var whole = depth;
        var visible = 1.0;
        var cover = covers;
        for (var bridge = bridges; bridge < covers; bridge += 2u) {
            var hidden = 0.0;
            for (; cover < next; cover += 3u) {
                let end = number(cover + 2u);
                if (bridges + 2u * u32(end.z) != bridge) {
                    break;
                }
                let front = lobe_depth(point, number(cover), number(cover + 1u), end.xy);
                hidden = max(hidden, smoothstep(-pixel, pixel, front.value) * end.w);
            }
            if (hidden < 1.0) {
                let part = bridge_depth(point, number(bridge), number(bridge + 1u));
                whole = joined(whole, part);
                if (hidden > 0.0) {
                    visible = min(visible, 1.0 - hidden);
                } else {
                    depth = joined(depth, part);
                }
            }
        }
        var result = look(whole, point, bubble, light);
        if (visible < 1.0) {
            let rest = look(depth, point, bubble, light);
            result.color = mix(rest.color, result.color, visible);
            result.weight = mix(rest.weight, result.weight, visible);
            result.shine = mix(rest.shine, result.shine, visible);
        }
        colors += result.color;
        weights += result.weight;
        clear *= 1.0 - result.weight;
        shine = max(shine, result.shine);
    }
    if (weights <= 0.0) {
        return vec4<f32>(0.0);
    }
    let alpha = 1.0 - clear;
    let mixed = colors / weights * alpha * (1.0 - shine) + shine;
    let covered = alpha + shine * (1.0 - alpha);
    return vec4<f32>(saturate(mixed + grain(place) * covered), covered);
}
