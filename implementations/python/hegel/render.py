"""Small grouped document renderer for the Python frontend."""


class Printer:
    def __init__(self, max_width):
        self.width = max_width
        self.tokens = []
        self.stack = []
        self.live = True

    @classmethod
    def new(cls, max_width):
        return cls(max_width)

    def is_live(self):
        return self.live

    def text(self, text):
        self.tokens.append(("text", text))

    reflow = text

    def hard_break(self):
        self.tokens.append(("hard", ""))

    def breakable(self, sep):
        self.tokens.append(("break", sep))

    def if_break(self, text):
        self.tokens.append(("if", text))

    def begin_group(self, indent, opening):
        self.text(opening)
        self.tokens.append(("open", indent))

    def end_group(self, close):
        self.tokens.append(("close", close))

    def shift_indent(self, delta):
        self.tokens.append(("shift", delta))

    def comment(self, text):
        self.tokens.append(("comment", text))

    def begin_speculative(self):
        self.stack.append(len(self.tokens))

    def commit_speculative(self):
        self.stack.pop()

    def abort_speculative(self):
        for kind, item in self.tokens[self.stack[-1]:]:
            if kind == "region":
                item.live = False
        del self.tokens[self.stack.pop():]

    def deferred(self):
        child = Printer(self.width)
        self.tokens.append(("region", child))
        return child

    def resolve(self):
        self.live = False

    def section(self, indent=0):
        child = Printer(self.width)
        self.tokens.append(("section", (indent, child)))
        return child

    def flatten(self):
        for kind, item in self.tokens:
            if kind == "section":
                indent, child = item
                for line in child.value().decode().splitlines():
                    yield "line", " " * indent + line
            elif kind == "region":
                yield from item.flatten()
                item.live = False
            else:
                yield kind, item

    def value(self):
        tokens = list(self.flatten())
        # Scan once to find the flat length of every nested group.
        lengths, groups, length = {}, [], 0
        for i, (kind, arg) in enumerate(tokens):
            if kind == "open":
                groups.append((i, length))
            elif kind == "close":
                start, offset = groups.pop()
                length += len(arg)
                lengths[start] = length - offset
            elif kind in ("text", "break"):
                length += len(arg)
            elif kind in ("hard", "comment"):
                length += self.width+1
        lines, line, indent, stack = [], "", 0, []
        prefix = ""
        for i, (kind, arg) in enumerate(tokens):
            if kind == "worker":
                prefix = arg
                continue
            if kind == "line":
                lines.append(arg)
                continue
            broken = stack and stack[-1][1]
            if kind == "open":
                stack.append((indent, len(line) + lengths.get(i, 0) > self.width))
                indent += arg
            elif kind == "shift":
                indent += arg
            elif kind == "close":
                indent, _ = stack.pop()
                if not line.strip():
                    line = " " * indent
                line += arg
            elif kind == "hard" or (kind == "break" and broken):
                lines.append(prefix + line.rstrip())
                line = " " * indent
            elif kind != "if" or broken:
                line += arg
        return "\n".join([*lines, line]).encode()
