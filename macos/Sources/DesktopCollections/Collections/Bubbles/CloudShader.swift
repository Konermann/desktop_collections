/// How bubbles look: like drops of colored glass, with a light that turns to the pointer.
///
/// The app compiles this itself, because the command line tools of macOS have no compiler for it. The Linux app has
/// the same functions in `bubbles.wgsl`.
enum CloudShader {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    /// What is the same for all bubbles. `CloudRenderer` fills it.
    struct Page {
        float2 size;
        float2 pointer;
        float scale;
        float dark;
        float pull;
        float shine;
        float time;
        uint bubbleCount;
        float2 unused;
    };

    struct Corner {
        float4 position [[position]];
        float2 point;
    };

    /// One triangle that covers the whole page.
    vertex Corner cloudVertex(uint index [[vertex_id]], constant Page& page [[buffer(0)]]) {
        float2 corner = float2((index << 1) & 2, index & 2);
        return { float4(corner * float2(2, -2) + float2(-1, 1), 0, 1), corner * page.size };
    }

    /// How far a point is inside, and the direction in which it gets deeper.
    struct Depth {
        float value;
        float2 way;
    };

    /// The larger one of two depths, but without an edge where they meet.
    static Depth joined(Depth first, Depth second) {
        const float joint = 30;
        float near = max(joint - abs(first.value - second.value), 0.0) / joint;
        float share = first.value > second.value ? near * 0.5 : 1 - near * 0.5;
        return { max(first.value, second.value) + near * near * joint * 0.25, mix(first.way, second.way, share) };
    }

    static float2 turned(float2 first, float2 second) {
        return float2(first.x * second.x - first.y * second.y, first.y * second.x + first.x * second.y);
    }

    /// A disc with two, three and five waves around it.
    static Depth lobeDepth(float2 point, float4 disc, float4 waves, float2 last) {
        float2 way = point - disc.xy;
        float distance = max(length(way), 0.001);
        // The angle of each wave follows from the one before, without any trigonometry.
        float2 one = way / distance, two = turned(one, one), three = turned(two, one), five = turned(three, two);
        float wave = dot(waves.xy, two) + dot(waves.zw, three) + dot(last, five);
        float slope = 2 * (waves.y * two.x - waves.x * two.y) + 3 * (waves.w * three.x - waves.z * three.y) +
            5 * (last.y * five.x - last.x * five.y);
        float2 around = float2(-one.y, one.x) * slope * disc.z / max(distance, disc.z * 0.5);
        return { disc.z * (1 + wave) - distance, around - one };
    }

    /// The straight outline around two discs of different sizes.
    static Depth bridgeDepth(float2 point, float4 line, float4 shape) {
        float2 way = line.zw, from = point - line.xy, to = from - way, slope = shape.xy;
        float square = dot(way, way), along = dot(from, way) / square, across = (from.x * way.y - from.y * way.x) / square;
        float position = slope.x * along - slope.y * abs(across);
        if (position < 0) {
            return { shape.z - length(from), -from / max(length(from), 0.001) };
        }
        if (position > slope.x) {
            return { shape.w - length(to), -to / max(length(to), 0.001) };
        }
        float2 side = float2(way.y, -way.x) * sign(across);
        return { shape.z - slope.x * abs(across) - slope.y * along, -(slope.x * side + slope.y * way) / square };
    }

    /// 1 at a depth, and 0 farther away from it than its width.
    static float band(float depth, float middle, float width) {
        float x = (depth - middle) / width;
        float y = saturate(1 - x * x);
        return y * y;
    }

    /// What a bubble adds to a pixel.
    struct Look {
        float3 color;
        float weight;
        float shine;
    };

    static Look look(Depth depth, float2 point, constant float4* bubble, constant Page& page, float near, float border) {
        float d = depth.value + page.pull * near, dark = page.dark;
        if (d < -30) {
            return { float3(0), 0, 0 };
        }
        float opacity = bubble[0].w, emphasis = bubble[1].w, seed = bubble[2].z, shine = 0;

        // Slow streams of a second color, like in a soap bubble.
        float2 flow = point / 105 + float2(seed * 3.1, seed * 1.7);
        flow += 0.6 * sin(flow.yx * 1.6 + page.time * 0.16 + seed);
        flow += 0.6 * sin(flow.yx * 1.6 + page.time * 0.16 + seed + 1.9);
        float stream = 0.5 + 0.5 * sin(flow.x + flow.y);
        float edge = 1 - saturate(d / 34);
        float3 body = mix(bubble[0].rgb, bubble[1].rgb, stream * (0.20 + 0.25 * edge));
        float weight = mix(0.13, 0.18, dark) + 0.12 * emphasis + 0.04 * stream;

        if (edge > 0) {
            float pixel = 0.7 / page.scale, inside = smoothstep(-pixel, pixel, d);
            float facing = -dot(depth.way, bubble[2].xy) / max(length(depth.way), 0.001);
            float rim = edge * edge * edge * (mix(0.12, 0.14, dark) + 0.05 * page.shine + 0.16 * emphasis);
            // The far side of a glass ball collects the light.
            float back = saturate(-facing) * edge * edge * (0.08 + 0.11 * dark) * page.shine;
            float line = band(d, 0.9, 2.0) * (0.34 + 0.26 * emphasis);
            float glow = 1 + min(d, 0.0) / 30;
            glow *= glow * glow * (1 - inside) * (mix(0.05, 0.07, dark) * page.shine + 0.14 * emphasis) * border;
            weight = inside * (weight + rim + back + line) + glow;
            body = mix(body, float3(1), saturate(back + line * 0.5) * 0.25 * dark);
            float mirror = band(d, 2.4, 2.9) * smoothstep(0.35, 1.0, facing) * 0.32 +
                band(d, 9, 9) * smoothstep(0.6, 1.0, facing) * 0.08;
            shine = inside * mirror * mix(0.9, 0.62, dark) * page.shine * opacity;
        }
        weight = saturate(weight) * opacity;
        return { body * weight, weight, shine };
    }

    /// Hides the steps between similar colors.
    static float grain(float2 pixel) {
        return (fract(52.9829189 * fract(dot(pixel, float2(0.06711056, 0.00583715)))) - 0.5) / 255;
    }

    fragment float4 cloudFragment(
        Corner corner [[stage_in]], constant Page& page [[buffer(0)]], constant float4* numbers [[buffer(1)]]
    ) {
        float2 point = corner.point, toPointer = page.pointer - point;
        float near = 1 / (1 + dot(toPointer, toPointer) / 2700), pixel = 0.7 / page.scale;
        near *= near;
        // No glow ends suddenly at the edge of the page.
        float2 space = min(point, page.size - point);
        float border = smoothstep(0, 16, min(space.x, space.y));

        // Where bubbles overlap, their colors mix evenly, no matter which one comes first.
        float3 colors = 0;
        float weights = 0, clear = 1, shine = 0;
        constant float4* next = numbers;
        for (uint count = 0; count < page.bubbleCount; count++) {
            constant float4* bubble = next;
            constant float4* lobe = bubble + 5;
            constant float4* bridge = lobe + uint(bubble[4].x) * 3;
            constant float4* cover = bridge + uint(bubble[4].y) * 2;
            constant float4* bridges = bridge;
            constant float4* covers = cover;
            next = cover + uint(bubble[4].z) * 3;
            if (any(point < bubble[3].xy) || any(point > bubble[3].zw)) {
                continue;
            }
            Depth depth = { -1000, float2(0) };
            for (; lobe < bridge; lobe += 3) {
                depth = joined(depth, lobeDepth(point, lobe[0], lobe[1], lobe[2].xy));
            }
            // Narrow bridges go behind other bubbles. This is the bubble with all of them that are not hidden completely.
            Depth whole = depth;
            float visible = 1;
            for (; bridge < covers; bridge += 2) {
                float hidden = 0;
                for (; cover < next && bridges + uint(cover[2].z) * 2 == bridge; cover += 3) {
                    float inside = smoothstep(-pixel, pixel, lobeDepth(point, cover[0], cover[1], cover[2].xy).value);
                    hidden = max(hidden, inside * cover[2].w);
                }
                if (hidden < 1) {
                    Depth part = bridgeDepth(point, bridge[0], bridge[1]);
                    whole = joined(whole, part);
                    if (hidden > 0) {
                        visible = min(visible, 1 - hidden);
                    } else {
                        depth = joined(depth, part);
                    }
                }
            }
            Look result = look(whole, point, bubble, page, near, border);
            if (visible < 1) {
                Look rest = look(depth, point, bubble, page, near, border);
                result.color = mix(rest.color, result.color, visible);
                result.weight = mix(rest.weight, result.weight, visible);
                result.shine = mix(rest.shine, result.shine, visible);
            }
            colors += result.color;
            weights += result.weight;
            clear *= 1 - result.weight;
            shine = max(shine, result.shine);
        }
        if (weights <= 0) {
            return float4(0);
        }
        float alpha = 1 - clear;
        float3 color = colors / weights * alpha * (1 - shine) + shine;
        alpha += shine * (1 - alpha);
        return float4(saturate(color + grain(corner.position.xy) * alpha), alpha);
    }
    """
}
