// 03 PIXEL SORT, part 2 — the sort itself.
//
// Rank selection by scatter. Each pixel counts how many pixels in its block are
// darker than itself and writes ITSELF to that index. Ties break on x, so the
// map is a strict permutation: every destination in a block receives exactly one
// pixel, nothing is invented and nothing is lost. The block comes out in
// brightness order, which is what sorting means.
//
// Why scatter and not gather: gathering would need the k-th order statistic at
// each destination, and finding that by counting is quadratic in the block. The
// rank of the pixel you already have is linear, and the UAV can write anywhere.
//
// Why a fixed block grid and not runs walked from the mask: a walk has to be
// capped, and two members of a run longer than the cap see different windows,
// disagree about where the run starts, and collide. A fixed grid is agreed by
// construction, free to find, and gives the hard edges the look is known for.
//
// HALF SCALE: extents from GetDimensions, not from _Resolution.

RWTexture2D<float4> OutputUAV : register(u0);
StructuredBuffer<float4> St : register(t1);

static const float3 LUMA = float3(0.2126, 0.7152, 0.0722);

// 8x8 like every other pass: the dispatch is sized for that group shape, and a
// 64x1 group here covered only one row in eight - the wall came out as a strip
// of sorted pixels with black below it.
[numthreads(8, 8, 1)]
void main(uint3 DTid : SV_DispatchThreadID) {
    uint W, H;
    OutputUAV.GetDimensions(W, H);
    uint2 pix = DTid.xy;
    if (pix.x >= W || pix.y >= H) return;

    int x = (int)pix.x;
    int y = (int)pix.y;

    float4 mine = _Tex0.Load(int3(x, y, 0));
    float  myL  = dot(mine.rgb, LUMA);

    int blk = (int)clamp(floor(block_len), 4.0, 160.0);

    // Per-row grid offset, so block edges do not stack into a column structure.
    // The snare shifts every row's grid at once, which re-cuts every streak on
    // the hit - the sort itself is instantaneous, so that reads as the whole
    // wall re-shuffling.
    float rowH  = frac(sin((float)y * 78.233) * 43758.5453);
    int   off   = (int)(frac(rowH * jitter + snare_roll * snare) * (float)blk);

    int start = ((x + off) / blk) * blk - off;
    int endEx = min(start + blk, (int)W);
    start     = max(start, 0);

    // Does this block get sorted at all? One sample decides for the whole block,
    // taken at a fixed position inside it so every member agrees.
    int   probe = clamp((start + endEx) / 2, 0, (int)W - 1);
    float probeL = dot(_Tex0.Load(int3(probe, y, 0)).rgb, LUMA);
    float thr    = saturate(threshold - bass_thresh * bass);

    if (probeL < thr) {
        OutputUAV[pix] = mine;                 // untouched: the intact field
        return;
    }

    // Rank: how many in the block are darker, ties broken by x.
    int rank = 0;
    for (int i = start; i < endEx; ++i) {
        if (i == x) continue;
        float l = dot(_Tex0.Load(int3(i, y, 0)).rgb, LUMA);
        if (l < myL || (l == myL && i < x)) rank++;
    }

    int dst = (descending > 0) ? (endEx - 1 - rank) : (start + rank);
    dst = clamp(dst, start, endEx - 1);

    OutputUAV[uint2((uint)dst, pix.y)] = mine;
}
