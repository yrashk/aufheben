#pragma once
// Short V1 tapes follow miniz_oxide 0.8.9 (LICENSE.miniz) and RFC 1951.
#include <algorithm>
#include <array>
#include <cstdint>
#include <map>
#include <span>
#include <tuple>
#include <vector>
#include <zlib.h>

namespace hegel::detail::short_block {
using Sizes = std::vector<int>;
struct Item { int symbol, value, extra; };

inline Sizes widths(const Sizes& symbols, int minimum, int limit=15) {
    Sizes counts(minimum);
    for (int v : symbols) {
        if (v >= int(counts.size())) counts.resize(v+1);
        ++counts[v];
    }
    struct Node { int weight, serial; Sizes leaves; };
    std::vector<Node> queue;
    Sizes sizes(counts.size());
    int serial = int(counts.size());
    for (int i=0; i<serial; ++i)
        if (counts[i]) queue.push_back({counts[i],i,{i}});
    if (queue.size()==1) sizes[queue.front().serial] = 1;
    while (queue.size()>1) {
        std::sort(queue.begin(),queue.end(),[](const Node& a,const Node& b){
            return std::tie(a.weight,a.serial)<std::tie(b.weight,b.serial);
        });
        auto& a = queue[0];
        auto& b = queue[1];
        a.leaves.insert(a.leaves.end(),b.leaves.begin(),b.leaves.end());
        for (int i : a.leaves) ++sizes[i];
        a.weight += b.weight;
        a.serial = serial++;
        queue.erase(queue.begin()+1);
    }
    if (*std::max_element(sizes.begin(),sizes.end())>limit) {
        // Split a shorter code and remove a deepest leaf for each
        // excess slot. Reassign by ascending weight, then symbol.
        Sizes bins(limit+1), ranked;
        int occupied = 0;
        for (int i=0; i<int(sizes.size()); ++i) if (sizes[i]) {
            int w = std::min(limit,sizes[i]);
            ++bins[w];
            occupied += 1 << (limit-w);
            ranked.push_back(i);
        }
        for (; occupied>(1<<limit); --occupied) {
            --bins[limit];
            int k = limit-1;
            while (!bins[k]) --k;
            --bins[k];
            bins[k+1] += 2;
        }
        std::stable_sort(ranked.begin(),ranked.end(),[&](int a,int b){return counts[a]<counts[b];});
        int w = limit;
        for (int i : ranked) {
            while (!bins[w]) --w;
            sizes[i] = w;
            --bins[w];
        }
    }
    return sizes;
}

inline Sizes codes(const Sizes& sizes) {
    Sizes result(sizes.size());
    int code = 0;
    for (int w=1; w<=*std::max_element(sizes.begin(),sizes.end()); ++w) {
        code <<= 1;
        for (size_t i=0; i<sizes.size(); ++i) if (sizes[i]==w) {
            for (int k=0; k<w; ++k) result[i] = 2*result[i]+((code>>k)&1);
            ++code;
        }
    }
    return result;
}

inline std::vector<Item> runs(const Sizes& sizes) {
    std::vector<Item> result;
    for (size_t i=0; i<sizes.size();) {
        int w = sizes[i], n = 0;
        while (i<sizes.size() && sizes[i]==w) { ++i; ++n; }
        if (w) { result.push_back({w,0,0}); --n; }
        while (n>=3) {
            int k = std::min(n,w ? 6 : 138);
            if (w) result.push_back({16,k-3,2});
            else if (k<=10) result.push_back({17,k-3,3});
            else result.push_back({18,k-11,7});
            n -= k;
        }
        while (n--) result.push_back({w,0,0});
    }
    return result;
}

// Return an empty vector for a block outside the supported Huffman limits.
inline std::vector<uint8_t> pack(std::span<const uint8_t> data) {
    if (data.size()>8192) return {};
    constexpr std::array lengths{3,4,5,6,7,8,9,10,11,13,15,17,19,23,27,31,35,43,51,59,67,83,99,115,131,163,195,227,258};
    constexpr std::array distances{1,2,3,4,5,7,9,13,17,25,33,49,65,97,129,193,257,385,513,769,1025,1537,2049,3073,4097,6145};
    constexpr std::array order{16,17,18,0,8,7,9,6,10,5,11,4,12,3,13,2,14,1,15};
    auto slot = [](const auto& table,int n) {
        return int(std::upper_bound(table.begin(),table.end(),n)-table.begin())-1;
    };
    // Offset zero is the empty hash chain. A suffix hit consumes the
    // remainder of its group even if the full comparison cannot improve.
    Sizes prior(data.size());
    std::map<int,int> heads;
    for (int i=1;i+2<int(data.size());++i) {
        int key = (data[i]<<10 ^ data[i+1]<<5 ^ data[i+2]) & 32767;
        auto& head = heads[key];
        prior[i] = head;
        head = i;
    }
    auto match = [&](int i,int length) {
        int limit = std::min(258,int(data.size())-i);
        int distance = 0, j = i;
        for (int groups=length<32 ? 43 : 11; groups && length<limit; --groups) {
            for (int probe=0;probe<3;++probe) {
                j = prior[j];
                if (!j) return std::pair{length,distance};
                if (data[i+length-1]!=data[j+length-1] || data[i+length]!=data[j+length]) continue;
                int k = 0;
                while (k<limit && data[i+k]==data[j+k]) ++k;
                if (k>length) { length=k; distance=i-j; }
                break;
            }
        }
        return std::pair{length,distance};
    };
    std::vector<Item> items;
    for (int i=0; i<int(data.size());) {
        auto [n,d] = match(i,2);
        while (d && n<128) {
            auto longer = match(i+1,n);
            if (!longer.second) break;
            items.push_back({data[i++],0,0});
            std::tie(n,d) = longer;
        }
        if (!d) items.push_back({data[i++],0,0});
        else { items.push_back({257+slot(lengths,n),n,d}); i+=n; }
    }
    items.push_back({256,0,0});
    std::vector<uint8_t> out{0x78,0x9c};
    unsigned bits=0, used=0;
    auto emit = [&](unsigned value,unsigned width) {
        bits |= value<<used;
        used += width;
        while (used>=8) { out.push_back(uint8_t(bits)); bits>>=8; used-=8; }
    };
    Sizes lit,dist;
    if (data.size()<48) {
        emit(3,3);
        for (int i=0; i<288; ++i) lit.push_back(i<144 ? 8 : i<256 ? 9 : i<280 ? 7 : 8);
        dist.assign(32,5);
    } else {
        Sizes symbols, offsets;
        for (auto [v,n,d] : items) {
            symbols.push_back(v);
            if (d) offsets.push_back(slot(distances,d));
        }
        lit = widths(symbols,257);
        dist = widths(offsets,1);
        Sizes both=lit;
        both.insert(both.end(),dist.begin(),dist.end());
        auto packed = runs(both);
        symbols.clear();
        for (auto t : packed) symbols.push_back(t.symbol);
        auto sizes = widths(symbols,19,7);
        auto table = codes(sizes);
        int count=4;
        for (int j=4; j<19; ++j) if (sizes[order[j]]) count=j+1;
        emit(5,3);
        emit(lit.size()-257,5);
        emit(dist.size()-1,5);
        emit(count-4,4);
        for (int i=0; i<count; ++i) emit(sizes[order[i]],3);
        for (auto [v,x,w] : packed) { emit(table[v],sizes[v]); emit(x,w); }
    }
    auto literals = codes(lit), offsets = codes(dist);
    for (auto [v,n,d] : items) {
        emit(literals[v],lit[v]);
        if (!d) continue;
        int j = v-257;
        emit(n-lengths[j],j==28 ? 0 : std::max(0,j/4-1));
        j = slot(distances,d);
        emit(offsets[j],dist[j]);
        emit(d-distances[j],std::max(0,j/2-1));
    }
    if (used) out.push_back(uint8_t(bits));
    auto checksum = adler32(1,data.data(),data.size());
    for (int i=24; i>=0; i-=8) out.push_back(uint8_t(checksum>>i));
    return out;
}
}
