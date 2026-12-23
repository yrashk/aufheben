%% Bounded lists of nonnegative integers. Element passes operate on values,
%% chunk passes operate on the interleaved continuation and value slots.
-module(hegel_list_shrink).
-export([reduce/8]).
-import(hegel_shrink,[search/1,minimize/3,bisect_lower/3,stable/2]).

-record(state,{best,checkpoint,changed=[],seen,partials=#{},test,
               root,minimum,maximum,probability,grouped,high}).

%% Exclude composite elements and mixtures of integer constraints.
elements([#{type := boolean,value := false,constraints := #{p := Q}}],Q,_,Acc) ->
    lists:reverse(Acc);
elements([#{type := boolean,value := true,constraints := #{p := Q}},
          #{type := integer,value := X,constraints := #{min_value := 0,max_value := H}}|Rest],Q,H,Acc) ->
    elements(Rest,Q,H,[X|Acc]);
elements(_,_,_,_) -> unsupported.

reduce(Root,Min,Max,Q,Grouped,H,Nodes,Test) ->
    case elements(Nodes,Q,H,[]) of
        unsupported -> [X || #{value := X} <- Nodes];
        Xs ->
            R = make_ref(),
            put(R,#state{root=Root,minimum=Min,maximum=Max,probability=Q,
                         grouped=Grouped,high=H,test=Test,best=Xs,checkpoint=Xs,
                         seen=#{Xs => true}}),
            try
                [replace(R,I,0,inspect) || I <- indices(R),slot(R,I) =< 10],
                sweep(R,[fun delete/1, fun duplicates/1, fun simplify/1,
                         fun reorder/1, fun delete_blocks/1, fun binary_pass/1,
                         fun bisect_values/1, fun offset/1, fun transfer/1,
                         fun lower_together/1, fun neighbors/1]),
                tape(best(R))
            after erase(R) end
    end.

tape([]) -> [false];
tape([X|Xs]) -> [true,X|tape(Xs)].
slots(Xs) -> [case V of true -> 1; false -> 0; _ -> V end || V <- tape(Xs)].
best(R) -> (get(R))#state.best.
len(R) -> length(best(R)).
indices(R) -> lists:seq(0,len(R)-1).
slot(R,I) -> lists:nth(I+1,best(R)).
set(Xs,I,X) -> lists:sublist(Xs,I) ++ [X|lists:nthtail(I+1,Xs)].
cut(Xs,I,K) -> lists:sublist(Xs,I) ++ lists:nthtail(I+K,Xs).
repeat(R,F) -> stable(fun() -> best(R) end,F).

%% Each uncached probe reserves a child stream even with a complete tape.
with_child(R,F) ->
    S = get(R),
    Ref = make_ref(),
    {Child,Next} = hegel_stream:child(S#state.root,Ref),
    put(R,S#state{root=Next}),
    try F(Child) after hegel_stream:close(Ref) end.

attempt(R,Xs) -> attempt(R,Xs,reduce).
attempt(R,Xs,Mode) ->
    #state{best=Best,minimum=Min,seen=Seen,test=Test} = S = get(R),
    N = length(Xs),
    Better = {N,Xs} < {length(Best),Best},
    if N < Min; not Better andalso Mode == reduce -> false;
       true ->
        Eligible = Better andalso Mode /= inspect,
        Failed = case Seen of
            #{Xs := Result} when Mode /= extend -> Result;
            _ ->
                Mode == probe andalso with_child(R,fun(_) -> ok end),
                Test(tape(Xs),Eligible)
        end,
        Cached = (get(R))#state{seen=Seen#{Xs => Failed}},
        case Eligible andalso Failed of
            false -> put(R,Cached), false;
            true ->
                Changes = case length(S#state.checkpoint) of
                    N -> lists:usort(S#state.changed ++
                        [I || {I,{A,B}} <- lists:enumerate(0,lists:zip(Xs,S#state.checkpoint)),A /= B]);
                    _ -> []
                end,
                put(R,Cached#state{best=Xs,changed=Changes}), true
        end
    end.

replace(R,I,X,Mode) ->
    X == slot(R,I) orelse
        (X >= 0 andalso X =< (get(R))#state.high andalso attempt(R,set(best(R),I,X),Mode)).

offset(R) ->
    Active = [I || I <- (get(R))#state.changed, slot(R,I) > 0],
    case length(Active) > 1 of
        false -> ok;
        true ->
            Base = lists:enumerate(0,best(R)),
            Bound = lists:min([slot(R,I) || I <- Active]),
            search(fun(K) ->
                K =< Bound andalso attempt(R,[case lists:member(I,Active) of
                    true -> X-K; false -> X end || {I,X} <- Base])
            end),
            put(R,(get(R))#state{changed=[],checkpoint=best(R)})
    end.

binary_pass(R) ->
    repeat(R,fun() ->
        [begin
            Reduce = fun(X) -> replace(R,I,X,reduce) end,
            Mag = fun(X) ->
                Win = Reduce(X),
                Win andalso offset(R),
                Win
            end,
            minimize(fun() -> slot(R,I) end,Mag,Reduce)
        end || I <- indices(R)]
    end).

%% A complete path or a strictly longer interrupted path suppresses a
%% prefix. Repeating an equally long interrupted path still invokes the user.
interrupt(R,Prefix) ->
    #state{seen=Seen,partials=Partials,test=Test} = S = get(R),
    Known = lists:any(fun(Xs) -> lists:prefix(Prefix,tape(Xs)) end,maps:keys(Seen)),
    Longer = fun(T) -> length(T) > length(Prefix) andalso lists:prefix(Prefix,T) end,
    case Known orelse lists:any(Longer,maps:keys(Partials)) of
        true -> ok;
        false ->
            put(R,S#state{partials=Partials#{Prefix => true}}),
            Test(Prefix,false)
    end.

delete(R) ->
    Spans = case (get(R))#state.grouped of true -> 2; false -> 1 end,
    repeat(R,fun() -> delete(R,Spans,0,-1) end).

delete(R,Spans,Cursor,Prev) ->
    N = len(R),
    Min = (get(R))#state.minimum,
    case Cursor < Spans*N of
        false -> ok;
        true ->
            I = Cursor div Spans,
            Xs = cut(best(R),I,1),
            if N > Min ->
                    attempt(R,Xs), delete(R,Spans,Cursor+1,Prev);
               I /= Prev ->
                    interrupt(R,set(tape(Xs),2*length(Xs),true)), delete(R,Spans,Cursor+1,I);
               true -> delete(R,Spans,Cursor+1,Prev)
            end
    end.

group(R,Places) ->
    Lower = fun(X) ->
        X >= 0 andalso attempt(R,[case lists:member(I,Places) of true -> X; false -> V end
                                 || {I,V} <- lists:enumerate(0,best(R))])
    end,
    Lower(0),
    I = hd(Places),
    V = slot(R,I),
    search(fun(K) -> Lower(V bsr K) end),
    [search(fun(K) -> Lower(slot(R,I)-K*Step) end) || Step <- [2,1]].

duplicates(R) ->
    len(R) > 1 andalso begin
        attempt(R,[]),
        repeat(R,fun() ->
            Old = best(R),
            [begin
                Places = [I || {I,X} <- lists:enumerate(0,Old), X == V],
                N = length(Places),
                N > 1 andalso group(R,Places),
                N >= 3 andalso N =< 8 andalso
                    [group(R,lists:delete(Skip,Places)) || Skip <- Places,
                         lists:all(fun(J) -> slot(R,J) == V end, Places)]
            end || V <- lists:uniq(Old), V > 0]
        end)
    end.

%% Decode damaged tape slots as far as the draw would proceed.
raw(R,Ts) -> raw(R,Ts,[],(get(R))#state.minimum).
raw(R,[0|_],Acc,Minimum) when length(Acc) >= Minimum -> attempt(R,lists:reverse(Acc));
raw(R,[_,X|Tail],Acc,Minimum) -> raw(R,Tail,[X|Acc],Minimum);
raw(R,Partial,Acc,_) ->
    Prefix = lists:sublist(tape(lists:reverse(Acc)),2*length(Acc)),
    interrupt(R,case Partial of [] -> Prefix; [_] -> Prefix ++ [true] end).

%% Slots erase the distinction between true and 1. Key the window
%% by its starting parity and compare forced positions after lookup.
repeat_cuts(R,Ts) ->
    #state{minimum=Min,maximum=Max} = get(R),
    Forced = [I rem 2 == 0 andalso (I < 2*Min orelse I == 2*Max)
              || I <- lists:seq(0,length(Ts)-1)],
    Cuts = lists:flatmap(fun(K) ->
        {_,Pairs} = lists:foldl(fun(I,{Last,Acc}) ->
            Key = {I rem 2,lists:sublist(Ts,I+1,K)},
            Updated = Last#{Key => I},
            case Last of
                #{Key := J} ->
                    case lists:sublist(Forced,I+1,K) == lists:sublist(Forced,J+1,K) of
                        true -> {Updated,[{J,I}|Acc]};
                        false -> {Updated,Acc}
                    end;
                _ -> {Updated,Acc}
            end
        end,{#{},[]},lists:seq(0,length(Ts)-K)),
        Pairs
    end,lists:seq(4,1,-1)),
    [raw(R,cut(slots(best(R)),J,I-J)) || {J,I} <- lists:reverse(lists:usort(Cuts)),
                                         I =< 2*len(R)+1].

chunks(R) ->
    Ts = slots(best(R)),
    N = length(Ts),
    [raw(R,cut(Ts,I,K)) || K <- lists:seq(min(5,N-1),1,-1), I <- lists:seq(0,N-K)],
    [begin
        Xs = cut(Ts,I,K),
        raw(R,Xs),
        I > 0 andalso begin
            X = lists:nth(I,Ts),
            X > 0 andalso raw(R,set(Xs,I-1,X-1))
        end
    end || K <- lists:seq(min(8,N-1),1,-1), I <- lists:seq(N-K-1,0,-1)],
    repeat_cuts(R,Ts),
    Current = slots(best(R)),
    clear(R,Current,length(Current),0).

clear(_,_,0,_) -> ok;
clear(R,Ts,K,I) when I+K > length(Ts) -> clear(R,Ts,K div 2,0);
clear(R,Ts,K,I) ->
    case lists:nth(I+1,Ts) of
        0 -> clear(R,Ts,K,I+1);
        _ ->
            #state{minimum=Min,maximum=Max} = get(R),
            Forced = lists:any(fun(J) -> I =< 2*J andalso 2*J < I+K end,lists:seq(0,Min-1))
                     orelse (I+K == length(Ts) andalso len(R) == Max),
            Forced orelse raw(R,lists:sublist(Ts,I) ++ lists:duplicate(K,0) ++ lists:nthtail(I+K,Ts)),
            clear(R,Ts,K,I+K)
    end.

two(R,I,X,J,Y) ->
    Y =< (get(R))#state.high andalso attempt(R,set(set(best(R),I,X),J,Y)).

targets(X) when X > 1 -> [0,X-1];
targets(_) -> [0].

partial(R,Xs) ->
    N = length(Xs),
    N < (get(R))#state.maximum andalso begin
        Ts = set(slots(Xs),2*N,1),
        [raw(R,Ts) || _ <- lists:seq(1,3)]
    end.

%% A successful truncation invalidates the coordinates in the current pass.
coordinated(R,N) ->
    Max = (get(R))#state.maximum,
    Truncate = fun(Xs) ->
        attempt(R,Xs) andalso len(R) < N andalso throw({shortened,R})
    end,
    Lower = fun(I,F) ->
        X = slot(R,I),
        X > 0 andalso lists:foreach(F,targets(X))
    end,
    try
        [begin
            A = slot(R,I), B = slot(R,J),
            search(fun(K) -> K =< min(A,B) andalso two(R,I,A-K,J,B-K) end)
        end || I <- indices(R), J <- lists:seq(I+1,min(N-1,I+3))],
        N < Max andalso Truncate(lists:sublist(best(R),N-1)),
        [begin
            Truncate(lists:sublist(best(R),I)),
            Lower(I,fun(X) ->
                replace(R,I,X,reduce),
                Prefix = lists:sublist(best(R),I) ++ [X],
                Truncate(Prefix),
                I == N-1 andalso partial(R,Prefix)
            end)
        end || I <- indices(R)],
        [begin
            Next = slot(R,I+1),
            Lower(I,fun(X) -> bump(R,I,X,Next) end)
        end || I <- lists:seq(0,N-2)],
        [Lower(I,fun(X) -> Truncate(lists:sublist(best(R),I) ++ [X,slot(R,I+1)]) end)
         || I <- lists:seq(0,N-3)],
        N < Max andalso
            [partial(R,set(best(R),N-2,X)) || X <- targets(slot(R,N-2))]
    catch throw:{shortened,R} -> ok end.

bump(R,I,X,B) ->
    High = (get(R))#state.high,
    Try = fun(Y) -> two(R,I,X,I+1,Y) end,
    case lists:any(fun(K) -> Try(B+K) end,[1,2,4]) of
        true -> ok;
        false ->
            [begin Try(K-1), Try(K) end || K <- [1,2,4,8,16,32,64,128],K =< High],
            Try(High)
    end.

%% A sum-preserving transfer may succeed even when no pair of
%% coordinates can be reduced together. Track the two passes separately.
transfer(R) ->
    N = len(R),
    N > 1 andalso repeat(R,fun() ->
        [begin
            J = I+Gap,
            Total = slot(R,I)+slot(R,J),
            Transfer = fun(X) -> two(R,I,X,J,Total-X) end,
            Transfer(0) orelse bisect_lower(0,slot(R,I),Transfer)
        end || Gap <- lists:seq(1,min(7,N-1)), I <- lists:seq(N-Gap-1,0,-1)]
    end).

lower_together(R) ->
    N = len(R),
    #state{maximum=Max,high=High} = get(R),
    N > 0 andalso lower_together(R,N,Max,High).

lower_together(R,N,Max,High) ->
    case N > 1 andalso lists:sum(best(R)) > High of
        true -> coordinated(R,N);
        false ->
            N > 1 andalso N < Max andalso attempt(R,lists:sublist(best(R),N-1)),
            [attempt(R,lists:sublist(best(R),K)) || K <- lists:seq(1,len(R)-1)],
            Last = len(R)-1,
            [begin
                Lowered = set(best(R),Last,X),
                attempt(R,Lowered),
                partial(R,Lowered)
            end || X <- targets(slot(R,Last))]
    end.

%% Retry an extended failing prefix with a fresh child. Stop at the size
%% bound or interrupt after eight extra values if a ninth was requested.
extend(R,Child,Acc,N,Remaining) ->
    #state{high=High,maximum=Max,probability=P,test=Test} = get(R),
    More = [hegel_stream:integer(Child,0,High)|Acc],
    case N+1 == Max orelse not hegel_stream:continue_list(Child,P) of
        true -> attempt(R,lists:reverse(More),extend);
        false when Remaining == 1 -> Test(set(tape(lists:reverse(More)),2*(N+1),true),false);
        false -> extend(R,Child,More,N+1,Remaining-1)
    end.

%% Stable priorities from libhegel 0.53.8: a shorter tape takes
%% precedence over a value improvement, then come the idle passes.
%% Each tie keeps the order reached at the end of the previous sweep.
score(R,F) ->
    Before = best(R),
    F(R),
    After = best(R),
    if length(After) < length(Before) -> -1;
       Before == After -> 1;
       true -> 0
    end.

sweep(R,Passes) ->
    Original = best(R),
    Scored = [{score(R,F),F} || F <- Passes],
    Original /= best(R) andalso sweep(R,[F || {_,F} <- lists:keysort(1,Scored)]).

simplify(R) ->
    Min = (get(R))#state.minimum,
    Min > 0 andalso attempt(R,lists:duplicate(Min,0)),
    repeat(R,fun() -> [replace(R,I,0,reduce) || I <- indices(R)] end).

reorder(R) -> len(R) > 1 andalso attempt(R,lists:sort(best(R))).

delete_blocks(R) -> len(R) > 1 andalso chunks(R).

bisect_values(R) ->
    repeat(R,fun() ->
        [bisect_lower(0,slot(R,I),fun(M) -> replace(R,I,M,reduce) end) || I <- indices(R)]
    end).

neighbors(R) ->
    #state{maximum=Max,high=High} = get(R),
    [begin replace(R,I,slot(R,I)+1,probe), replace(R,I,High,probe) end || I <- indices(R)],
    len(R) > 0 andalso len(R) < Max andalso with_child(R,fun(Child) ->
        extend(R,Child,lists:reverse(best(R)),len(R),8)
    end),
    [begin
        replace(R,I,slot(R,I)+D,inspect),
        replace(R,I,slot(R,I)-D,inspect)
    end || I <- indices(R), D <- lists:seq(1,5)].
