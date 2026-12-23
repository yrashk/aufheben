# Logtalk implementation notes

**From scratch.** [hegel.lgt](hegel.lgt) defines a message-based property
runner for the SWI-Prolog backend. [loader.pl](loader.pl) loads the shared
[SWI-Prolog engine](../prolog/NATIVE.md) into that same process. The
property loop calls its sampler and sends `holds/1` to a Logtalk object.
The JSON-lines tests call the same Prolog protocol through a Logtalk
message. These results measure a shared engine. There is no upstream
Logtalk binding in the pinned inventory.
