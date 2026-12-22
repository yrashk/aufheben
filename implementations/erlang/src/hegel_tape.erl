-module(hegel_tape).
-export([encode/1,decode/1]).
-define(LIMIT,16777216).

encode(Values) ->
    Raw = iolist_to_binary([<<(length(Values)):32/little>>,[item(X) || X <- Values]]),
    Packed = zlib:compress(Raw),
    base64:encode(if byte_size(Packed) < byte_size(Raw) -> <<1,Packed/binary>>;
                     true -> <<0,Raw/binary>> end).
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
    parse(Rest,Count,[]).
inflate(Z,Data,Left,Acc) ->
    {Status,Out} = zlib:safeInflate(Z,Data),
    Remaining = Left-iolist_size(Out),
    true = Remaining >= 0,
    case Status of
        finished -> iolist_to_binary(lists:reverse([Out|Acc]));
        continue -> inflate(Z,<<>>,Remaining,[Out|Acc])
    end.
parse(_,0,Acc) -> lists:reverse(Acc);
parse(<<1,B,Rest/binary>>,N,Acc) -> parse(Rest,N-1,[B /= 0|Acc]);
parse(<<0,10,Size:32/little,Rest/binary>>,N,Acc) -> signed(Rest,Size,N,Acc);
parse(<<0,T,Rest/binary>>,N,Acc) when T < 5 -> signed(Rest,1 bsl T,N,Acc);
parse(<<0,T,Data/binary>>,N,Acc) when T < 10 ->
    Size = 1 bsl (T-5),
    <<X:Size/little-unit:8,Rest/binary>> = Data,
    parse(Rest,N-1,[X|Acc]).
signed(Data,Size,N,Acc) ->
    <<X:Size/little-signed-unit:8,Rest/binary>> = Data,
    parse(Rest,N-1,[X|Acc]).
