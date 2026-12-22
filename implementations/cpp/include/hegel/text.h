#pragma once
#include <algorithm>
#include <cstdint>
#include <optional>
#include <stdexcept>
#include <string>
#include <utility>
#include <vector>

namespace hegel::detail {
inline bool scalar(uint32_t c) {
    return c <= 0x10ffff && !(c >= 0xd800 && c <= 0xdfff);
}

inline std::u32string from_utf8(const std::string& text) {
    std::u32string result;
    for (size_t i = 0; i < text.size();) {
        auto first = uint8_t(text[i++]);
        if (first < 128) { result += char32_t(first); continue; }
        if (first < 194 || first > 244) throw std::invalid_argument("invalid UTF-8 lead");
        unsigned extra = first < 224 ? 1 : first < 240 ? 2 : 3;
        uint32_t cp = first & (63 >> extra);
        for (unsigned j = 0; j < extra; ++j) {
            if (i == text.size() || (text[i]&192) != 128)
                throw std::invalid_argument("invalid UTF-8 continuation");
            cp = (cp << 6) | (text[i++]&63);
        }
        if (!scalar(cp) || (extra == 2 && cp < 2048) || (extra == 3 && cp < 65536))
            throw std::invalid_argument("invalid UTF-8 scalar");
        result += char32_t(cp);
    }
    return result;
}

inline std::string utf8(const std::u32string& text) {
    std::string result;
    for (auto c : text) {
        if (!scalar(c)) throw std::invalid_argument("non-scalar code point");
        if (c < 128) { result += char(c); continue; }
        unsigned extra = c < 2048 ? 1 : c < 65536 ? 2 : 3;
        result += char((extra == 1 ? 192 : extra == 2 ? 224 : 240) | (c >> (6*extra)));
        while (extra) result += char(128 | ((c >> (6*--extra)) & 63));
    }
    return result;
}

using Intervals = std::vector<std::pair<uint32_t,uint32_t>>;

inline Intervals character_ranges(const std::optional<std::string>& codec,
                                  uint32_t low, uint32_t high,
                                  const std::string& include, const std::string& exclude) {
    uint32_t limit = 0x10ffff;
    if (codec == "ascii") limit = 127;
    else if (codec == "latin-1") limit = 255;
    else if (codec && *codec != "utf-8") throw std::invalid_argument("unsupported codec");
    if (high > 0x10ffff || low > high) throw std::invalid_argument("invalid code point bounds");
    high = std::min(high,limit);
    auto removed = from_utf8(exclude);
    std::sort(removed.begin(),removed.end());
    Intervals parts;
    auto add = [&](uint32_t a, uint32_t b) {
        for (auto c : removed) {
            if (c < a) continue;
            if (c > b) break;
            if (c > a) parts.emplace_back(a,c-1);
            a = c+1;
        }
        if (a <= b) parts.emplace_back(a,b);
    };
    add(low,std::min(high,0xd7ffu));
    add(std::max(low,0xe000u),high);
    for (auto c : from_utf8(include)) {
        if (c > limit || std::binary_search(removed.begin(),removed.end(),c))
            throw std::invalid_argument("conflicting character filters");
        parts.emplace_back(c,c);
    }
    std::sort(parts.begin(),parts.end());
    Intervals result;
    for (auto [a,b] : parts) {
        if (!result.empty() && result.back().second+1 >= a)
            result.back().second = std::max(result.back().second,b);
        else result.emplace_back(a,b);
    }
    return result;
}

// Represent the unrestricted alphabet compactly. Sampling order starts
// near '0', reverses the lower prefix, then resumes ascending order.
struct Alphabet {
    Intervals ranges;
    size_t size = 0, pivot = 0, end = 0;
    explicit Alphabet(const std::optional<std::string>& text, Intervals filtered) {
        if (text) {
            auto chars = from_utf8(*text);
            std::sort(chars.begin(), chars.end());
            chars.erase(std::unique(chars.begin(),chars.end()),chars.end());
            for (auto c : chars) {
                if (!ranges.empty() && ranges.back().second+1 == c) ranges.back().second = c;
                else ranges.emplace_back(c,c);
            }
        } else ranges = std::move(filtered);
        for (auto [lo,hi] : ranges) {
            size += hi-lo+1;
            if (lo < 48) pivot += std::min(hi+1,48u)-lo;
            if (lo < 90) end += std::min(hi+1,90u)-lo;
        }
        end = std::min(size,end+1);
    }
    char32_t at(size_t i) const {
        if (i < end-pivot) i += pivot;
        else if (i < end) i = end-1-i;
        for (auto [lo,hi] : ranges) {
            if (i <= hi-lo) return char32_t(lo+i);
            i -= hi-lo+1;
        }
        throw std::out_of_range("alphabet index");
    }
    bool contains(const std::u32string& s) const {
        for (auto c : s) {
            auto pos = std::lower_bound(ranges.begin(),ranges.end(),c,
                [](auto range, uint32_t point) { return range.second < point; });
            if (pos == ranges.end() || pos->first > c) return false;
        }
        return true;
    }
};

// Hegel GLOBAL_CONSTANTS_STRINGS, in sampling order (LICENSE.hegel).
inline const std::u32string string_pool[] = {
    U"undefined",
    U"null",
    U"NULL",
    U"nil",
    U"NIL",
    U"true",
    U"false",
    U"True",
    U"False",
    U"TRUE",
    U"FALSE",
    U"None",
    U"none",
    U"if",
    U"then",
    U"else",
    U"__dict__",
    U"__proto__",
    U"0",
    U"1e100",
    U"0..0",
    U"0/0",
    U"1/0",
    U"+0.0",
    U"Infinity",
    U"-Infinity",
    U"Inf",
    U"INF",
    U"NaN",
    U"999999999999999999999999999999",
    U",./;'[]\\-=<>?:\"{}|_+!@#$%^&*()`~",
    U"Ω≈ç√∫˜µ≤≥÷åß∂ƒ©˙∆˚¬…æœ∑´®†¥¨ˆøπ“‘¡™£¢∞§¶•ªº–≠¸˛Ç◊ı˜Â¯˘¿ÅÍÎÏ˝ÓÔÒÚÆ☃Œ„´‰ˇÁ¨ˆØ∏”’`⁄€‹›ﬁﬂ‡°·‚—±",
    U"Ⱥ",
    U"Ⱦ",
    U"æœÆŒﬀʤʨß",
    U"(╯°□°）╯︵ ┻━┻)",
    U"😍",
    U"🇺🇸",
    U"🏻",
    U"👍🏻",
    U"الكل في المجمو عة",
    U"᚛ᚄᚓᚐᚋᚒᚄ ᚑᚄᚂᚑᚏᚅ᚜",
    U"กา",
    U"ก ำกำ",
    U"𝐓𝐡𝐞 𝐪𝐮𝐢𝐜𝐤 𝐛𝐫𝐨𝐰𝐧 𝐟𝐨𝐱 𝐣𝐮𝐦𝐩𝐬 𝐨𝐯𝐞𝐫 𝐭𝐡𝐞 𝐥𝐚𝐳𝐲 𝐝𝐨𝐠",
    U"𝕿𝖍𝖊 𝖖𝖚𝖎𝖈𝖐 𝖇𝖗𝖔𝖜𝖓 𝖋𝖔𝖝 𝖏𝖚𝖒𝖕𝖘 𝖔𝖛𝖊𝖗 𝖙𝖍𝖊 𝖑𝖆𝖟𝖞 𝖉𝖔𝖌",
    U"𝑻𝒉𝒆 𝒒𝒖𝒊𝒄𝒌 𝒃𝒓𝒐𝒘𝒏 𝒇𝒐𝒙 𝒋𝒖𝒎𝒑𝒔 𝒐𝒗𝒆𝒓 𝒕𝒉𝒆 𝒍𝒂𝒛𝒚 𝒅𝒐𝒈",
    U"𝓣𝓱𝓮 𝓺𝓾𝓲𝓬𝓴 𝓫𝓻𝓸𝔀𝓷 𝓯𝓸𝔁 𝓳𝓾𝓶𝓹𝓼 𝓸𝓿𝓮𝓻 𝓽𝓱𝓮 𝓵𝓪𝔃𝔂 𝓭𝓸𝓰",
    U"𝕋𝕙𝕖 𝕢𝕦𝕚𝕔𝕜 𝕓𝕣𝕠𝕨𝕟 𝕗𝕠𝕩 𝕛𝕦𝕞𝕡𝕤 𝕠𝕧𝕖𝕣 𝕥𝕙𝕖 𝕝𝕒𝕫𝕪 𝕕𝕠𝕘",
    U"ʇǝɯɐ ʇᴉs ɹolop ɯnsdᴉ ɯǝɹo˥",
    U"NUL",
    U"COM1",
    U"LPT1",
    U"Scunthorpe",
    U"Ṱ̺̺̕o͞ ̷i̲̬͇̪͙n̝̗͕v̟̜̘̦͟o̶̙̰̠kè͚̮̺̪̹̱̤ ̖t̝͕̳̣̻̪͞h̼͓̲̦̳̘̲e͇̣̰̦̬͎ ̢̼̻̱̘h͚͎͙̜̣̲ͅi̦̲̣̰̤v̻͍e̺̭̳̪̰-m̢iͅn̖̺̞̲̯̰d̵̼̟͙̩̼̘̳ ̞̥̱̳̭r̛̗̘e͙p͠r̼̞̻̭̗e̺̠̣͟s̘͇̳͍̝͉e͉̥̯̞̲͚̬͜ǹ̬͎͎̟̖͇̤t͍̬̤͓̼̭͘ͅi̪̱n͠g̴͉ ͏͉ͅc̬̟h͡a̫̻̯͘o̫̟̖͍̙̝͉s̗̦̲.̨̹͈̣",
    U"मनीष منش",
    U"पन्ह पन्ह त्र र्च कृकृ ड्ड न्हृे إلا بسم الله",
    U"lorem لا بسم الله ipsum 你好1234你好",
    U"a\012b\015c\205d\013e\014f\U00002028g\U00002029h\015\012i",
};
} // namespace hegel::detail
