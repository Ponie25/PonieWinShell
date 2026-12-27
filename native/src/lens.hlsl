// Everything is in pixels of the screen. `area` is what gets painted, `box` the glass (left, top,
// width, height). `unit` is how many pixels a point has. The rest is explained at `Look`.
cbuffer Numbers : register(b0) {
    float4 area;
    float4 box;
    float2 size;
    float radius;
    float power;
    float2 light;
    float2 own;
    float2 dark;
    float shine;
    float glow;
    float colour;
    float blur;
    float tail;
    float unit;
};
Texture2D now : register(t0);
Texture2D was : register(t1);
SamplerState smooth : register(s0);

float4 corner(uint i : SV_VertexID) : SV_Position {
    float2 p = area.xy + area.zw * float2(i & 1, i >> 1);
    return float4(p / size * float2(2, -2) + float2(-1, 1), 0, 1);
}

// Leaves over only the pixels that are not what they were, to be counted.
void differ(float4 p : SV_Position) {
    float3 d = abs(now.Load(int3(p.xy, 0)).rgb - was.Load(int3(p.xy, 0)).rgb);
    clip(max(d.r, max(d.g, d.b)) - 0.002);
}

// How far outside a point is. With a `power` above 2 the corners start to bend earlier than a circle.
float edge(float2 p) {
    float2 q = abs(p - box.xy - box.zw / 2) - box.zw / 2 + radius;
    float2 m = pow(max(q, 0.0001), power);
    float d = min(max(q.x, q.y), 0) + pow(m.x + m.y, 1 / power) - radius;
    // A tip that points down from the middle of the lower edge.
    float x = (p.x - box.x - box.z / 2) / tail;
    if (tail > 0 && abs(x) < 1.6 && p.y > box.y + box.w / 2) {
        float slope = 1.5708 / 1.6 * sin(3.14159 * x / 1.6);
        float low = box.y + box.w + tail * (0.5 + 0.5 * cos(3.14159 * x / 1.6));
        d = min(d, (p.y - low) / sqrt(1 + slope * slope));
    }
    return d;
}

// Which way is out.
float2 facing(float2 p) {
    float2 slope = float2(edge(p + float2(0.5, 0)) - edge(p - float2(0.5, 0)), edge(p + float2(0, 0.5)) - edge(p - float2(0, 0.5)));
    return slope / max(length(slope), 0.001);
}

// A spiral of points is a soft blur already; the smaller pictures fill the gaps between them.
float3 soft(float2 at, float wide) {
    float level = max(log2(wide) - 0.5, 0);
    float3 c = 0;
    float all = 0;
    for (int i = 0; i < 24; i++) {
        float r = sqrt((i + 0.5) / 24) * 2;
        float w = exp(-r * r / 2);
        float turn = i * 2.399963;
        c += w * now.SampleLevel(smooth, (at + float2(cos(turn), sin(turn)) * r * wide) / size, level).rgb;
        all += w;
    }
    return c / all;
}

float4 glass(float4 p : SV_Position) : SV_Target {
    float d = -edge(p.xy);
    float2 out_ = facing(p.xy);
    // The rim is round like a quarter of a circle, so it bends hardest at its very edge.
    float bezel = min(14 * unit, min(box.z, box.w) / 2);
    float t = saturate(1 - d / bezel);
    float3 c = soft(p.xy - out_ * 78 * unit * (1 - sqrt(1 - t * t)), blur);
    float down = saturate((p.y - box.y) / box.w);
    float grey = dot(c, float3(0.299, 0.587, 0.114));
    c = lerp(light.x, light.y, down) * (grey + colour * (c - grey)) + lerp(own.x, own.y, down);
    // Light catches where the edge faces up or down: a soft glow, and a line one point wide.
    float up = out_.y * out_.y;
    c += up * (glow * exp(-max(d, 0) / (2 * unit)) + shine * saturate(d + 0.5) * saturate(unit - d + 0.5));
    return float4(saturate(c), 1);
}

// Glass that something else cuts to its shape. Without a spare part around it, it must not reach
// beyond its round corners.
float4 lens(float4 p : SV_Position) : SV_Target {
    clip(area.x < box.x ? 1 : 0.5 - edge(p.xy));
    return glass(p);
}

// Glass with its own soft edge and a thin dark line around it.
float4 card(float4 p : SV_Position) : SV_Target {
    float d = -edge(p.xy);
    float line_ = saturate(0.5 - d) * saturate(d + 0.5 * unit + 0.5);
    clip(d + 0.5 * unit + 0.5);
    float side = 1 - abs(facing(p.xy).y);
    float inside = saturate(d + 0.5);
    float black = (1 - inside) * line_ * saturate(dark.x + dark.y * side * sqrt(side));
    return float4(glass(p).rgb * inside, inside + black);
}

// The soft shadow of a box.
float4 shade(float4 p : SV_Position) : SV_Target {
    float2 in_ = 1 / (1 + exp(1.7 * (box.xy - p.xy) / blur)) - 1 / (1 + exp(1.7 * (box.xy + box.zw - p.xy) / blur));
    // So few steps of grey over such a distance would show as stripes.
    float grain = frac(52.9829 * frac(dot(p.xy, float2(0.06711, 0.00584)))) - 0.5;
    float a = light.x * in_.x * in_.y;
    return float4(0, 0, 0, saturate(a + grain * step(0.002, a) / 255));
}
