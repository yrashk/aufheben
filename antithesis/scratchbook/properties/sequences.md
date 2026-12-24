# Sequence output and silent draws

The [driver](../../../baselines/python_history.py#L1958-L2016) and
[model](../../../properties/public_history.py#L3881-L3928) start at k=2,
seed zero, budget one. The mutation test uses two generated recordings.

* F479 integrity. Replay AAEAAAAACgEAAAAH. The outer separator contributes
  to the width of a line holding the [inner sequence](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/pretty.py#L174-L205).
  Compare conditional markers at widths eight, seven and six.
* F480 recovery. Commit a [comment](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/pretty.py#L123-L140)
  after the first item. Retain both breaks even with generous width.
  Roll back the comment and check both delimiters and the comma.
* F481 wildcard. Replay AAMAAAABAAEBAQA=. A
  [disabled sink](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/pretty.py#L75-L89)
  requires a printable generator while [silent dispatch](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/test_case.py#L258-L271)
  can consume both bits. Add a printer to item two and check the suffix.

[Primary](../../../properties/reports/public-sequences.json) and
[fresh](../../../properties/reports/public-sequences-fresh.json)
scores cover ASCII text. Unicode display widths and multiple comments
on one line are outside this model.
