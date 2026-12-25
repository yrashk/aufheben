"""Pure Python backend for the upstream hegel frontend."""
from contextlib import contextmanager
import json
import math
import os
import threading
import time

from ._protocol import *
from .engine import Case
from .wire import node_values
from .characters import intervals
from .render import Printer
from .floats import next_up, real, draw_float
from .randomness import MASK


class HegelError(Exception):
    pass


class InvalidArgument(HegelError):
    pass


class BackendError(HegelError):
    pass


class InternalError(HegelError):
    pass


class StopTest(BaseException):
    pass


class AssumeFailed(BaseException):
    pass


class RetrySignal(BaseException):
    pass


def version():
    return "aufheben-python-dev"


def _fnv(data):
    v = 0xcbf29ce484222325
    for b in data:
        v = ((v ^ b) * 0x100000001b3) & MASK
    return v


def label_from_name(name):
    return _fnv(name.encode())


def label_combine(labels):
    return _fnv(b"".join(x.to_bytes(8, "little") for x in labels))


def set_unicode_version(value):
    global unicode_version
    unicode_version = value


_defaults = dict(backend=BACKEND_DEFAULT, database=None, derandomize=False,
                 nondeterminism_strictness=0, observability=None, observability_phases=12,
                 phases=31, print_blob=True, report_multiple_failures=False, seed=None,
                 show_statistics=False, stop_on_first_failure=True, suppress_health_check=0,
                 test_cases=100, unbounded_choices=False, verbosity=VERBOSITY_NORMAL)
_profiles = {
    "base": _defaults,
    "development": _defaults,
    "ci": dict(_defaults, database="", derandomize=True, suppress_health_check=HC_TOO_SLOW),
    "workload": dict(_defaults, database="", backend=BACKEND_URANDOM,
                     suppress_health_check=(HC_TOO_SLOW | HC_FILTER_TOO_MUCH |
                                            HC_LARGE_INITIAL_TEST_CASE | HC_TEST_CASES_TOO_LARGE)),
}
_default_profile = "development"


def register_profile(name, settings):
    _profiles[name] = settings.options.copy()


def _unknown_profile(name):
    known = ", ".join(sorted(_profiles))
    return InvalidArgument("hegel_settings_new_for_profile: unknown settings profile "
                           f"{json.dumps(name, ensure_ascii=False)}; known profiles: {known}")


def set_default_profile(name):
    global _default_profile
    if name is not None and name not in _profiles:
        raise _unknown_profile(name)
    _default_profile = name or "development"


class Settings:
    def __init__(self, options):
        self.options = options.copy()

    @classmethod
    def new(cls):
        return cls.resolve(_default_profile, "hegel_settings_new")

    @classmethod
    def for_profile(cls, name):
        return cls.resolve(name, "hegel_settings_new_for_profile")

    @classmethod
    def resolve(cls, name, caller):
        if name not in _profiles:
            raise _unknown_profile(name)
        settings = cls(_profiles[name])
        if raw := os.getenv("HEGEL_TEST_CASES"):
            digits = raw.removeprefix("+")
            significant = digits.lstrip("0")
            if (not digits.isascii() or not digits.isdecimal() or not significant
                    or len(significant) > 20 or int(significant) >= 1 << 64):
                raise InvalidArgument(f"{caller}: HEGEL_TEST_CASES must be a positive integer, "
                                      f"got {json.dumps(raw, ensure_ascii=False)}")
            settings.options["test_cases"] = int(significant)
        return settings

    def set_test_location(self, *args):
        self.location = args

    def set_database_key(self, key):
        self.database_key = key

    def __getattr__(self, method):
        key = method[4:]
        if key in _defaults:
            if method.startswith("get_"):
                return lambda: self.options[key]
            if method.startswith("set_"):
                return lambda value: self.options.__setitem__(key, value)
        raise AttributeError(method)


class ObservationListener:
    listeners = []

    def __init__(self, sink, all_threads):
        self.sink = sink
        self.thread = None if all_threads else threading.get_ident()
        self.listeners.append(self)

    def remove(self):
        self.listeners.remove(self)

    @classmethod
    def current(cls):
        return [x for x in cls.listeners.copy() if x.thread in (None, threading.get_ident())]

    @classmethod
    def deliver(cls, line):
        # A callback may change the next delivery or run another property.
        for listener in cls.current():
            deliver_line(listener.sink, line)


def deliver_line(sink, line):
    """An observation or output failure must not replace the test outcome."""
    try:
        sink(line)
    except BaseException as error:
        import sys
        import traceback
        from types import SimpleNamespace
        args = SimpleNamespace(exc_type=type(error), exc_value=error,
                               exc_traceback=error.__traceback__, err_msg=None,
                               object=sink)
        try:
            if sys.unraisablehook is sys.__unraisablehook__:
                traceback.print_exception(error)
            else:
                sys.unraisablehook(args)
        except BaseException:
            traceback.print_exc()


class _Observations:
    """One family per callback, including nested clone streams."""

    def __init__(self):
        self.started = time.monotonic()
        self.ids = set()
        self.highest = -1
        self.unused = 0
        self.events = set()
        self.readings = []
        self.features = {}
        self.targets = {}
        self.lock = threading.Lock()

    def target(self, score, label):
        if not math.isfinite(score):
            value = "NaN" if math.isnan(score) else str(score)
            raise InvalidArgument(
                f"tc.target({value}, label={_target_label(label)}) requires a finite score; "
                "got non-finite value")
        with self.lock:
            if label in self.targets:
                from decimal import Decimal
                value = format(Decimal(str(score)), "f").removesuffix(".0")
                quoted = _target_label(label)
                raise InvalidArgument(
                    f"tc.target({value}, label={quoted}) would overwrite previous "
                    f"tc.target(_, label={quoted}); each label can be observed at "
                    "most once per test case")
            self.targets[label] = score

class _ExactReplay:
    def __init__(self):
        self.first = None
        self.lock = threading.Lock()

    def miss(self, stream, position):
        with self.lock:
            if self.first is None:
                self.first = stream, position


class _Block:
    """An indented output section sharing the enclosing choice stream."""
    def __init__(self, case, indent):
        self.case = case
        self.document = case.printer(79).section(indent)

    def __getattr__(self, name):
        return getattr(self.case, name)

    def printer(self, max_width):
        return self.document

    def block(self, indent):
        return _Block(self, indent)

    def note(self, message):
        self.notes.append(message)
        self.document.text(message)
        self.document.hard_break()


class TestCase(Case):
    def __init__(self, stream=None, prefix=()):
        super().__init__(stream, prefix)
        self.stack = []
        self.observed = self.child_spans
        self.round_boundaries = []
        self.worker = None
        self.paused = 0
        self.root_labels = []
        self.field_labels = []
        self.notes = []
        self.document = None
        self.capture = False
        self.defer_observation = False
        self.scores = _Observations()
        self.phase = "generate"
        self.collections = []
        self.strict_prefix = False
        self.choice_limit = None
        self.recursive = False
        self.exact = None
        self.stream_path = ()
        self.clone_count = 0

    def _miss(self):
        if self.exact is not None:
            self.exact.miss(self.stream_path, len(self.nodes))
        raise StopTest

    def target(self, score, label):
        self.scores.target(score, label)

    def clone(self):
        i = len(self.nodes)
        if self.depth >= 100:
            raise StopTest
        if self.strict_prefix and (i >= len(self.prefix) or type(self.prefix[i]) is not tuple):
            if self.exact is None:
                raise StopTest
            # A clone still returns a handle. The next draw in the family
            # stops, but the user can raise before requesting another value.
            self.exact.miss(self.stream_path, i)
            child = self._clone_with_prefix(())
        else:
            child = super().clone()
        if self.exact is not None:
            child.exact = self.exact
            child.stream_path = self.stream_path + (self.clone_count,)
            self.clone_count += 1
        child.scores = self.scores
        child.document = self.printer(79).section()
        if self.worker is not None:
            child.set_worker(self.worker)
        child.strict_prefix = self.strict_prefix
        child.replaying = self.replaying
        return child

    def record_node(self, node):
        if self.choice_limit is not None and len(self.nodes) >= self.choice_limit:
            raise StopTest
        if self.exact is not None and self.exact.first is not None:
            raise StopTest
        if self.replaying and len(self.nodes) not in self.forced_slots:
            from .engine import key
            i = len(self.nodes)
            if i >= len(self.prefix) or key(self.prefix[i:i+1]) != key(node_values([node])):
                # A mutation can use a repaired prefix. A replay must never
                # expose a substituted value to the property.
                self._miss()
        super().record_node(node)

    def new_pool(self):
        from .state_engine import Pool
        return Pool()

    def new_state_machine(self, minimum, maximum, steps):
        from .state_engine import Machine
        return Machine(minimum, maximum, steps)

    def set_worker(self, index):
        self.worker = index
        elapsed = (time.monotonic() - self.scores.started) * 1000
        self.printer(79).tokens.append(("worker", f"[worker {index} +{elapsed:.3f}ms] "))

    def block(self, indent):
        return _Block(self, indent)

    def pause_faults(self):
        self.paused += 1

    def unpause_faults(self):
        self.paused -= 1

    def record_spans(self, kind, length):
        # The public frontend opens generator spans explicitly.
        pass

    def primitive_span(self, kind):
        self.observed.append([str(label_from_name("hegel."+kind)), len(self.nodes)-1,
                              len(self.nodes), False])

    @contextmanager
    def observed_span(self, label):
        entry = [str(label), len(self.nodes), None, False]
        self.observed.append(entry)
        try:
            yield entry
        finally:
            entry[2] = len(self.nodes)

    def start_span(self, label):
        if not self.stack:
            self.root_labels.append(label)
        elif len(self.stack) == 1:
            self.field_labels.append(label)
        active = self.span(label)
        active.__enter__()
        observed = self.observed_span(label)
        self.stack.append((active, observed, observed.__enter__()))

    def stop_span(self, discard):
        active, observed, entry = self.stack.pop()
        entry[-1] = discard
        observed.__exit__(None, None, None)
        active.__exit__(None, None, None)

    def printer(self, max_width):
        if self.document is None:
            self.document = Printer(max_width)
        return self.document

    def wants_output(self):
        return True

    def wants_detail(self):
        return False

    def wants_observation(self):
        return self.capture

    def set_observation_data(self, arguments, metadata):
        self.arguments = json.loads(arguments)
        self.metadata = json.loads(metadata)

    def event(self, label):
        with self.scores.lock:
            self.scores.events.add(label)
            self.scores.features[label] = ""

    def event_value(self, value, label):
        if not math.isfinite(value):
            number = "NaN" if math.isnan(value) else str(value)
            raise InvalidArgument(
                f"tc.event_value({_target_label(label)}, {number}) requires a finite value; "
                "got non-finite value")
        with self.scores.lock:
            self.scores.readings.append((label, value))
            self.scores.features[label] = value

    def emit_observation(self, accepted=None, step=None):
        from .wire import blob
        summary, detail = self.summary, self.detail
        from .wire import encode
        metadata = self.metadata
        reason = metadata.pop("status_reason", summary or "")
        timing = metadata.pop("timing")
        status = {STATUS_VALID: "passed", STATUS_INTERESTING: "failed"}.get(self.status, "gave_up")
        nodes = self.nodes if os.getenv("HEGEL_EXPERIMENTAL_OBSERVABILITY_CHOICES") == "1" else None
        encoded = blob(node_values(self.nodes)) if status == "failed" else None
        if accepted is not None:
            metadata["shrink"] = {**(step or {}), "accepted": accepted}
        metadata.update({"os.getpid()": os.getpid()}, notes=self.notes, backend={},
                        phase=self.phase, interesting_origin=self.origin, traceback=detail,
                        reproduction_blob=encoded, data_status={STATUS_VALID: 2, STATUS_INTERESTING: 3,
                        STATUS_INVALID: 1, STATUS_OVERRUN: 0}[self.status],
                        choice_nodes=encode(nodes), choice_spans=self.observed if nodes is not None else None)
        metadata.setdefault("status_reason_location", None)
        output = self.document.value().decode().strip() if self.document else ""
        with self.scores.lock:
            features = {("target:" + k if k else "target"): v for k, v in self.scores.targets.items()}
            features.update(self.scores.features)
        line = json.dumps(dict(type="test_case", property=self.property, run_start=self.start,
                               status=status, status_reason=reason, representation=output,
                               arguments={k.removeprefix("generate:"): v for k,v in self.arguments.items()},
                               how_generated=(f"during {self.phase} phase" if self.phase else "minimal failing test case"),
                               features=features,
                               coverage=None, timing=timing, metadata=metadata))
        ObservationListener.deliver(line)
        self.files.append("testcases", line)

    def freeze_spans(self):
        # An interrupted draw bypasses stop_span. Each clone has its own
        # choice position, even if its parent has drawn more since cloning.
        pending = [(self.nodes, self.observed)]
        while pending:
            nodes, spans = pending.pop()
            for span in spans:
                if span[2] is None:
                    span[2] = len(nodes)
            for node in nodes:
                if node["type"] == "clone":
                    pending.append((node["value"], node["constraints"]["spans"]))

    def mark_complete(self, status, origin, summary, detail):
        self.freeze_spans()
        self.status = status
        self.origin = origin
        self.summary, self.detail = summary, detail
        if self.capture and self.phase != "shrink" and not self.defer_observation:
            self.emit_observation()

    def note(self, message):
        self.notes.append(message)
        printer = self.printer(79)
        printer.text(message)
        printer.hard_break()

    def boolean(self, q, forced=None, collection=False):
        # A replay can supply a forced value beyond the tape. A shrink
        # attempt must still stop at the end of its proposed prefix.
        if self.strict_prefix and len(self.nodes) >= len(self.prefix) and not (
                self.replaying and forced is not None):
            self._miss()
        return super().boolean(q, forced, collection)

    def generate_integer(self, min_value, max_value):
        with self.observed_span(label_from_name("hegel.integer")):
            if self.strict_prefix and len(self.nodes) == len(self.prefix):
                self._miss()
            return self.integer(min_value, max_value)

    def generate_boolean(self, p, forced=None):
        if forced is None and p in (0, 1):
            forced = bool(p)
        with self.span("bool"), self.observed_span(label_from_name("hegel.boolean")):
            return self.boolean(p, forced)

    def generate_float(self, width, min_value, max_value, allow_nan, allow_infinity,
                       exclude_min, exclude_max, smallest_nonzero_magnitude):
        narrow = width == 32
        if exclude_min:
            min_value = next_up(min_value, narrow)
        if exclude_max:
            max_value = -next_up(-max_value, narrow)
        return draw_float(self, dict(width=width, lo=min_value, hi=max_value, allow_nan=allow_nan,
                                     allow_infinity=allow_infinity, snm=smallest_nonzero_magnitude))

    def generate_uuid(self, version):
        return self.uuid_bytes(version)

    def generate_ipv6(self):
        from .ipv6 import address
        return address(self).packed

    def generate_ipv4(self):
        from .ipv4 import address
        return address(self, {}).packed

    def generate_bytes(self, minimum, maximum):
        return self.sized(dict(kind="binary", minimum=minimum,
                               maximum=_maximum(minimum, maximum)))

    def generate_string(self, generator):
        return self.sized(generator).encode()

    def new_recursion(self, depth, leaves):
        from .recursion import Recursion
        self.recursive = True
        return Recursion(self, depth, leaves)

    def new_collection(self, minimum, maximum):
        collection = Collection(minimum, _maximum(minimum, maximum))
        self.collections.append(collection)
        return collection


def _target_label(label):
    """Render a label in the diagnostics used by the native core."""
    import unicodedata
    escapes = {'"': '\\"', '\\': '\\\\', '\n': '\\n', '\r': '\\r', '\t': '\\t', '\0': '\\0'}
    def escape(ch):
        if ch in escapes:
            return escapes[ch]
        if not ch.isprintable() or unicodedata.category(ch) in ('Mn', 'Me'):
            return f'\\u{{{ord(ch):x}}}'
        return ch
    return '"' + ''.join(map(escape, label)) + '"'


def _maximum(a, b):
    return (100 if a <= 100 else a+100) if b is None else b


class Collection:
    def __init__(self, a, b):
        self.spec = dict(minimum=a, maximum=b)
        self.count = self.rejected = 0
        self.stop = False

    def more(self, case):
        v = case.more(self.spec, self.count, self.stop)
        self.count += v
        return v

    def reject(self, case, why):
        self.count -= 1
        self.rejected += 1
        if self.rejected > max(3, self.count*2):
            if self.count < self.spec["minimum"]:
                raise AssumeFailed
            self.stop = True


class StringGenerator:
    @staticmethod
    def text(a, b, codec, lo, hi, categories, excluded, include, exclude):
        if (not codec and not lo and hi is None and categories is None
                and excluded in (None, [], ["Cs"]) and not include and not exclude):
            return dict(kind="text", minimum=a, maximum=_maximum(a,b))
        if categories == [] and include and not exclude and not codec:
            return dict(kind="text", alphabet=include, minimum=a, maximum=_maximum(a,b))
        if categories is not None or excluded not in (None, [], ["Cs"]):
            raise InvalidArgument("unsupported character categories")
        try:
            ranges = intervals(codec, lo, hi, include, exclude)
        except ValueError as error:
            raise InvalidArgument(str(error)) from error
        if not ranges and a:
            raise InvalidArgument("empty character domain")
        return dict(kind="text", intervals=ranges, minimum=a, maximum=_maximum(a,b))


class ZoneSource:
    def set_loader(self, loader):
        self.loader = loader

    def declare(self, names):
        self.names = tuple(names)

    def set_version(self, version):
        self._version = version

    def version(self):
        return self._version


def set_default_zone_source(source):
    global default_zone_source
    default_zone_source = source


class Run:
    """Schedule the existing frontend's property callback in-process."""

    def __init__(self, settings, encoded=None, sink=None):
        self.sink = None if sink is None else lambda line: deliver_line(sink, line)
        self.settings = settings
        self.encoded = encoded

    @classmethod
    def start(cls, settings, sink):
        return cls(settings, sink=sink)

    @classmethod
    def start_blob(cls, settings, encoded, sink):
        return cls(settings, encoded, sink)

    def execute(self, callback):
        from .errors import Flaky
        from .observation_files import ObservationFiles
        from .run_statistics import Statistics

        self.statistics = Statistics()
        self.started = time.time()
        self.files = ObservationFiles(self.settings.options["observability"], self.started)
        self.property = getattr(self.settings, "database_key", None) or "<unknown>"
        if location := getattr(self.settings, "location", None):
            _, _, cls, function = location
            self.property = f"{cls}::{function}" if cls else function
        self.show_stats = self.settings.options["show_statistics"]
        try:
            return self._execute(callback)
        except Flaky:
            self.statistics.reason = "test was flaky"
            raise
        finally:
            try:
                if self.show_stats or self.observed():
                    content = self.statistics.describe()
                    if self.show_stats and self.sink is not None:
                        for line in content.splitlines():
                            self.sink(line)
                    line = json.dumps(dict(type="info", title="Hegel Statistics", content=content,
                                           property=self.property, run_start=self.started))
                    ObservationListener.deliver(line)
                    self.files.append("info", line)
            finally:
                self.files.close()

    def observed(self):
        return self.files.destination is not None or bool(ObservationListener.current())

    def capture(self, case):
        case.capture = self.observed()
        case.files = self.files
        case.start = self.started
        case.property = self.property

    def measured(self, callback, case):
        start = time.monotonic()
        result = callback(case)
        if self.show_stats or self.observed():
            self.statistics.record(case, time.monotonic() - start)
        return result

    def _execute(self, callback):
        import secrets
        from .engine import key, mutate
        from .errors import FailedHealthCheck, Unsatisfiable
        from .settings import HealthCheck
        from .randomness import Stream
        from .wire import blob, choices

        options = self.settings.options
        if self.encoded is not None:
            prefix = choices(self.encoded)
            # V1_BLOB_REPLAYS is independent of the generation budget. A
            # different branch in a later call may consume the saved choices.
            first = None
            for _ in range(4):
                case = TestCase(None, prefix)
                case.exact = _ExactReplay()
                case.strict_prefix = True
                case.replaying = True
                outcome = callback(case)
                first = first or case.exact.first
                if outcome.exception is not None:
                    # Replaying a supplied blob does not produce a new recording.
                    return outcome.exception, None
            if first is not None and self.sink is not None and options["verbosity"] != VERBOSITY_QUIET:
                stream, position = first
                where = f" of stream {list(stream)}" if stream else ""
                self.sink("the failure blob did not reproduce: a replay's draws left the recorded "
                          f"choices at position {position}{where}, so the test does not always "
                          "draw as it did when the blob was recorded")
            return None
        if not options["phases"] & PHASE_GENERATE:
            return None
        seed = options["seed"]
        if seed is None:
            seed = 0 if options["derandomize"] else secrets.randbits(64)
        rng = Stream.seeded(seed)
        budget = options["test_cases"]
        valid = invalid = 0
        proposals = iter(())
        seen = set()
        from .targeting import Targets
        targets = Targets(budget)
        failure = None

        def trial(values):
            nonlocal valid, invalid, failure
            probe = TestCase(rng.spawn(), values)
            probe.phase = "target"
            if options["observability_phases"] & PHASE_TARGET:
                self.capture(probe)
            result = self.measured(callback, probe)
            if result.exception is not None:
                failure = probe, result
                return None, True
            if result.status == STATUS_VALID:
                valid += 1
                return probe, False
            invalid += 1
            return None, False

        while valid < budget:
            prefix = next(proposals, None)
            case = TestCase(None if valid + invalid == 0 and budget > 1 else rng.spawn(),
                            prefix or ())
            if options["observability_phases"] & PHASE_GENERATE:
                self.capture(case)
            outcome = self.measured(callback, case)
            if outcome.status == STATUS_VALID:
                valid += 1
                if options["phases"] & PHASE_TARGET:
                    targets.record(case)
                    if targets.due(valid):
                        targets.optimise(valid, valid + invalid, trial)
                        if failure is not None:
                            case, outcome = failure
            tape = [n["value"] for n in case.nodes]
            supported = all(type(x) in (int, bool) for x in tape)
            cloned = any(n["type"] == "clone" for n in case.nodes)
            floating = any(n["type"] == "float" for n in case.nodes)
            if cloned or floating:
                seen.add(key(node_values(case.nodes)))
            elif supported:
                seen.add(key(tape))
            if outcome.exception is not None:
                from .shrink import integer_pair
                from .float_shrink import nan_prefix
                conditional_float = floating and nan_prefix(case.nodes)
                if cloned or ((supported or conditional_float or case.scores.targets)
                              and not options["phases"] & PHASE_SHRINK):
                    from .shrink import chain, sibling_integers
                    depth, leaf = chain(case.nodes)
                    if options["phases"] & PHASE_SHRINK and (
                            sibling_integers(case.nodes) or (depth and integer_pair(leaf)) or
                            (depth and len(leaf) == 1 and leaf[0]["type"] == "integer")):
                        return self.shrink_choices(callback, case, outcome, rng)
                    values = node_values(case.nodes)
                    matches = 0
                    for attempt in range(5):
                        check = TestCase(None, values)
                        check.strict_prefix = check.replaying = True
                        if attempt == 4:
                            check.phase = None
                            # Capture the final visit independently of the generation
                            # mask. Strict replay may still abort after the callback.
                            self.capture(check)
                            check.defer_observation = True
                        confirmed = callback(check)
                        if confirmed.exception is not None and confirmed.origin == outcome.origin:
                            matches += 1
                        elif options["nondeterminism_strictness"] == NONDETERMINISM_ERROR:
                            from .errors import Flaky
                            raise Flaky("The original failure did not reproduce")
                    if matches < 5:
                        message = f"The original failure reproduced on {matches} of 5 replays"
                        if options["verbosity"] != VERBOSITY_QUIET:
                            outcome.exception.add_note(message)
                            if (options["nondeterminism_strictness"] == NONDETERMINISM_WARN
                                    and self.sink is not None):
                                self.sink(message)
                        return outcome.exception, blob(values) if matches else None
                    if check.capture:
                        check.emit_observation()
                    return confirmed.exception, blob(node_values(check.nodes))
                if options["phases"] & PHASE_SHRINK and case.recursive:
                    simple = self.simplify_recursive(callback, case, outcome)
                    if simple is not None:
                        case, outcome = simple
                        tape = [n["value"] for n in case.nodes]
                        supported = True
                if options["phases"] & PHASE_SHRINK and self.is_integer_list(case):
                    return self.shrink_choices(callback, case, outcome, rng, lists=True)
                if (options["phases"] & PHASE_SHRINK and not case.collections
                        and len(case.root_labels) == 1 and len(case.field_labels) == 2
                        and integer_pair(case.nodes)):
                    return self.shrink_choices(callback, case, outcome, rng, product=True)
                if (options["phases"] & PHASE_SHRINK and tape and not case.collections
                        and all(type(v) is int and v >= 0 for v in tape)
                        and tape[0] == len(tape)-1
                        and all(n["type"] == "integer" and n["constraints"]["min_value"] == 0
                                for n in case.nodes)):
                    empty = self.try_counted_branch(callback, case, outcome, rng, tape)
                    if empty is not None:
                        return empty
                if (options["phases"] & PHASE_SHRINK and len(tape) == 1
                        and type(tape[0]) is int):
                    return self.shrink_choices(callback, case, outcome, rng)
                if options["phases"] & PHASE_SHRINK and len(tape) == 1:
                    if case.nodes[0]["type"] == "float":
                        value = real(tape[0][1]) if isinstance(tape[0], list) else tape[0]
                        if not case.nodes[0]["was_forced"]:
                            return self.shrink_choices(callback, case, outcome, rng)
                        if not math.isnan(value):
                            return self.reduce_magnitude(callback, case, outcome, value)
                if conditional_float and options["phases"] & PHASE_SHRINK:
                    return self.shrink_choices(callback, case, outcome, rng)
                if supported and options["phases"] & PHASE_SHRINK and len(tape) > 1:
                    return self.reduce_tape(callback, case, outcome)
                return outcome.exception, blob(node_values(case.nodes))
            if outcome.status == STATUS_VALID:
                if (cloned or supported or floating) and prefix is None and valid >= 10:
                    proposals = mutate(case, rng, seen)
            else:
                invalid += 1
                if (valid < 10 and invalid >= 50
                        and not options["suppress_health_check"] & HC_FILTER_TOO_MUCH):
                    raise FailedHealthCheck("FilterTooMuch", HealthCheck.filter_too_much)
                if invalid > 458 + 100*valid:
                    if not valid:
                        raise Unsatisfiable("No valid test cases")
                    break
            if not tape:
                break
        if valid >= budget:
            self.statistics.reason = f"settings.test_cases={budget}"
        return None

    @staticmethod
    def is_integer_list(case):
        if len(case.collections) != 1:
            return False
        c = case.collections[0]
        if c.spec["minimum"] == c.spec["maximum"] == c.count == 2 and not c.rejected:
            return (len(case.nodes) == 2 and all(n["type"] == "integer" for n in case.nodes)
                    and case.nodes[0]["constraints"]["min_value"] <= 0 <= case.nodes[0]["constraints"]["max_value"]
                    and case.nodes[0]["constraints"] == case.nodes[1]["constraints"])
        if not c.count or c.rejected or len(case.nodes) != 2*c.count+1:
            return False
        flags, items = case.nodes[::2], case.nodes[1::2]
        return (all(n["type"] == "boolean" for n in flags)
                and [n["value"] for n in flags] == [True]*c.count + [False]
                and items[0]["type"] == "integer"
                and items[0]["constraints"]["min_value"] == 0
                and all(n["constraints"] == items[0]["constraints"] for n in items))

    def shrink_choices(self, callback, case, original, rng, lists=False, product=False):
        from .shrink import chain, shrink, sibling_integers
        from .errors import Flaky
        _, leaf = chain(case.nodes)
        if sibling_integers(leaf):
            leaf = leaf[0]["value"]
        bounds = leaf[int(lists)]["constraints"]
        program = dict(kind="list" if lists else "integer", lo=bounds["min_value"],
                       hi=bounds["max_value"])
        if leaf[0]["type"] == "float":
            program.update(kind="float-prefix" if len(leaf) > 1 else "float")
        if product:
            program.update(kind="tuple", reorder=case.field_labels[0] == case.field_labels[1])
        if lists:
            program.update(case.collections[0].spec)
        probe = final = proposed = None

        def evaluate(nodes, phase, extension=None):
            nonlocal probe, final, proposed
            proposed = nodes
            probe = TestCase(extension, node_values(nodes))
            probe.strict_prefix = extension is None
            probe.phase = None if phase == "final" else "shrink"
            if phase != "unreported" and (not probe.phase or
                    self.settings.options["observability_phases"] & PHASE_SHRINK):
                self.capture(probe)
            outcome = self.measured(callback, probe) if phase == "shrink" else callback(probe)
            if program["kind"] == "float-prefix" and phase == "shrink":
                # The property can stop consuming choices when its head changes.
                common = min(len(probe.nodes), len(nodes))
                if not common or probe.nodes[:common] != nodes[:common]:
                    return "reject"
                nodes[:] = probe.nodes
                if outcome.status == STATUS_OVERRUN:
                    return "interrupted"
            elif program["kind"] in ("float", "float-prefix") and probe.nodes != nodes:
                if phase == "shrink":
                    return "reject"
                raise Flaky("The original float draw changed during confirmation")
            if phase == "final":
                final = outcome.exception
            if outcome.exception is not None and outcome.origin == original.origin:
                return "fail"
            if phase in ("unreported", "final"):
                raise Flaky("The original failure did not reproduce")
            return "reject" if outcome.status == STATUS_INVALID else "pass"

        def report(accepted, step=None):
            self.statistics.shrinks += int(accepted)
            if probe.capture:
                if step is not None:
                    # Only stable scalar integer schedules supply pass details.
                    step["misaligned"] = any(
                        actual["type"] != "integer" or (
                            actual["value"] != candidate["value"] and
                            not (actual["constraints"]["min_value"] <= candidate["value"]
                                 <= actual["constraints"]["max_value"]))
                        for candidate, actual in zip(proposed, probe.nodes))
                probe.emit_observation(accepted, step)

        _, result = shrink(program, [dict(choice_nodes=case.nodes)], rng, evaluate, report)
        return final, result["blob"]

    def reduce_magnitude(self, callback, case, outcome, value):
        """Look for a smaller integral magnitude, keeping failure origin and sign."""
        from math import ceil
        from .wire import blob

        sign = -1 if value < 0 else 1
        def probe(magnitude):
            x = type(value)(sign * magnitude)
            fresh = TestCase(None, [x])
            trial = callback(fresh)
            if (trial.exception is not None and trial.origin == outcome.origin
                    and len(fresh.nodes) == 1 and fresh.nodes[0]["value"] == x):
                return trial.exception

        best = outcome.exception
        upper = ceil(min(abs(value), 1 << 53)) if type(value) is float else abs(value)
        left, right = -1, upper
        while right - left > 1:
            mid = (left + right) // 2
            if probe(mid) is None:
                left = mid
            else:
                right = mid
        final = probe(right)
        if final is None:
            final = probe(abs(value))
        else:
            value = type(value)(sign * right)
        return (best if final is None else final), blob([value])

    def simplify_recursive(self, callback, case, outcome):
        """Explore small discrete subtrees before shrinking individual values.

        Branch changes can remove whole strings or collections. Complete a
        prefix with simplest choices, then try flipping one more decision.
        This is a bounded frontend fallback, not the full reference schedule.
        """
        from collections import deque
        from .engine import key
        from .shrink import order

        queue = deque([()])
        seen = set()
        best = None
        initial = tuple(n["value"] for n in case.nodes)
        ceiling = order(initial) if all(type(x) in (int, bool) for x in initial) else (len(initial)+1, ())
        while queue and len(seen) < 200:
            prefix = queue.popleft()
            if len(prefix) >= ceiling[0] or key(prefix) in seen:
                continue
            seen.add(key(prefix))
            fresh = TestCase(None, prefix)
            trial = callback(fresh)
            if (trial.exception is not None and trial.origin == outcome.origin
                    and all(n["type"] in ("boolean", "integer") for n in fresh.nodes)):
                score = order(tuple(n["value"] for n in fresh.nodes))
                if score < ceiling:
                    best = fresh, trial
                    ceiling = score
            path = ()
            for i, node in enumerate(fresh.nodes):
                if node["type"] not in ("boolean", "integer"):
                    break
                if i >= len(prefix) and not node["was_forced"]:
                    if node["type"] == "boolean":
                        queue.append(path + (not node["value"],))
                    elif node["value"] < node["constraints"]["max_value"]:
                        queue.append(path + (node["value"]+1,))
                path += (node["value"],)
        return best

    def try_counted_branch(self, callback, case, original, rng, tape):
        """Try a minimum with up to ten elements. Only the callback can confirm the shape."""
        from .counted import reductions, neighbors, one_element, two_elements, many_elements
        from .errors import Flaky
        from .wire import blob

        def attempt(xs, phase, extend=0, accept=False):
            probe = TestCase(rng.spawn() if extend else None, xs)
            probe.strict_prefix = not extend
            probe.choice_limit = len(xs) + extend
            probe.phase = None if phase == "final" else "shrink"
            if phase != "unreported" and (not probe.phase or
                    self.settings.options["observability_phases"] & PHASE_SHRINK):
                self.capture(probe)
            outcome = self.measured(callback, probe) if phase == "shrink" else callback(probe)
            failed = outcome.exception is not None and outcome.origin == original.origin
            if phase == "shrink" and accept and failed:
                self.statistics.shrinks += 1
            if phase == "shrink" and probe.capture:
                probe.emit_observation(accept and failed)
            if phase != "shrink" and not failed:
                raise Flaky("The original failure did not reproduce")
            return probe, outcome, failed

        def try_longer(hi, second):
            # The one-element prefix passed. Discover the
            # two-element bounds by running the callback.
            class ShapeChanged(Exception):
                pass

            def limit(k):
                constraints = second.get(k)
                if not constraints or "max_value" not in constraints:
                    raise ShapeChanged
                return constraints["max_value"]

            def probe(xs, allowance, accept):
                test, _, reproduced = attempt(xs, "shrink", allowance, accept)
                actual = node_values(test.nodes)
                if len(actual) < 2 or actual[:len(xs)] != xs:
                    raise ShapeChanged
                second[xs[0]] = test.nodes[1]["constraints"]
                if xs[0] < minimum and reproduced:
                    raise ShapeChanged
                if xs[0] == minimum and (len(actual) != minimum+1 or
                        ((accept or not any(xs[1:])) and not reproduced)):
                    raise ShapeChanged
                return actual

            minimum = 2
            shorter = [[1, tape[1]]]
            try:
                # Every nonfailing count gets three random continuations.
                # Stop at the first shorter tape reproducing this origin.
                while True:
                    shorter.extend(probe([minimum-1], 16, False) for _ in range(3))
                    if tape[0] == minimum:
                        break
                    prefix = [minimum, *tape[1:minimum+1]]
                    test, _, matched = attempt(prefix, "shrink", accept=True)
                    if node_values(test.nodes) != prefix:
                        return None
                    shorter.append(prefix)
                    second[minimum] = test.nodes[1]["constraints"]
                    if matched:
                        break
                    minimum += 1
                if minimum == 2:
                    two_elements(tape, hi, limit, probe, shorter)
                else:
                    many_elements(tape, minimum, hi, limit, probe, shorter)
            except ShapeChanged:
                return None
            final, outcome, _ = attempt([minimum] + [0]*minimum, "final")
            return outcome.exception, blob(node_values(final.nodes))

        for _ in range(5):
            attempt(tape, "unreported")
        for xs, accept in reductions(tape):
            probe, _, failed = attempt(xs, "shrink", accept=accept)
            if xs == [0] and not failed and node_values(probe.nodes) == xs:
                hi = case.nodes[0]["constraints"]["max_value"]
                if hi > 10 or len(tape) < 2:
                    return None
                # Discover the second draw's constraints from the actual
                # callback. The initial count can be one in either shape.
                second = {tape[0]: case.nodes[1]["constraints"]}
                def diverges(k):
                    return second.get(k) != second.get(1)

                minimum = 0
                for prefix, extra, adopt in one_element(tape, hi, diverges):
                    trial, _, matched = attempt(prefix, "shrink", extra, adopt)
                    if len(trial.nodes) >= 2:
                        second[prefix[0]] = trial.nodes[1]["constraints"]
                    if prefix[0] == 1 and not extra and (adopt or prefix[1] == 0):
                        if adopt and not matched and node_values(trial.nodes) == prefix:
                            return try_longer(hi, second)
                        if (prefix == [1, 0] and not matched and tape[1] > 0
                                and node_values(trial.nodes) == prefix):
                            minimum = 1
                            break
                        if not matched or node_values(trial.nodes) != prefix:
                            return None
                if minimum:
                    from .counted import finish_single
                    for prefix, extra, adopt in finish_single(tape, hi, diverges, minimum):
                        trial, _, matched = attempt(prefix, "shrink", extra, adopt)
                        if adopt and not matched:
                            return None
                        if len(trial.nodes) >= 2:
                            second[prefix[0]] = trial.nodes[1]["constraints"]
                final, outcome, _ = attempt([1, minimum], "final")
                return outcome.exception, blob(node_values(final.nodes))
            if (accept or xs == [0]) and (not failed or node_values(probe.nodes) != xs):
                return None

        # A scalar and an empty sequence both start with [0]. Observe
        # which probes finish before de-duplicating subsequent attempts.
        complete = set()
        for value, extend in neighbors(tape[0], case.nodes[0]["constraints"]["max_value"]):
            if not extend and value in complete:
                continue
            _, outcome, _ = attempt([value], "shrink", extend=16 if extend else 0)
            if outcome.status != STATUS_OVERRUN:
                complete.add(value)
        final, outcome, _ = attempt([0], "final")
        return outcome.exception, blob(node_values(final.nodes))

    def reduce_tape(self, callback, case, outcome):
        """Fallback for user-defined predicates with multiple discrete draws.

        Probe shorter prefixes and simpler values. A replay may follow a
        different branch, so always compare the resulting choices.
        """
        from .wire import blob
        from .engine import key
        from .shrink import order

        best = tuple(n["value"] for n in case.nodes)
        seen = {key(best)}
        failure = outcome.exception
        boundaries = case.round_boundaries

        def probe(proposal):
            nonlocal best, failure, boundaries
            identity = key(proposal)
            if identity in seen or len(seen) >= 1000:
                return False
            seen.add(identity)
            fresh = TestCase(None, proposal)
            result = callback(fresh)
            if result.exception is None or result.origin != outcome.origin:
                return False
            actual = tuple(n["value"] for n in fresh.nodes)
            if all(type(x) in (bool, int) for x in actual) and order(actual) < order(best):
                boundaries = fresh.round_boundaries
                best, failure = actual, result.exception
                return True
            return False

        while len(seen) < 1000:
            previous = best
            # Remove whole rounds, including rejected ones. A successful
            # replay can change the lengths and eligibility of later rounds.
            if any(probe(best[:lo] + best[hi:])
                   for lo, hi in zip(boundaries, boundaries[1:])):
                continue
            for i in range(len(best)):
                if probe(best[:i]):
                    break
                # Without-replacement sampling uses indices in a shrinking
                # domain. Dropping the last pick may require raising a
                # preceding index to keep the same selected element.
                if i and type(best[i-1]) is int and best[i] is True:
                    if probe(best[:i-1] + (best[i-1]+1, False)):
                        break
            for i in range(len(best)):
                swapped = False
                for j in range(i+1, len(best)):
                    if type(best[i]) is type(best[j]) and best[i] > best[j]:
                        candidate = list(best)
                        candidate[i], candidate[j] = candidate[j], candidate[i]
                        if probe(tuple(candidate)):
                            swapped = True
                            break
                if swapped:
                    break
            for i, x in enumerate(best):
                if type(x) is bool:
                    candidates = (False,)
                elif abs(x) <= 32:
                    candidates = (v for i in range(abs(x)+1) for v in (i, -i))
                else:
                    candidates = (0, 1, -1, 2, -2, x//2, x-1 if x > 0 else x+1)
                for v in candidates:
                    if probe(best[:i] + (v,) + best[i+1:]):
                        break
                if i >= len(best)-1:
                    break
            if previous == best:
                break
        # Publish the final tape, including when a specialized reducer
        # deferred to this fallback after trying a different branch.
        check = TestCase(None, best)
        check.phase = None
        self.capture(check)
        final = callback(check)
        if final.exception is not None and final.origin == outcome.origin:
            failure = final.exception
        return failure, blob(best)
