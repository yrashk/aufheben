#pragma once
// Included inside hegel after the random stream and Generator are defined.
struct FloatChoice {
    double lo, hi, smallest, value;
    bool nan, infinity;
    bool valid(double x) const {
        if (std::isnan(x)) return nan;
        if ((!infinity && std::isinf(x)) || x < lo || x > hi) return false;
        if (!x) return std::signbit(x) ? std::bit_cast<uint64_t>(lo) != 0 : !std::signbit(hi);
        return std::abs(x) >= smallest;
    }
};

template<std::floating_point T> class Generator<T> {
public:
    FloatChoice spec;
    template<class F> auto map(F f) const {
        return Mapped<Generator,F>{*this,std::move(f)};
    }
};

namespace generators {
template<class T> struct FloatsParams {
    std::optional<T> min_value={}, max_value={}, min_value_exclusive={}, max_value_exclusive={};
    std::optional<bool> allow_nan={}, allow_infinity={}, allow_subnormal={};
};

template<std::floating_point T = double>
Generator<T> floats(FloatsParams<T> p = {}) {
    static_assert(sizeof(T)==4 || sizeof(T)==8);
    using L = std::numeric_limits<T>;
    if ((p.min_value && p.min_value_exclusive) || (p.max_value && p.max_value_exclusive))
        throw std::invalid_argument("duplicate float bound");
    bool low = p.min_value || p.min_value_exclusive, high = p.max_value || p.max_value_exclusive;
    bool nan = p.allow_nan.value_or(!low && !high), inf = p.allow_infinity.value_or(!low || !high);
    T limit = inf ? L::infinity() : L::max();
    T a = p.min_value.value_or(-limit), b = p.max_value.value_or(limit);
    if (p.min_value_exclusive) a = std::nextafter(*p.min_value_exclusive,L::infinity());
    if (p.max_value_exclusive) b = std::nextafter(*p.max_value_exclusive,-L::infinity());
    bool admits = a < L::min() && b > -L::min();
    bool sub = p.allow_subnormal.value_or(admits);
    if (!(a <= b) || (a == 0 && b == 0 && !std::signbit(a) && std::signbit(b)) ||
         (nan && (low || high)) || (inf && low && high) || (sub && !admits) ||
        (!sub && (a > 0 || b < 0) && a > -L::min() && b < L::min()))
        throw std::invalid_argument("invalid float constraints");
    return {{a,b,sub ? L::denorm_min() : L::min(),0,nan,inf}};
}
}

namespace detail {
constexpr uint64_t fraction_mask = (uint64_t(1)<<52)-1;
inline double simple_float(FloatChoice spec) {
    if (spec.valid(0.)) return 0.;
    if (spec.valid(-0.)) return -0.;
    bool neg = spec.hi < 0;
    double a = std::max(spec.smallest,neg ? -spec.hi : spec.lo), b = neg ? -spec.lo : spec.hi;
    double x = std::ceil(a);
    if (x > b) {
        auto l = std::bit_cast<uint64_t>(a), h = std::bit_cast<uint64_t>(b);
        while ((h & fraction_mask) && (h & (h-1)) >= l) h &= h-1;
        x = std::bit_cast<double>(h);
    }
    return neg ? -x : x;
}

template<class T> struct FloatSampler {
    Stream& r;
    FloatChoice spec;
    using Result = std::optional<double>;
    using Bits = std::conditional_t<sizeof(T)==4,uint32_t,uint64_t>;
    static constexpr int m = std::numeric_limits<T>::digits-1;
    static constexpr int e = std::numeric_limits<T>::max_exponent-1;
    static constexpr double largest = std::numeric_limits<T>::max();
    static constexpr double max64 = std::numeric_limits<double>::max();
    static constexpr double inf = std::numeric_limits<double>::infinity();
    static uint64_t repr(T x) { return std::bit_cast<Bits>(x); }
    static double real(uint64_t x) { return std::bit_cast<T>(Bits(x)); }
    bool flip() { return r.word()>>63; }
    uint64_t between(uint64_t l,uint64_t h) {
        uint64_t n = h-l+1;
        UWide product = UWide(r.word())*n;
        uint64_t low = product, high = product>>64;
        if (low > -n && low + uint64_t((UWide(r.word())*n)>>64) < low) ++high;
        return l+high;
    }
    Result pick(std::initializer_list<double> xs) {
        std::vector<uint64_t> pool;
        for (auto x : xs) {
            auto bits = std::bit_cast<uint64_t>(x);
            if (spec.valid(x) && std::find(pool.begin(),pool.end(),bits)==pool.end()) pool.push_back(bits);
        }
        if (pool.empty()) return {};
        return std::bit_cast<double>(pool[r.index(pool.size())]);
    }
    template<class F> Result signed_sample(F f) {
        bool first = flip();
        for (bool neg : {first,!first}) {
            auto a = std::max(spec.smallest,neg ? -spec.hi : spec.lo);
            auto b = std::min(max64,neg ? -spec.lo : spec.hi);
            if (a <= b) if (auto x = f(a,b)) return neg ? -*x : *x;
        }
        return {};
    }
    Result band(double start,double end) {
        return signed_sample([&](double a,double b)->Result {
            auto l = std::bit_cast<uint64_t>(std::max(a,start));
            auto h = std::bit_cast<uint64_t>(std::min(b,end));
            if (l>h) return {};
            auto base = between(l>>52,h>>52)<<52;
            return std::bit_cast<double>(between(std::max(l,base),std::min(h,base+fraction_mask)));
        });
    }
    Result integral(bool half) {
        return signed_sample([&](double a,double b)->Result {
            double shift = half ? .5 : 0;
            double left = std::max(half ? 0. : 1.,std::ceil(a-shift));
            double right = std::min(half ? std::ldexp(1.,m)-1 : std::ldexp(1.,m+1),std::floor(b-shift));
            if (left>right) return {};
            uint64_t l=left,h=right;
            auto k = std::bit_width(l)+r.index(std::bit_width(h)-std::bit_width(l)+1);
            uint64_t v = uint64_t(1)<<k;
            return between(std::max(l,v>>1),std::min(h,v-1))+shift;
        });
    }
    Result boundary(bool one) {
        return signed_sample([&](double a,double b)->Result {
            auto l = repr(a), h = repr(std::min(b,largest));
            if (one) {
                auto center = repr(1), span = uint64_t(1)<<(m-1-r.index(m));
                std::pair<uint64_t,uint64_t> sides[] = {{center,center+span-1},{center-2*span+1,center-1}};
                if (flip()) std::swap(sides[0],sides[1]);
                for (auto [low,high] : sides) {
                    auto x = std::max(l,low), y = std::min(h,high);
                    if (x<=y) return real(between(x,y));
                }
            } else {
                auto first = std::max(uint64_t(1),(l+(uint64_t(1)<<m)-1)>>m);
                if (first <= h>>m) {
                    auto v = between(first,h>>m)<<m;
                    if (flip() && v>l) --v;
                    return real(v);
                }
            }
            return {};
        });
    }
    Result fraction() {
        uint64_t q,n,div;
        if (flip()) {
            q = 10;
            for (auto i=r.index(8);i;--i) q*=10;
            n = between(1,100*q);
            div = 5;
        } else {
            q = 2*between(1,500)+1;
            n = between(1,300);
            div = q;
        }
        if (!(n%div)) ++n;
        double x = double(n)/q;
        if (flip()) x=-x;
        if (spec.valid(x)) return x;
        if (spec.valid(-x)) return -x;
        if (!std::isfinite(spec.hi-spec.lo)) return {};
        auto d = 2*between(1,500)+1;
        return spec.lo+(spec.hi-spec.lo)*(double(between(1,d-1))/d);
    }
    Result category(size_t i) {
        double a=spec.lo,b=spec.hi;
        double normal=std::numeric_limits<T>::min(), tiny=std::numeric_limits<T>::denorm_min();
        switch (i) {
        case 0: {
            auto neighbor = [](T x) {
                if (sizeof(T)==8 && x==0 && std::signbit(x)) return T(0);
                return std::nextafter(x,T(inf));
            };
            return pick({a,b,neighbor(a),a+1,b-1,-neighbor(-b)});
        }
        case 1: return band(normal,std::nextafter(.1,0.));
        case 2: return band(tiny,normal-tiny);
        case 3: return boundary(true);
        case 4: case 5: return integral(i==5);
        case 6: return band(std::ldexp(1.,e),largest);
        case 7: case 8: {
            int k = i==7 ? (1+e)/2 : (1-e)/2;
            return band(std::ldexp(1.,k-(i==7 ? 1 : 2)),std::nextafter(std::ldexp(1.,k+1),0.));
        }
        case 9: {
            if (!spec.nan) return {};
            auto sign = r.word() & (uint64_t(1)<<63);
            auto payload = flip() ? uint64_t(1)<<51 : between(1,fraction_mask);
            return std::bit_cast<double>(sign | 0x7ff0000000000000ULL | payload);
        }
        case 10: return pick({inf,-inf});
        case 11: return pick({largest,-largest});
        case 12: return pick({std::ldexp(1.,m+1),-std::ldexp(1.,m+1)});
        case 13: return pick({0.,-0.});
        case 14: return boundary(false);
        case 15: return fraction();
        default: return {};
        }
    }
    double sample() {
        auto u = r.unit();
        double total = 0;
        for (size_t i=0;i<r.float_weights.size();++i) {
            total += r.float_weights[i];
            if (u < total) {
                if (auto x=category(i); x && spec.valid(*x)) return *x;
                break;
            }
        }
        if (flip()) if (auto x=band(spec.smallest,max64)) return *x;
        auto t=r.unit();
        auto x=std::max(spec.lo,-max64)*(1-t)+std::min(spec.hi,max64)*t;
        return spec.valid(x) ? x : simple_float(spec);
    }
};

inline double float_callback(FloatChoice spec, bool narrow) {
    double x = spec.value;
    if (!narrow || !std::isfinite(x)) return x;
    if (std::abs(x) >= 0x1.ffffffp127) {
        double limit=std::numeric_limits<float>::max();
        auto a=std::max(spec.lo,-limit),b=std::min(spec.hi,limit);
        // Round before cancellation even when contraction is enabled.
        volatile double scaled = (b-a)*(double(std::bit_cast<uint64_t>(x)&fraction_mask)/fraction_mask);
        x = a+scaled;
        if (x != 0 && std::abs(x) < spec.smallest)
            x = spec.smallest > b ? -spec.smallest : spec.smallest;
        // Equality takes the endpoint's zero sign.
        if (x <= a) x = a;
        if (x >= b) x = b;
    }
    return float(x);
}
}
