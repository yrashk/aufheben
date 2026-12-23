#pragma once
// Included by hegel.h inside hegel. The recursive draw owns its budget,
// including the choices and empirical branch counts from earlier attempts.
namespace generators {
struct RecursiveParams {
    uint64_t max_depth = 32;
    uint64_t max_leaves = 100;
};
}
namespace detail {
struct RetryTree {};
class TreeBudget {
    TestCase& tc;
    generators::RecursiveParams limits;
    uint64_t target=1, leaves=0, children=0, branches=0;
    unsigned attempts=0, reprices=0;
    double initial;
    std::vector<size_t> open;
    uint64_t effective() const { return std::max(uint64_t(1),target>>attempts); }
    double arity() const { return (0.5+children)/(0.25+branches); }
    double price(bool tail=false) const {
        double k = std::max(1.,arity()+attempts);
        double n = tail ? 2. : std::clamp(effective(),uint64_t(2),uint64_t(1)<<32);
        return std::min(.95,(n-1)/(n*k-1));
    }
    struct Profile { size_t boundary; double middle, reachable; };
    Profile profile(double tail) const {
        if (!limits.max_depth) return {0,tail,1};
        auto level = [&](double x){return (1-.95)+.95*arity()*x;};
        double goal = effective();
        double lo = (1-tail)/(1-tail*arity()), hi=level(lo);
        size_t n=0;
        while (hi<goal && n<std::min(limits.max_depth,uint64_t(4096))) {
            auto next=level(hi);
            if (next-hi<1e-9) break;
            lo=hi;
            hi=next;
            ++n;
        }
        if (hi<=goal) return {n,.95,hi};
        if (lo>=goal) return {n,tail,lo};
        return {n,tail+(.95-tail)*((goal-lo)/(hi-lo)),goal};
    }
    void close(size_t depth) {
        while (open.size()>depth) {
            children+=open.back();
            open.pop_back();
            ++branches;
        }
    }
    uint64_t uniform_target() {
        const uint64_t limit=limits.max_leaves, n=limit-1;
        uint64_t x=2;
        if (tc.tape && (!tc.source || tc.nodes.size()<tc.tape->size())) {
            tc.check_remaining();
            auto v=std::get_if<Wide>(&(*tc.tape)[tc.nodes.size()]);
            if (v && *v>=2 && *v<=limit) x=uint64_t(*v);
            else if (tc.source) x=std::min(uint64_t(3),limit);
            else throw std::invalid_argument("invalid recursive target");
        } else if (tc.stream) {
            UWide product=UWide(tc.stream->word())*n;
            uint64_t low=product;
            x+=uint64_t(product>>64);
            if (low > -n && low+uint64_t((UWide(tc.stream->word())*n)>>64)<low) ++x;
        }
        tc.nodes.emplace_back(IntegerChoice{2,Wide(limit),Wide(x)});
        tc.primitive("int");
        return x;
    }
    // Forced tree markers occupy a position even when the tape ends or
    // carries a stale choice there. The next lookup uses nodes.size().
    bool forced_stop(double p) {
        tc.nodes.emplace_back(BooleanChoice{p,false,true});
        tc.primitive("bool");
        return false;
    }
public:
    TreeBudget(TestCase& c,generators::RecursiveParams p) : tc(c),limits(p) {
        if (p.max_leaves>=2 && tc.draw(generators::weighted_booleans(.75))) target=uniform_target();
        initial=price();
    }
    bool branch(size_t depth) {
        close(depth);
        if (!open.empty()) ++open.back();
        double q=0;
        if (depth<limits.max_depth) {
            if (effective()==1) q=price();
            else {
                double tail=price(true);
                auto [boundary,middle,reachable]=profile(tail);
                q=depth<boundary ? .95 : depth==boundary ? middle : tail;
            }
        }
        if (q == 0 ? forced_stop(q) : tc.draw(generators::weighted_booleans(q))) {
            open.push_back(0);
            return true;
        }
        if (leaves>=limits.max_leaves) throw RetryTree{};
        ++leaves;
        return false;
    }
    void finish() {
        close(0);
        auto goal=effective();
        bool retry=goal==1 ? price()-initial>.05 :
                   leaves*2<goal && goal<=2*profile(0.).reachable;
        // The end decision is observed like a Boolean but consumes no
        // random word. After two repricings it is forced false.
        if (reprices>=2) {
            retry=forced_stop(.5);
        } else if (tc.tape && (!tc.source || tc.nodes.size()<tc.tape->size())) {
            retry=tc.boolean(.5,std::nullopt,false);
        } else {
            retry=retry && tc.stream.has_value();
            tc.nodes.emplace_back(BooleanChoice{.5,retry,false});
            tc.primitive("bool");
        }
        if (retry) {
            ++reprices;
            throw RetryTree{};
        }
    }
    void retry() {
        open.clear();
        leaves=0;
        if (++attempts>=9) throw Rejected{};
        initial=price();
    }
};
}
namespace generators {
template<class G,class F>
auto recursive(G leaf,F branch,RecursiveParams p={}) {
    if (!p.max_leaves) throw std::invalid_argument("empty leaf budget");
    using T=decltype(std::declval<TestCase&>().draw(leaf));
    return Labeled<T>{"tree",[leaf,branch,p](TestCase& tc) {
        detail::TreeBudget budget(tc,p);
        using Draw=std::function<T(size_t)>;
        auto subtree=std::make_shared<Draw>();
        *subtree=[&,weak=std::weak_ptr<Draw>(subtree)](size_t depth)->T {
            if (!budget.branch(depth)) return tc.draw(leaf);
            Labeled<T> child{"tree",[weak,depth](TestCase&) {
                auto draw=weak.lock();
                if (!draw) throw std::logic_error("recursive draw outside its owning case");
                return (*draw)(depth+1);
            }};
            return tc.draw(std::invoke(branch,child));
        };
        for (;;) {
            try {
                T result=(*subtree)(0);
                budget.finish();
                return result;
            } catch (const detail::RetryTree&) { budget.retry(); }
        }
    }};
}
}
