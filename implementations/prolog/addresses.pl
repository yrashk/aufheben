:- module(addresses, [address/5]).
:- use_module(sampler).
:- use_module(library(lists)).

% The grammar emits the raw choices. The child RNG travels separately
% through the grammar, so formatted output never replaces a choice.
address(G,X,Nodes,S0,S) :- phrase(fields(G,X,S0,S),Nodes).

field(L,H,X,S0,S) --> [integer(L,H,X)], { choose(integer(L,H),X,S0,S) }.

fields(ipv4,X,S0,S) --> ip(32,X,S0,S).
fields(ipv4(Base,Prefix),X,S0,S) -->
    { between(0,32,Prefix), between(0,0xffffffff,Base),
      Size is 1<<(32-Prefix), Base mod Size =:= 0, Hi is Base+Size-1 },
    field(Base,Hi,V,S0,S), { dotted(V,X) }.
fields(ipv6(false),X,S0,S) --> ip(128,X,S0,S).
fields(ipv6(true),X,S0,S) -->
    field(0,1,V,S0,S1), { ( V=0 -> Width=32 ; Width=128 ) }, ip(Width,X,S1,S).
fields(uuid(Version,AllowNil),X,S0,S) -->
    { between(0,5,Version) },
    nil_flag(AllowNil,Nil,S0,S1),
    ( {Nil=true} -> { V=0, S=S1 }
    ; words(Bits,S1,S), { stamp(Version,Bits,V) } ),
    { hex128(V,X) }.

nil_flag(false,false,S,S) --> [].
nil_flag(true,Nil,S0,S) -->
    [boolean(0.1,Nil)], { choose(boolean(0.1),Nil,S0,S) }.

stamp(0,Bits,V) :- V is max(1,Bits).
stamp(Version,Bits,V) :-
    Version>0,
    V is (Bits /\ \ ((15<<76) \/ (3<<62))) \/ (Version<<76) \/ (2<<62).

words(V,S0,S) -->
    field(0,0xffffffffffffffff,A,S0,S1), field(0,0xffffffffffffffff,B,S1,S),
    { V is (A<<64)+B }.

ip(Width,X,S0,S) -->
    field(0,1,Special,S0,S1),
    ( {Special=1} ->
        { networks(Width,Nets), length(Nets,N), Last is N-1 },
        field(0,Last,I,S1,S2),
        { nth0(I,Nets,Base/Prefix), Hi is (1<<(Width-Prefix))-1 },
        field(0,Hi,Offset,S2,S), { V is Base+Offset }
    ; random_ip(Width,V,S1,S) ),
    { ( Width=32 -> dotted(V,X) ; hex128(V,X) ) }.

random_ip(32,V,S0,S) -->
    field(0,255,A,S0,S1), field(0,255,B,S1,S2),
    field(0,255,C,S2,S3), field(0,255,D,S3,S),
    { V is (A<<24)+(B<<16)+(C<<8)+D }.
random_ip(128,V,S0,S) --> words(V,S0,S).

dotted(V,X) :-
    A is V>>24, B is (V>>16) /\ 255, C is (V>>8) /\ 255, D is V /\ 255,
    format(string(X),'~d.~d.~d.~d',[A,B,C,D]).
hex128(V,X) :- format(string(X),'~|~`0t~16r~32+',[V]).

% Network base and prefix in Hegel special.rs order. See LICENSE.hegel.
networks(32, [
    0x00000000/8,  % 0.0.0.0/8
    0x0a000000/8,  % 10.0.0.0/8
    0x64400000/10,  % 100.64.0.0/10
    0x7f000000/8,  % 127.0.0.0/8
    0xa9fe0000/16,  % 169.254.0.0/16
    0xac100000/12,  % 172.16.0.0/12
    0xc0000000/24,  % 192.0.0.0/24
    0xc0000000/29,  % 192.0.0.0/29
    0xc0000008/32,  % 192.0.0.8/32
    0xc0000009/32,  % 192.0.0.9/32
    0xc000000a/32,  % 192.0.0.10/32
    0xc00000aa/32,  % 192.0.0.170/32
    0xc00000ab/32,  % 192.0.0.171/32
    0xc0000200/24,  % 192.0.2.0/24
    0xc01fc400/24,  % 192.31.196.0/24
    0xc034c100/24,  % 192.52.193.0/24
    0xc0586300/24,  % 192.88.99.0/24
    0xc0a80000/16,  % 192.168.0.0/16
    0xc0af3000/24,  % 192.175.48.0/24
    0xc6120000/15,  % 198.18.0.0/15
    0xc6336400/24,  % 198.51.100.0/24
    0xcb007100/24,  % 203.0.113.0/24
    0xf0000000/4,  % 240.0.0.0/4
    0xffffffff/32]).  % 255.255.255.255/32
networks(128, [
    0x00000000000000000000000000000001/128,  % ::1/128
    0x00000000000000000000000000000000/128,  % ::/128
    0x00000000000000000000ffff00000000/96,  % ::ffff:0.0.0.0/96
    0x0064ff9b000000000000000000000000/96,  % 64:ff9b::/96
    0x0064ff9b000100000000000000000000/48,  % 64:ff9b:1::/48
    0x01000000000000000000000000000000/64,  % 100::/64
    0x20010000000000000000000000000000/23,  % 2001::/23
    0x20010000000000000000000000000000/32,  % 2001::/32
    0x20010001000000000000000000000001/128,  % 2001:1::1/128
    0x20010001000000000000000000000002/128,  % 2001:1::2/128
    0x20010002000000000000000000000000/48,  % 2001:2::/48
    0x20010003000000000000000000000000/32,  % 2001:3::/32
    0x20010004011200000000000000000000/48,  % 2001:4:112::/48
    0x20010010000000000000000000000000/28,  % 2001:10::/28
    0x20010020000000000000000000000000/28,  % 2001:20::/28
    0x20010db8000000000000000000000000/32,  % 2001:db8::/32
    0x20020000000000000000000000000000/16,  % 2002::/16
    0x2620004f800000000000000000000000/48,  % 2620:4f:8000::/48
    0xfc000000000000000000000000000000/7,  % fc00::/7
    0xfe800000000000000000000000000000/10]).  % fe80::/10
