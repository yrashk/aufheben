-module(hegel_addresses).
-export([ipv4/1, ipv4/3, ipv6/1, ip/1, uuid/3]).

%% Ordered networks from libhegel special.rs (MIT, see LICENSE.hegel).
%% Each pair gives the base and number of host bits.
-define(V4, {
    {16#00000000, 24},
    {16#0a000000, 24},
    {16#64400000, 22},
    {16#7f000000, 24},
    {16#a9fe0000, 16},
    {16#ac100000, 20},
    {16#c0000000, 8},
    {16#c0000000, 3},
    {16#c0000008, 0},
    {16#c0000009, 0},
    {16#c000000a, 0},
    {16#c00000aa, 0},
    {16#c00000ab, 0},
    {16#c0000200, 8},
    {16#c01fc400, 8},
    {16#c034c100, 8},
    {16#c0586300, 8},
    {16#c0a80000, 16},
    {16#c0af3000, 8},
    {16#c6120000, 17},
    {16#c6336400, 8},
    {16#cb007100, 8},
    {16#f0000000, 28},
    {16#ffffffff, 0}
}).
-define(V6, {
    {16#00000000000000000000000000000001, 0},
    {16#00000000000000000000000000000000, 0},
    {16#00000000000000000000ffff00000000, 32},
    {16#0064ff9b000000000000000000000000, 32},
    {16#0064ff9b000100000000000000000000, 80},
    {16#01000000000000000000000000000000, 64},
    {16#20010000000000000000000000000000, 105},
    {16#20010000000000000000000000000000, 96},
    {16#20010001000000000000000000000001, 0},
    {16#20010001000000000000000000000002, 0},
    {16#20010002000000000000000000000000, 80},
    {16#20010003000000000000000000000000, 96},
    {16#20010004011200000000000000000000, 80},
    {16#20010010000000000000000000000000, 100},
    {16#20010020000000000000000000000000, 100},
    {16#20010db8000000000000000000000000, 96},
    {16#20020000000000000000000000000000, 112},
    {16#2620004f800000000000000000000000, 80},
    {16#fc000000000000000000000000000000, 121},
    {16#fe800000000000000000000000000000, 118}
}).

field(TC,High) -> hegel:choice(TC,{raw_integer,0,High}).
word(TC) -> field(TC,(1 bsl 64)-1).
words(TC) -> <<(word(TC)):64,(word(TC)):64>>.

special(TC,Networks) ->
    {Base,Bits} = element(1+field(TC,tuple_size(Networks)-1),Networks),
    Base + field(TC,(1 bsl Bits)-1).

unpack4(<<A,B,C,D>>) -> {A,B,C,D}.

ipv4(TC) ->
    case field(TC,1) of
        0 -> {field(TC,255),field(TC,255),field(TC,255),field(TC,255)};
        1 -> unpack4(<<(special(TC,?V4)):32>>)
    end.

ipv4(TC,Low,High) ->
    unpack4(<<(hegel:choice(TC,{raw_integer,Low,High})):32>>).

ipv6(TC) ->
    Bytes = case field(TC,1) of
        0 -> words(TC);
        1 -> <<(special(TC,?V6)):128>>
    end,
    list_to_tuple([Part || <<Part:16>> <= Bytes]).

ip(TC) ->
    case field(TC,1) of
        0 -> ipv4(TC);
        1 -> ipv6(TC)
    end.

uuid(TC,Version,AllowNil) ->
    case AllowNil andalso hegel:choice(TC,{raw_boolean,0.1}) of
        true -> <<0:128>>;
        false when Version == undefined -> max(<<1:128>>,words(TC));
        false ->
            <<A:48,_:4,B:12,_:2,C:62>> = words(TC),
            <<A:48,Version:4,B:12,2:2,C:62>>
    end.
