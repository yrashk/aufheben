#pragma once
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <set>
#include <numbers>
#include <vector>

namespace hegel::detail {
using Wide = __int128;
using UWide = unsigned __int128;

struct Pools {
    std::vector<Wide> special, diffuse;
    Pools() {
        std::set<Wide> a,b;
        for (Wide i = -8; i <= 8; ++i) a.insert(i);
        for (int i = 4; i <= 13; ++i) {
            Wide n = Wide(1) << i;
            a.insert({-n, 1-n, n-1, n});
        }
        for (int i : {15,31,63}) {
            Wide n = Wide(1) << i;
            a.insert({-n, n-1});
        }
        auto add = [&](Wide n) {
            for (int d : {-1,0,1}) b.insert({n+d, -n-d});
        };
        for (int i = 16; i <= 65; ++i) add(Wide(1) << i);
        Wide n = 100000;
        for (int i = 5; i <= 19; ++i, n *= 10) add(n);
        n = 1;
        for (int i = 1; i <= 20; ++i) {
            n *= i;
            if (i >= 9) add(n);
        }
        add(Wide(3258915847719004473ULL)*10);
        add(510510);
        add(6469693230LL);
        add(304250263527210LL);
        special.assign(a.begin(), a.end());
        diffuse.assign(b.begin(), b.end());
    }
};

// Positive inverse-CDF tail, SunPro reduction. See LICENSE.expm1.
inline double tail(double v) {
    const int k = int(std::nearbyint(v * 1.4426950408889634));
    double hi = v - k * 0.6931471803691238, lo = k * 1.9082149292705877e-10;
    double x = hi - lo, c = hi - x - lo, h = 0.5*x*x;
    double poly = 0;
    for (double a : {-2.0109921818362437e-7, 4.008217827329362e-6,
                     -7.936507578674879e-5, 0.0015873015872548146,
                     -0.03333333333333313, 1.0}) poly = a + h*poly;
    double t = 3 - poly*0.5*x;
    double e = x * (h*((poly-t)/(6-x*t))-c) - c - h;
    double scale = std::ldexp(1.0,k);
    if (k > 56) return (x-e+1)*scale-1;
    if (k < 20) return (x-e+(1-1/scale))*scale;
    return (x-(e+1/scale)+1)*scale;
}

// Normalization of the linear core and the log2 tails at +/-256.
inline constexpr double right = 0.6996197804195076, alpha = 1.5128493557095921,
                        beta = 0.09113995667949251, edge = 0.4544300216602538;
inline double cdf(double x) {
    if (x >= -256 && x <= 256) return edge + beta*((x+256)/512);
    double z = std::log2(1+std::abs(x))/13;
    double outer = 0.5 + (x < 0 ? -0.5 : 0.5)*(z/std::sqrt(2+z*z));
    return x < 0 ? alpha*outer : edge+beta+alpha*(outer-right);
}

inline double inverse(double u) {
    if (edge < u && u < edge+beta) return -256+512*((u-edge)/beta);
    double p = u <= edge ? u/alpha : right+(u-edge-beta)/alpha;
    double y = 13*((2*p-1)/std::sqrt(2*p*(1-p)));
    return std::copysign(tail(std::abs(y)*std::numbers::ln2),y);
}
} // namespace hegel::detail
