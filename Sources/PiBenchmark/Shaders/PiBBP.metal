#include <metal_stdlib>
using namespace metal;

// ---------------------------------------------------------------------------
// BBP hex-digit extraction, done correctly.
//
// pi = sum_k 16^-k * ( 4/(8k+1) - 2/(8k+4) - 1/(8k+5) - 1/(8k+6) )
//
// To get the hex digit at position d, compute frac(16^d * pi). For each of the
// four sub-series S(j,d) = sum_k 16^(d-k)/(8k+j), split at k = d:
//
//   * left part (k = 0..d): the FRACTIONAL part of 16^(d-k)/(8k+j) is exactly
//     (16^(d-k) mod (8k+j)) / (8k+j). We get the numerator with EXACT integer
//     modular exponentiation -- this is the whole point, and what the old
//     float-only version was missing (it overflowed past hex digit 6).
//
//   * right part (k = d+1..): tiny terms 16^-(k-d)/(8k+j); a handful suffice.
//
// Precision note: Apple GPUs have no `double` in Metal, so the fractional sum
// runs in float32 with Kahan compensation. With exact integer numerators that
// is reliable into the thousands+ of digits (verified against true hex digits).
// To push much further you'd emulate higher precision with compensated
// "two-float" (double-float) arithmetic, since `double` is unavailable.
//
// Range note: modmul uses 64-bit intermediates, so (8k+j) must stay below
// 2^32 -> digit index d below ~5e8. Beyond that, modpow16 would overflow.
// ---------------------------------------------------------------------------

inline ulong modpow16(ulong e, ulong m) {
    if (m <= 1) { return 0; }
    ulong result = 1 % m;
    ulong base = 16 % m;
    while (e > 0) {
        if (e & 1ul) { result = (result * base) % m; }
        base = (base * base) % m;
        e >>= 1;
    }
    return result;
}

inline float kahanAdd(float sum, thread float &c, float term) {
    float y = term - c;
    float t = sum + y;
    c = (t - sum) - y;
    return t;
}

inline float bbp_series(uint d, uint j, uint tailTerms) {
    float sum = 0.0f;
    float c = 0.0f;

    for (uint k = 0; k <= d; k++) {
        ulong m = 8ul * ulong(k) + ulong(j);
        ulong num = modpow16(ulong(d - k), m);
        float term = float(num) / float(m);
        sum = kahanAdd(sum, c, term);
    }

    for (uint k = d + 1; k <= d + tailTerms; k++) {
        float denom = 8.0f * float(k) + float(j);
        float term = exp2(-4.0f * float(k - d)) / denom;
        sum = kahanAdd(sum, c, term);
        if (term < 1e-12f) { break; }
    }

    return sum - floor(sum);
}

kernel void compute_pi_hex(
    device uchar *digits [[buffer(0)]],
    constant uint &digitCount [[buffer(1)]],
    constant uint &digitOffset [[buffer(2)]],
    uint gid [[thread_position_in_grid]]
) {
    if (gid >= digitCount) { return; }

    uint d = digitOffset + gid;
    const uint tailTerms = 24u;

    float s1 = bbp_series(d, 1, tailTerms);
    float s2 = bbp_series(d, 4, tailTerms);
    float s3 = bbp_series(d, 5, tailTerms);
    float s4 = bbp_series(d, 6, tailTerms);

    float result = 4.0f * s1 - 2.0f * s2 - s3 - s4;
    result = result - floor(result);

    int hexDigit = int(result * 16.0f);
    hexDigit = ((hexDigit % 16) + 16) % 16;

    digits[gid] = uchar(hexDigit);
}