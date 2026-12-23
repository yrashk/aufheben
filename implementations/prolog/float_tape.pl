:- module(float_tape, [float_blob/2, read_float_bits/2]).
:- use_module(ieee).
:- use_module(library(base64)).
:- use_module(library(zlib)).

% A single V1 float is a little-endian count, a type tag and eight
% binary64 bytes. Always emit the raw envelope, even on compressed input.
float_blob(Raw,Blob) :-
    ( Raw=nan(Bits) ->
        integer(Bits), between(0,0xffffffffffffffff,Bits),
        Bits /\ 0x7fffffffffffffff > 0x7ff0000000000000
    ; float(Raw), \+ float_class(Raw,nan), pattern(64,Raw,Bits) ),
    bytes(8,Bits,Word),
    string_codes(Data,[0,1,0,0,0,2|Word]),
    base64_encoded(Data,Blob,[encoding(octet)]).

bytes(0,0,[]) :- !.
bytes(N,Bits,[B|Bs]) :-
    B is Bits /\ 255, Rest is Bits>>8, K is N-1, bytes(K,Rest,Bs).

read_float_bits(Blob,Bits) :-
    string(Blob), string_length(Blob,N), N=<65536,
    catch(decode(Blob,Bits),error(syntax_error(_),_),fail).

decode(Blob,Bits) :-
    base64_encoded(Data,Blob,[encoding(octet)]),
    base64_encoded(Data,Canonical,[encoding(octet)]), Canonical==Blob,
    string_codes(Data,[Mode|Body]),
    payload(Mode,Body,[1,0,0,0,2|Bytes]),
    length(Bytes,8), word(Bytes,Bits).

payload(0,Body,Body).
payload(1,Body,Bytes) :-
    string_codes(Data,Body),
    catch(setup_call_cleanup(open_string(Data,In),
        inflate(In,Bytes),close(In)),error(io_error(_,_),_),fail).

% Read at most one extra byte to reject overlong records without expanding
% an unbounded stream. The read must reach the zlib checksum and EOF.
inflate(In,Bytes) :-
    setup_call_cleanup(zopen(In,Z,[format(deflate),close_parent(false)]),
        read_string(Z,14,Payload),close(Z)),
    get_code(In,-1), string_codes(Payload,Bytes).

word([],0).
word([B|Bs],Bits) :- word(Bs,Rest), Bits is (Rest<<8)+B.
