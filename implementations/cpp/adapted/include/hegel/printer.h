#pragma once
#include <string>
#include <limits>
#include <functional>
namespace hegel {
namespace internal {
inline constexpr auto unbounded_width = std::numeric_limits<size_t>::max();
}
class Speculation {
    std::string* text;
    size_t position;
public:
    explicit Speculation(std::string* buffer) : text(buffer), position(buffer ? buffer->size() : 0) {}
    Speculation(const Speculation&) = delete;
    ~Speculation() { abort(); }
    void commit() { text = nullptr; }
    void abort() { if (text) text->resize(position); commit(); }
};
class Printer {
    std::string* output;
public:
    explicit Printer(std::string* text) : output(text) {}
    static Printer noop() { return Printer(nullptr); }
    bool should_print() const { return output; }
    Speculation speculate() { return Speculation(output); }
    void text(std::string_view s) { if (output) output->append(s); }
    void separator() { text(", "); }
    void begin_block(std::string_view s) { text(s); }
    void end_block(std::string_view s) { text(s); }
    void begin_group(size_t, std::string_view s) { text(s); }
    void end_group(std::string_view s) { text(s); }
    void hard_break() { text("\n"); }
    void reflow(std::string_view s) { text(s); }
    template<class T> void repr(const T& value);
    template<class Range,class F> void seq(std::string_view open, std::string_view close,
                                           const Range& values, F print) {
        text(open);
        bool first = true;
        for (const auto& value : values) {
            if (!first) separator();
            first = false;
            print(*this, value);
        }
        text(close);
    }
};
class Document {
    std::string output;
    Printer writer{&output};
public:
    explicit Document(size_t) {}
    Document(const Document&) = delete;
    Printer& printer() { return writer; }
    std::string finish() && { return std::move(output); }
};
}
