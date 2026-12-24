# A discarded empty sibling still changes the ordinal

High priority safety and reachability. Pinned Python 0.6.1 and core
0.53.8, seed zero, one case, generation only. Open a span labelled
one, draw the singleton integer three and close it. Repeat the span
with seven. Raise KeyError on the first callback and ValueError on
later callbacks. With quiet confirmation the graph arrives after 32
calls. A constant ValueError yields a flat recording after six.

Replay with each integer widened to zero through nine and a failure
after both draws. Inserting an empty span labelled one before the first
draw leaves no completed draws on 29 attempts, including when that span
is discarded. Inserting it between spans delivers only three. An empty
span labelled two between siblings leaves both draws available on the
first attempt. Nesting the second value under one extra same-label span
stops after three. The ordinary tape delivers both values in every case.

The pinned [address construction](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/graph.rs#L86-L131)
counts earlier siblings with the same label. F280 checks clone streams
on ordinary tapes. Here only an empty span moves the address, with no
change to the number, kind, order or bounds of the requests.
