#pragma once
#include "../core.h"

namespace hegel::generators {
using TextParams = aufheben_cpp::generators::TextParams;
using CharactersParams = aufheben_cpp::generators::CharactersParams;
using BinaryParams = aufheben_cpp::generators::BinaryParams;
using IpAddressesParams = aufheben_cpp::generators::IpAddressesParams;
using UuidsParams = aufheben_cpp::generators::UuidsParams;

namespace detail {
template<class T>
class NativeValue final : public ValuePrinted<T> {
    internal::LabelName label_;
    aufheben_cpp::Generator<T> gen_;
public:
    NativeValue(internal::LabelName name, aufheben_cpp::Generator<T> gen)
        : label_(name), gen_(std::move(gen)) {}
    uint64_t label() const override { return internal::label(label_); }
    T do_draw(const TestCase& tc) const override { return tc.state().draw(gen_); }
};
}

inline Generator<std::string> text(const TextParams& params={}) {
    return new detail::NativeValue(internal::LabelName::Text,aufheben_cpp::generators::text(params));
}
inline Generator<std::string> characters(const CharactersParams& params={}) {
    return new detail::NativeValue(internal::LabelName::Characters,aufheben_cpp::generators::characters(params));
}
inline Generator<std::vector<uint8_t>> binary(BinaryParams params={}) {
    return new detail::NativeValue(internal::LabelName::Binary,aufheben_cpp::generators::binary(params));
}
inline Generator<std::string> ip_addresses(IpAddressesParams params={}) {
    auto name=params.v==4 ? internal::LabelName::IpAddressesV4 : internal::LabelName::IpAddressesV6;
    return new detail::NativeValue(name,aufheben_cpp::generators::ip_addresses(params));
}
inline Generator<std::string> uuids(UuidsParams params={}) {
    return new detail::NativeValue(internal::LabelName::Uuids,aufheben_cpp::generators::uuids(params));
}
}
