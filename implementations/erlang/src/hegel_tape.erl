-module(hegel_tape).
-export([encode/1,decode/1,value/1]).
-define(LIMIT,16777216).

encode(Values) ->
    Raw = iolist_to_binary([<<(length(Values)):32/little>>,[item(X) || X <- Values]]),
    Packed = hegel_short_deflate:pack(Raw),
    base64:encode(if byte_size(Packed) < byte_size(Raw) -> <<1,Packed/binary>>;
                     true -> <<0,Raw/binary>> end).
%% UTF-8 strings and arbitrary octets are both binaries on the BEAM.
value(#{type := K,value := V}) when K == bytes; K == string -> {K,V};
value(#{type := clone,value := Nodes}) -> {clone,lists:map(fun value/1,Nodes)};
value(#{value := V}) -> V.

item({clone,Xs}) -> [<<5,(length(Xs)):32/little>>,[item(X) || X <- Xs]];
item(X) when is_float(X); element(1,X) == ieee -> <<2,(hegel_floats:bits(X)):64/little>>;
item({bytes,B}) -> <<3,(byte_size(B)):32/little,B/binary>>;
item({raw_string,Data}) -> <<4,(byte_size(Data) div 4):32/little,Data/binary>>;
item({string,S}) ->
    Data = unicode:characters_to_binary(S,utf8,{utf32,little}),
    <<4,(byte_size(Data) div 4):32/little,Data/binary>>;
item(true) -> <<1,1>>;
item(false) -> <<1,0>>;
item(X) ->
    N = hegel_stream:width(X) div 8+1,
    <<0,10,N:32/little,X:N/little-signed-unit:8>>.

decode(Input) when byte_size(Input) =< 2*?LIMIT ->
    <<Count:32/little,Rest/binary>> = case base64:decode(Input) of
        <<0,Data/binary>> when byte_size(Data) =< ?LIMIT -> Data;
        <<1,Data/binary>> ->
            Z = zlib:open(),
            try
                ok = zlib:inflateInit(Z),
                Out = inflate(Z,Data,?LIMIT,[]),
                ok = zlib:inflateEnd(Z), Out
            after zlib:close(Z) end
    end,
    {Values,_} = parse(Rest,Count,[],0), Values.
inflate(Z,Data,Left,Acc) ->
    {Status,Out} = zlib:safeInflate(Z,Data),
    Remaining = Left-iolist_size(Out),
    true = Remaining >= 0,
    case Status of
        finished -> iolist_to_binary(lists:reverse([Out|Acc]));
        continue -> inflate(Z,<<>>,Remaining,[Out|Acc])
    end.
parse(Data,0,Acc,_) -> {lists:reverse(Acc),Data};
parse(<<5,Count:32/little,Data/binary>>,N,Acc,D) when D<100 ->
    {Children,Rest} = parse(Data,Count,[],D+1),
    parse(Rest,N-1,[{clone,Children}|Acc],D);
parse(<<2,B:64/little,Rest/binary>>,N,Acc,D) ->
    parse(Rest,N-1,[hegel_floats:real(B)|Acc],D);
parse(<<3,Size:32/little,B:Size/binary,Rest/binary>>,N,Acc,D) ->
    parse(Rest,N-1,[{bytes,B}|Acc],D);
parse(<<4,Size:32/little,Data:Size/binary-unit:32,Rest/binary>>,N,Acc,D) ->
    %% V1 only checks the u32 count here. A non-scalar suffix is legal
    %% when unused. Only a valid string can satisfy a text draw.
    Item = case unicode:characters_to_binary(Data,{utf32,little},utf8) of
        S when is_binary(S) -> {string,S};
        _ -> {raw_string,Data}
    end,
    parse(Rest,N-1,[Item|Acc],D);
parse(<<1,B,Rest/binary>>,N,Acc,D) -> parse(Rest,N-1,[B /= 0|Acc],D);
parse(<<0,10,Size:32/little,Rest/binary>>,N,Acc,D) -> signed(Rest,Size,N,Acc,D);
parse(<<0,T,Rest/binary>>,N,Acc,D) when T < 5 -> signed(Rest,1 bsl T,N,Acc,D);
parse(<<0,T,Data/binary>>,N,Acc,D) when T < 10 ->
    Size = 1 bsl (T-5),
    <<X:Size/little-unit:8,Rest/binary>> = Data,
    parse(Rest,N-1,[X|Acc],D).
signed(Data,Size,N,Acc,D) ->
    <<X:Size/little-signed-unit:8,Rest/binary>> = Data,
    parse(Rest,N-1,[X|Acc],D).
