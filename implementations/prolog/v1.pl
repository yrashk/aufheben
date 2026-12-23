:- module(v1, [read_payload/3, raw_blob/2]).
:- use_module(library(base64)).
:- use_module(library(zlib)).

raw_blob(Bytes,Blob) :-
    string_codes(Data,[0|Bytes]),
    base64_encoded(Data,Blob,[encoding(octet)]).

read_payload(Blob,Limit,Payload) :-
    string(Blob),
    catch(decode(Blob,Limit,Payload),error(syntax_error(_),_),fail).

decode(Blob,Limit,Payload) :-
    base64_encoded(Data,Blob,[encoding(octet)]),
    base64_encoded(Data,Canonical,[encoding(octet)]), Canonical==Blob,
    string_codes(Data,[Mode|Body]),
    payload(Mode,Body,Limit,Payload).

payload(0,Body,Limit,Body) :- length(Body,N), N=<Limit.
payload(1,Body,Limit,Bytes) :-
    string_codes(Data,Body),
    catch(setup_call_cleanup(open_string(Data,In),
        inflate(In,Limit,Bytes),close(In)),error(io_error(_,_),_),fail).

% Read one extra byte to detect overlong streams without expanding them.
inflate(In,Limit,Bytes) :-
    Cap is Limit+1,
    setup_call_cleanup(zopen(In,Z,[format(deflate),multi_part(false),close_parent(false)]),
        read_string(Z,Cap,Payload),close(Z)),
    string_length(Payload,N), N=<Limit, string_codes(Payload,Bytes).
