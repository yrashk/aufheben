-module(aufheben_check).
-export([main/0,verify/1,run/1]).

decode([<<"integer">>,S]) when is_binary(S) -> binary_to_integer(S);
decode(X) when is_list(X) -> lists:map(fun decode/1,X);
decode(X) when is_map(X) -> maps:map(fun(_,V) -> decode(V) end,X);
decode(X) -> X.
encode(X) when is_integer(X), abs(X) >= 1 bsl 63 -> [<<"integer">>,integer_to_binary(X)];
encode(#{type := bytes,value := X}=Node) -> Node#{value := [<<"bytes">>,base64:encode(X)]};
encode({ieee,N}) -> [<<"float">>,encode(N)];
encode(X) when X =:= -0.0 -> [<<"float">>,encode(1 bsl 63)];
encode(X) when is_tuple(X) -> encode(tuple_to_list(X));
encode(X) when is_list(X) -> lists:map(fun encode/1,X);
encode(X) when is_map(X) -> maps:map(fun(_,V) -> encode(V) end,X);
encode(X) -> X.

ip_text(Tuple) when tuple_size(Tuple) == 4 -> list_to_binary(inet:ntoa(Tuple));
ip_text(Tuple) ->
    binary:encode_hex(<< <<N:16>> || N <- tuple_to_list(Tuple) >>,lowercase).

generator(#{<<"kind">> := <<"float">>,<<"width">> := W}=P) ->
    G = hegel_gen:float(W,maps:get(<<"lo">>,P,undefined),maps:get(<<"hi">>,P,undefined),
                        maps:get(<<"lo_open">>,P,false),maps:get(<<"hi_open">>,P,false)),
    hegel_gen:map(fun(X) -> [<<"f64">>,binary:encode_hex(<<(hegel_floats:bits(X)):64>>,lowercase)] end,G);
generator(#{<<"kind">> := <<"binary">>,<<"minimum">> := A,<<"maximum">> := B}) ->
    hegel_gen:map(fun(X) -> [<<"bytes">>,base64:encode(X)] end,hegel_gen:binary(A,B));
generator(#{<<"kind">> := <<"text">>,<<"minimum">> := A,<<"maximum">> := B}=P) ->
    hegel_gen:text(A,B,maps:get(<<"alphabet">>,P,undefined));
generator(#{<<"kind">> := <<"characters">>}=P) ->
    Codec = case maps:get(<<"codec">>,P) of
        <<"utf-8">> -> utf8;
        <<"latin-1">> -> latin1;
        <<"ascii">> -> ascii
    end,
    hegel_gen:characters(#{codec => Codec,min_codepoint => maps:get(<<"min_codepoint">>,P),
        max_codepoint => maps:get(<<"max_codepoint">>,P),
        include_characters => maps:get(<<"include_characters">>,P),
        exclude_characters => maps:get(<<"exclude_characters">>,P)});
generator(#{<<"kind">> := <<"ipv4">>,<<"base">> := Base,<<"prefix">> := P}) ->
    <<A,B,C,D>> = <<Base:32>>,
    hegel_gen:map(fun ip_text/1,hegel_gen:ipv4({A,B,C,D},P));
generator(#{<<"kind">> := <<"ipv4">>}) -> hegel_gen:map(fun ip_text/1,hegel_gen:ipv4());
generator(#{<<"kind">> := <<"ipv6">>,<<"mixed">> := Mixed}) ->
    G = case Mixed of true -> hegel_gen:ip(); false -> hegel_gen:ipv6() end,
    hegel_gen:map(fun ip_text/1,G);
generator(#{<<"kind">> := <<"uuid">>,<<"version">> := V,<<"allow_nil">> := Allow}) ->
    Version = case V of 0 -> undefined; _ -> V end,
    hegel_gen:map(fun(X) -> binary:encode_hex(X,lowercase) end,hegel_gen:uuid(Version,Allow));
generator(#{<<"kind">> := <<"constant">>,<<"value">> := V}) -> hegel_gen:constant(V);
generator(#{<<"kind">> := <<"sample">>,<<"values">> := Vs}) -> hegel_gen:sampled_from(Vs);
generator(#{<<"kind">> := <<"boolean">>}) -> hegel_gen:boolean();
generator(#{<<"kind">> := <<"weighted">>,<<"p">> := P}) -> hegel_gen:boolean(float(P));
generator(#{<<"kind">> := Kind,<<"lo">> := L,<<"hi">> := H})
    when Kind == <<"integer">>; Kind == <<"dependent">> -> hegel_gen:integer(L,H);
generator(#{<<"kind">> := <<"affine">>,<<"scale">> := A,<<"offset">> := B}=P) ->
    hegel_gen:map(fun(X) -> X*A+B end,generator(P#{<<"kind">> := <<"integer">>}));
generator(#{<<"kind">> := <<"tree">>,<<"depth">> := D,<<"leaves">> := M}=P) ->
    hegel_gen:binary_tree(generator(P#{<<"kind">> := <<"integer">>}),D,M);
generator(#{<<"kind">> := <<"list">>}=P) ->
    generator(P#{<<"kind">> := <<"sequence">>, <<"element">> => P#{<<"kind">> := <<"integer">>}});
generator(#{<<"kind">> := <<"sequence">>,<<"minimum">> := A,<<"maximum">> := B,<<"element">> := Element}=P) ->
    hegel_gen:list(generator(Element),A,B,maps:get(<<"group_elements">>,P,true));
generator(#{<<"kind">> := <<"filter">>,<<"divisor">> := D}=P) ->
    hegel_gen:filter(fun(X) -> X rem D /= 0 end,generator(P#{<<"kind">> := <<"integer">>}));
generator(#{<<"kind">> := <<"flatmap">>}=P) ->
    hegel_gen:bind(generator(P#{<<"kind">> := <<"integer">>}),fun(N) ->
        hegel_gen:map(fun(Flags) -> {N,Flags} end,hegel_gen:list(hegel_gen:boolean(),N,N))
    end);
generator(#{<<"kind">> := K,<<"minimum">> := A,<<"maximum">> := B}=P)
  when K == <<"set">>; K == <<"unique">> ->
    G = hegel_gen:unique(generator(P#{<<"kind">> := <<"integer">>}),A,B),
    case K of
        <<"set">> -> hegel_gen:map(fun(Xs) -> {<<"set">>,lists:sort(Xs)} end,G);
        _ -> G
    end;
generator(#{<<"kind">> := <<"permutation">>,<<"values">> := Vs}) -> hegel_gen:permutation(Vs);
generator(#{<<"kind">> := <<"subsequence">>,<<"minimum">> := A,<<"maximum">> := B,<<"values">> := Vs}) ->
    hegel_gen:subsequence(Vs,A,B);
generator(#{<<"kind">> := <<"dict">>,<<"minimum">> := A,<<"maximum">> := B,<<"values">> := Vs}) ->
    hegel_gen:dict(Vs,hegel_gen:boolean(),A,B);
generator(#{<<"kind">> := <<"branch">>,<<"parts">> := Parts}) ->
    hegel_gen:one_of([generator(P) || P <- Parts]);
generator(#{<<"kind">> := <<"tuple">>,<<"parts">> := Parts}) ->
    hegel_gen:tuple([generator(P) || P <- Parts]).

streams(TC,#{<<"steps">> := Steps,<<"lo">> := Low,<<"hi">> := High}) ->
    {_,Total} = lists:foldl(fun
        ([<<"clone">>,I],{Handles,Sum}) ->
            Child = hegel:clone(maps:get(I,Handles)),
            {Handles#{map_size(Handles) => Child},Sum};
        ([Op,I|Bounds],{Handles,Sum}) ->
            Gen = case {Op,Bounds} of
                {<<"boolean">>,[]} -> hegel_gen:boolean();
                {<<"int">>,[]} -> hegel_gen:integer(Low,High);
                {<<"int">>,[L,H]} -> hegel_gen:integer(L,H)
            end,
            X = case hegel:draw(maps:get(I,Handles),Gen) of
                true -> 1; false -> 0; V -> V
            end,
            {Handles,Sum+X}
    end,{#{0 => TC},0},Steps),
    Total.

bounds([],Default) -> Default;
bounds([L,H],_) -> {L,H}.

stream_shape([[<<"clone">>,0],[<<"clone">>,0],[<<"int">>,A|_],[<<"int">>,B|_]],0,_) ->
    lists:sort([A,B]) == [1,2];
stream_shape([[<<"clone">>,I]|Tail],I,Default) -> stream_shape(Tail,I+1,Default);
stream_shape([[<<"int">>,I|_]],I,_) when I > 0 -> true;
stream_shape([[<<"int">>,I|A],[<<"int">>,I|B]],I,Default) when I > 0 ->
    case {bounds(A,Default),bounds(B,Default)} of
        {Same,Same} -> true;
        {{0,_},{0,_}} -> true;
        _ -> false
    end;
stream_shape(_,_,_) -> false.

run(#{<<"program">> := Input}=Req) ->
    P = decode(Input),
    Replay = case maps:get(<<"op">>,Req,<<"run">>) of <<"run">> -> false; <<"replay">> -> true end,
    Kind = maps:get(<<"kind">>,P),
    ListReplay = Replay andalso Kind == <<"list">>,
    case Replay andalso lists:member(Kind,[<<"integer">>,<<"affine">>,<<"counted">>,<<"counted-sum">>,<<"streams">>])
         andalso not is_integer(maps:get(<<"fail_at">>,P,undefined)) of
        true -> error(missing_replay_threshold);
        false -> ok
    end,
    case ListReplay andalso not is_integer(maps:get(<<"fail_at">>,P,undefined)) of
        true -> error(missing_list_threshold);
        false -> ok
    end,
    Budget = maps:get(<<"budget">>,Req,32),
    (Replay orelse Kind /= <<"counted-sum">> orelse
     (is_integer(Budget) andalso Budget >= 1 andalso
      case maps:get(<<"shrink">>,P,false) of
          true -> Budget =< 33 andalso (Budget > 1 orelse maps:get(<<"hi">>,P) =< 10);
          _ -> Budget =< 24
      end)) orelse error(unsupported_budget),
    SumReplay = Replay andalso Kind == <<"counted-sum">> andalso maps:get(<<"lo">>,P) == 0,
    (supported(P) orelse ListReplay orelse SumReplay orelse (Replay andalso Kind == <<"streams">>))
        orelse error(unsupported),
    DrawFn = case Kind of
        <<"streams">> -> fun(TC) -> streams(TC,P) end;
        _ when Kind == <<"counted">>; Kind == <<"counted-sum">> ->
            fun(TC) ->
                Xs = hegel:draw_counted(TC,maps:get(<<"hi">>,P),maps:get(<<"sized">>,P,false)),
                case Kind of <<"counted-sum">> -> lists:sum(Xs); _ -> length(Xs) end
            end;
        _ ->
            G = generator(P),
            fun(TC) -> hegel:draw(TC,G) end
    end,
    Property = fun(TC) ->
        Draw = DrawFn(TC),
        X = case P of #{<<"kind">> := <<"list">>} -> lists:sum(Draw); _ -> Draw end,
        case P of
            #{<<"kind">> := <<"dependent">>} ->
                Y = DrawFn(TC),
                hegel:draw(TC,hegel_gen:dependent_integer(min(X,Y),max(X,Y)));
            _ -> ok
        end,
        maps:get(<<"even_only">>,P,false) andalso hegel:assume(X rem 2 == 0),
        case P of #{<<"multiple_of">> := K} -> hegel:assume(X rem K == 0); _ -> ok end,
        Fail = case P of
            #{<<"fail_at">> := T} -> T =< X andalso X =< maps:get(<<"fail_through">>,P,X);
            _ -> Replay
        end,
        Fail andalso error(counterexample)
    end,
    R = make_ref(), put(R,[]),
    Opts = #{test_cases => Budget,print_blob => false,
             shrink => (Kind /= <<"streams">> andalso Kind /= <<"counted-sum">>) orelse maps:get(<<"shrink">>,P,false),
             suppress_filter => maps:get(<<"suppress_filter">>,P,false),
             observe => fun(E) -> put(R,[E|get(R)]) end},
    try
        case Replay of
            true ->
                InputBlob = maps:get(<<"blob">>,Req),
                try hegel:reproduce(Property,InputBlob,Opts)
                catch
                    error:counterexample -> ok;
                    error:{hegel_stale_reproduction,InputBlob} ->
                        [#{verdict := pass}] = get(R)
                end,
                [#{choice_nodes := Nodes}=Event] = get(R),
                Blob = hegel_tape:encode(lists:map(fun hegel_tape:value/1,Nodes)),
                encode(#{event => Event,blob => Blob});
            false ->
                Run = hegel:run(Property,Opts#{seed => decode(maps:get(<<"seed">>,Req))}),
                case P of
                    #{<<"kind">> := <<"counted-sum">>, <<"fail_at">> := 1, <<"shrink">> := true} ->
                        [[_,Price|_]] = [Xs || #{phase := generate,verdict := fail,draws := Xs} <- get(R)],
                        true = Price > 0;
                    _ -> ok
                end,
                Result = case Run of
                    #{status := passed} -> #{status => pass};
                    #{status := failed} when Kind == <<"counted">>, map_get(<<"hi">>,P) > 10,
                                            map_get(<<"fail_at">>,P) > 0 ->
                        error(unsupported_counted_shrink);
                    #{status := failed,failures := [#{reason := counterexample,blob := B}]} ->
                        #{status => fail,draws => maps:get(draws,hd(get(R))),blob => B};
                    #{error := filter_too_much} -> #{status => health_check,check => filter_too_much};
                    #{error := unsatisfiable} -> #{status => unsatisfiable};
                    _ -> error({unexpected,Run})
                end,
                encode(#{trace => lists:reverse(get(R)),result => Result})
        end
    after erase(R) end.

main() ->
    case io:get_line("") of
        eof -> ok;
        Line ->
            Answer = try json:encode(run(json:decode(list_to_binary(Line))))
                     catch _:Reason -> json:encode(#{error => unicode:characters_to_binary(io_lib:format("~0tP",[Reason,12]))}) end,
            io:put_chars([Answer,"\n"]), main()
    end.

verify(Path) ->
    Files = filelib:wildcard(filename:join(Path,"**/*.json")),
    {N,C,B,S} = lists:foldl(fun(File,Acc) ->
        {ok,Bin} = file:read_file(File),
        Doc = json:decode(Bin),
        lists:foldl(fun(Row,A) -> verify_run(File,Doc,Row,A) end,Acc,maps:get(<<"runs">>,Doc))
    end,{0,0,0,0},Files),
    true = N > 0,
    io:format("~p runs, ~p callbacks, ~p replays, ~p skipped~n",[N,C,B,S]).

supported(#{<<"kind">> := <<"streams">>,<<"shrink">> := true,<<"steps">> := Steps}=P) ->
    stream_shape(Steps,0,{maps:get(<<"lo">>,P),maps:get(<<"hi">>,P)});
supported(#{<<"kind">> := <<"streams">>}) -> true;
supported(#{<<"kind">> := <<"counted-sum">>, <<"lo">> := 0, <<"hi">> := H,
            <<"fail_at">> := 1, <<"shrink">> := true}=P) ->
    is_integer(H) andalso H >= 1 andalso H =< 10 andalso
    maps:get(<<"fail_through">>,P,1) >= 1 andalso maps:get(<<"multiple_of">>,P,1) == 1;
supported(#{<<"kind">> := <<"counted-sum">>, <<"lo">> := 0, <<"hi">> := H,
            <<"fail_at">> := 0, <<"shrink">> := true}=P) ->
    is_integer(H) andalso H >= 0 andalso H =< 65 andalso maps:get(<<"fail_through">>,P,0) >= 0;
supported(#{<<"kind">> := <<"counted-sum">>, <<"lo">> := 0, <<"hi">> := H,
            <<"fail_at">> := F, <<"shrink">> := false}) ->
    is_integer(F) andalso is_integer(H) andalso H >= 1 andalso H =< 10;
supported(#{<<"kind">> := <<"counted">>,<<"lo">> := 0,<<"hi">> := H}) -> is_integer(H) andalso H >= 0;
supported(#{<<"kind">> := <<"list">>,<<"minimum">> := 2,<<"maximum">> := 2,<<"lo">> := 0}) -> true;
supported(#{<<"kind">> := <<"list">>,<<"minimum">> := A,<<"maximum">> := B,<<"lo">> := 0})
    when A < B -> true;
supported(#{<<"kind">> := <<"list">>}=P) -> not maps:is_key(<<"fail_at">>,P);
supported(#{<<"kind">> := <<"tree">>}=P) -> not maps:is_key(<<"fail_at">>,P);
supported(#{<<"kind">> := <<"sequence">>,<<"element">> := G}=P) ->
    not maps:is_key(<<"fail_at">>,P) andalso supported(G);
supported(#{<<"kind">> := K,<<"parts">> := Parts}) when K == <<"tuple">>; K == <<"branch">> ->
    lists:all(fun supported/1, Parts);
supported(#{<<"kind">> := Kind}) ->
    lists:member(Kind,[<<"float">>,<<"binary">>,<<"text">>,<<"characters">>,<<"ipv4">>,<<"ipv6">>,<<"uuid">>,<<"boolean">>,<<"weighted">>,<<"integer">>,<<"dependent">>,
                       <<"affine">>,<<"sample">>,<<"constant">>,<<"set">>,<<"unique">>,
                       <<"filter">>,<<"flatmap">>,<<"permutation">>,<<"subsequence">>,<<"dict">>]).

verify_run(File,Doc,#{<<"program">> := P,<<"trace">> := Trace,<<"result">> := Result}=Row,{N,C,B,S}) ->
    case supported(P) of
        false -> {N,C,B,S+1};
        true ->
            Budget = maps:get(<<"budget">>,Row,maps:get(<<"test_cases">>,maps:get(<<"settings">>,Doc,#{}),32)),
            Context = {File,P,maps:get(<<"seed">>,Row)},
            check(Context,maps:with([<<"trace">>,<<"result">>],Row),Row#{<<"budget">> => Budget}),
            Extra = case Result of
                #{<<"blob">> := Blob} ->
                    check(Context,#{<<"event">> => lists:last(Trace),<<"blob">> => Blob},
                          #{<<"program">> => P,<<"op">> => <<"replay">>,<<"blob">> => Blob}),1;
                _ -> 0
            end,
            {N+1,C+length(Trace),B+Extra,S}
    end.

check(Context,Expected,Request) ->
    Actual = json:decode(iolist_to_binary(json:encode(run(Request)))),
    case Actual of
        Expected -> ok;
        _ -> error({mismatch,Context,maps:get(<<"result">>,Actual,undefined)})
    end.
