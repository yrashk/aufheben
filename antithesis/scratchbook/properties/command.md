# Command-line replay and printing

The [prior audit](../existing-assertions.md) at 02a29cb1 lacked
[main](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/runner.py#L856-L1012)
and the [base print_as_call error](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/base.py#L189-L204).
Use k=2 and budget one. Save seed zero and seed one respectively
as `AAEAAAAACgEAAAAH` and `AAEAAAAACgEAAAAF`.

* F458 integrity. Swap decorator and CLI blobs with a predicate failing
  only at seven after mapping. Compare four misses before or after
  the failure. Duplicate the same blob and preserve both group members.
  Check the [replay loop](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/runner.py#L372-L406)
  with both predicates removed.
* F459 recovery. Override seed zero with one and then omit the option.
  Retry the same wrapper after a malformed seed. Prioritize the missing
  native settings parser. Pin [engine identity](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/__init__.py#L142-L144)
  separately.
* F460 wildcard. Move [pretty_print](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/pretty.py#L314-L317)
  outside the mapped call. Check callback order and input, then remove
  the mapping while retaining the request for a call representation.

[Driver](../../../baselines/python_history.py#L1511-L1573),
[model](../../../properties/public_history.py#L3412-L3509),
[primary](../../../properties/reports/public-command.json) and
[fresh](../../../properties/reports/public-command-fresh.json).
Scope is explicit argument lists on CPython 3.12 with 80 columns.
Host profile files and shell quoting are outside these tests.
