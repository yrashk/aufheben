#pragma once
// Shared by the two C++ JSON workers after selecting an engine namespace.
uint64_t number(const json& value) {
    if (value.is_number_unsigned()) return value.get<uint64_t>();
    if (value.is_array() && value.size() == 2 && value.at(0) == "integer") {
        auto s = value.at(1).get<std::string>();
        const auto n = std::stoull(s);
        if (n >= (1ULL << 63) && std::to_string(n) == s) return n;
    }
    throw std::invalid_argument("invalid unsigned integer");
}

using engine::detail::Wide;
Wide bound(const json& x) {
    if (x.is_number_unsigned()) return x.get<uint64_t>();
    if (x.is_number_integer()) return x.get<int64_t>();
    if (x == json::array({"integer","-9223372036854775808"})) return INT64_MIN;
    return number(x);
}

json encode(Wide x) {
    if (x == INT64_MIN) return json::array({"integer","-9223372036854775808"});
    if (x > INT64_MAX) {
        std::string decimal;
        while (x) {
            decimal += char('0'+x%10);
            x /= 10;
        }
        std::reverse(decimal.begin(),decimal.end());
        return json::array({"integer",decimal});
    }
    return int64_t(x);
}

using engine::detail::Big;
Big big_bound(const json& x) {
    if (!x.is_array()) return engine::detail::big(bound(x));
    if (x.size()!=2 || x[0]!="integer") throw std::invalid_argument("expected tagged integer");
    auto decimal = x[1].get<std::string>();
    Big v(decimal,10);
    if (v.get_str()!=decimal || (v>INT64_MIN && v<=INT64_MAX))
        throw std::invalid_argument("noncanonical integer");
    return v;
}

json encode_big(const Big& x) {
    if (x<=INT64_MIN || x>INT64_MAX) return json::array({"integer",x.get_str()});
    return x.get_si();
}

bool needs_big(const json& p) {
    if (p.at("kind")!="integer") return false;
    Big lo=big_bound(p.at("lo")), hi=big_bound(p.at("hi"));
    return lo<INT64_MIN || hi>UINT64_MAX || (lo<0 && hi>INT64_MAX);
}

json float_tag(double x) {
    uint64_t bits = std::bit_cast<uint64_t>(x);
    if (!std::isfinite(x) || bits == (uint64_t(1)<<63)) return json::array({"float",encode(bits)});
    return x;
}

json integer_node(const engine::IntegerChoice& node) {
    json bounds = {{"min_value",encode(node.lo)}, {"max_value",encode(node.hi)},
                   {"weights",nullptr}, {"shrink_towards",0}};
    return {{"type","integer"}, {"value",encode(node.value)},
            {"was_forced",false}, {"constraints",bounds}};
}

json nodes_of(const engine::TestCase& tc) {
    auto nodes = json::array();
    for (const auto& n : tc.choices()) {
        if (auto x = std::get_if<engine::IntegerChoice>(&n)) nodes.push_back(integer_node(*x));
        else if (auto x = std::get_if<engine::BigChoice>(&n)) {
            json bounds = {{"min_value",encode_big(x->lo)}, {"max_value",encode_big(x->hi)},
                           {"weights",nullptr}, {"shrink_towards",0}};
            nodes.push_back({{"type","integer"},{"value",encode_big(x->value)},
                             {"was_forced",false},{"constraints",bounds}});
        } else if (auto x = std::get_if<engine::FloatChoice>(&n)) {
            json bounds = {{"min_value",float_tag(x->lo)},{"max_value",float_tag(x->hi)},
                {"allow_nan",x->nan},{"allow_infinity",x->infinity},{"smallest_nonzero_magnitude",x->smallest}};
            nodes.push_back({{"type","float"},{"value",float_tag(x->value)},
                             {"was_forced",false},{"constraints",bounds}});
        } else if (auto x = std::get_if<engine::BinaryChoice>(&n)) {
            nodes.push_back({{"type","bytes"},{"value",json::array({"bytes",engine::detail::base64(x->value)})},
                {"constraints",{{"min_size",x->min_size},{"max_size",x->max_size}}},{"was_forced",false}});
        } else if (auto x = std::get_if<engine::StringChoice>(&n)) {
            nodes.push_back({{"type","string"},{"value",engine::detail::utf8(x->value)},
                {"constraints",{{"min_size",x->min_size},{"max_size",x->max_size},
                                {"intervals",x->intervals}}},{"was_forced",false}});
        } else {
            auto b = std::get<engine::BooleanChoice>(n);
            nodes.push_back({{"type","boolean"}, {"value",b.value}, {"was_forced",b.forced},
                             {"constraints",{{"p",b.p}}}});
        }
    }
    return nodes;
}

// Counts and elements are separate draws. An incomplete suffix retains its
// actual prefix even though draw_counted has not returned a vector.
json counted_values(const engine::TestCase& tc) {
    auto draws = json::array();
    for (auto& node : tc.choices()) draws.push_back(encode(std::get<engine::IntegerChoice>(node).value));
    return draws;
}

bool counted_supported(const json& p) {
    return p.at("lo")==0 && number(p.at("hi"))<=65 &&
           (!p.contains("multiple_of") || number(p.at("multiple_of"))>0);
}

template<class Case> bool counted_failure(Case& tc, const json& p, json& draws) {
    auto xs = tc.draw_counted(number(p.at("hi")),p.value("sized",false));
    draws = json::array({xs.size()});
    for (auto x : xs) draws.push_back(x);
    Wide count = xs.size();
    if (p.contains("multiple_of")) tc.assume(count%number(p.at("multiple_of"))==0);
    if (p.value("even_only",false)) tc.assume(count%2==0);
    return p.contains("fail_at") && count>=bound(p.at("fail_at")) &&
           (!p.contains("fail_through") || count<=bound(p.at("fail_through")));
}

bool address_program(const json& kind) {
    return kind == "ipv4" || kind == "ipv6" || kind == "uuid";
}

// Both workers call their own frontend's generators. Keep generation and
// unshrunk failure replay on the same portable representation.
template<class Case> std::string draw_address(Case& tc, const json& p) {
    const auto& kind = p.at("kind");
    if (kind == "uuid") {
        // The portable program also supports Python's optional nil branch.
        if (p.at("allow_nil").get<bool>() && tc.draw(gs::weighted_booleans(0.1)))
            return std::string(32,'0');
        auto version = number(p.at("version"));
        auto value = tc.draw(version ? gs::uuids({int(version)}) : gs::uuids());
        std::erase(value,'-');
        return value;
    }
    if (kind == "ipv4" && p.contains("base")) {
        auto base = number(p.at("base"));
        auto last = base + (1ULL << (32-number(p.at("prefix"))))-1;
        return engine::detail::address_string(AF_INET,tc.draw(gs::integers<uint64_t>({base,last})));
    }
    auto gen = kind == "ipv4" ? gs::ip_addresses({4}) :
               p.at("mixed").get<bool>() ? gs::ip_addresses() : gs::ip_addresses({6});
    auto value = tc.draw(gen);
    if (value.find(':') == std::string::npos) return value;
    unsigned char bytes[16];
    if (inet_pton(AF_INET6,value.c_str(),bytes) != 1) throw std::runtime_error("invalid IPv6");
    value.clear();
    for (auto b : bytes) {
        value += "0123456789abcdef"[b >> 4];
        value += "0123456789abcdef"[b & 15];
    }
    return value;
}
