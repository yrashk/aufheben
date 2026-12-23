%% Counts are integer choices. Changing the first choice can end a
%% property early, narrow later bounds, or exhaust the available tape.
-module(hegel_counted).
-export([limit/3,reduce/4]).

limit(H,false,_) -> H;
limit(H,true,N) -> H div max(1,N).

-record(state,{root,high,sized,test,seen=#{}}).

reduce(Root,{H,Sized},[N|Xs]=Initial,Test) ->
    R = make_ref(),
    put(R,#state{root=Root,high=H,sized=Sized,test=Test}),
    try
        case N == 0 orelse (N =< 10 andalso Test([0],false)) of
            true -> empty_sweep(R,N), [0];
            false when N > 10 ->
                [Test(replace(Initial,I,0),false) || {I,V} <- lists:enumerate(Xs), V > 0, V =< 10],
                zero_groups(lists:uniq(Initial),Initial,Test),
                case Test([0],true) of
                    true -> empty_sweep(R,N), [0];
                    false -> Initial
                end;
            false when H =< 10 -> shorten(R,Initial,1);
            false -> Initial
        end
    after erase(R) end.

bound(R,N) ->
    #state{high=H,sized=Sized} = get(R),
    limit(H,Sized,N).

replace(Xs,I,V) -> lists:sublist(Xs,I) ++ [V|lists:nthtail(I+1,Xs)].
zeros(N) -> [N|lists:duplicate(N,0)].

%% Every extension gets its own child stream, including a request with
%% no remaining slots. A partial extension is visible as an interruption.
extend(_,Xs,0) -> Xs;
extend(R,[N|Xs]=Prefix,Extra) ->
    S = get(R),
    Ref = make_ref(),
    {Child,Next} = hegel_stream:child(S#state.root,Ref),
    put(R,S#state{root=Next}),
    try
        H = bound(R,N),
        Prefix ++ [hegel_stream:integer(Child,0,H) || _ <- lists:seq(1,min(Extra,N-length(Xs)))]
    after hegel_stream:close(Ref) end.

probe(R,Xs,Extra,Accept) ->
    Tape = extend(R,Xs,Extra),
    #state{test=Test,seen=Seen} = S = get(R),
    Matched = Test(Tape,Accept),
    put(R,S#state{seen=Seen#{Tape => Matched}}),
    Matched.

attempt(R,Xs) -> attempt(R,Xs,false).
attempt(R,Xs,Accept) ->
    case maps:is_key(Xs,(get(R))#state.seen) of
        true -> ok;
        false -> probe(R,Xs,0,Accept)
    end.

empty_sweep(R,N) ->
    H = (get(R))#state.high,
    lists:foreach(fun(_) ->
        [probe(R,[K],16,false) || K <- lists:uniq([1,H]), H > 0],
        [probe(R,[K],0,false) || _ <- lists:seq(1,6), K <- lists:seq(2,max(1,min(H,6)-1)), K /= N]
    end,lists:seq(1,if N > 10 -> 2; true -> 1 end)).


%% Replacing a duplicate that includes the count also deletes the suffix.
%% That candidate is handled separately by the zero-count probe.
zero_groups([],_,_) -> ok;
zero_groups([X|Rest],[N|_]=Tape,Test) ->
    case X /= 0 andalso repeated(X,Tape) of
        false -> zero_groups(Rest,Tape,Test);
        true when X == N -> ok;
        true ->
            New = change(Tape,X,0),
            case Test(New,true) of
                true -> zero_groups(Rest,New,Test);
                false -> zero_groups(Rest,Tape,Test)
            end
    end.

change(Xs,From,To) -> [if X == From -> To; true -> X end || X <- Xs].
repeated(X,Xs) -> length([Y || Y <- Xs, Y == X]) >= 2.

%% Each smaller passing or rejected prefix gets three fresh suffixes.
%% The callback, rather than a threshold supplied to the engine, chooses
%% the first shorter failure.
shorten(R,[N|Xs]=Initial,K) ->
    Prefix = [K|lists:sublist(Xs,K)],
    case N == K orelse probe(R,Prefix,0,true) of
        false ->
            [probe(R,[K],16,false) || _ <- lists:seq(1,3)],
            shorten(R,Initial,K+1);
        true ->
            S = get(R),
            put(R,S#state{seen=(S#state.seen)#{Initial => true}}),
            case Prefix of
                [1,A] ->
                    case A /= 0 andalso not probe(R,[1,0],0,false) andalso A > 1 of
                        true ->
                            %% A cached count already predicts the overrun.
                            [probe(R,[A],0,false) || A /= N, _ <- [1,2]],
                            probe(R,[1,1],0,true);
                        false -> ok
                    end;
                [2,A,B] -> pair(R,A,B);
                _ -> many(R,K,Prefix)
            end,
            sweep(R,K,Initial,Prefix),
            %% Element-dependent predicates may not accept the all-zero
            %% suffix. In that case preserve the known failing prefix.
            Best = zeros(K),
            case maps:get(Best,(get(R))#state.seen,false) of
                true -> Best;
                false when K == 1 ->
                    case maps:get([1,1],(get(R))#state.seen,false) of
                        true -> [1,1];
                        false -> Prefix
                    end;
                false -> Prefix
            end
    end.

pair(R,A,B) ->
    if A /= 0 -> probe(R,[2,0,B],0,false); true -> ok end,
    if B /= 0 -> probe(R,[2,A,0],0,false); true -> ok end,
    if A == 2 -> attempt(R,[1,1]); true -> ok end,
    if A /= 0, B /= 0 -> probe(R,[2,0,0],0,true); true -> ok end,
    Max = bound(R,2),
    [attempt(R,[1,X]) || X <- [0,1,2,4,3,7,8,Max], X =< Max].

many(R,K,Prefix) ->
    Indices = lists:seq(1,K),
    [attempt(R,replace(Prefix,I,0)) || I <- Indices],
    Grouped = groups(R,K,Prefix),
    lists:foldl(fun(I,T) ->
        New = replace(T,I,0),
        attempt(R,New,true),
        New
    end,Grouped,Indices),
    %% Skip an overrun if any completed tape already has this prefix.
    lists:foreach(fun(I) ->
        Short = lists:sublist(zeros(K-1),I+1),
        Seen = maps:keys((get(R))#state.seen),
        case lists:any(fun(T) -> lists:prefix(Short,T) end,Seen) of
            true -> ok;
            false -> attempt(R,Short)
        end
    end,lists:seq(max(1,K-8),K-1)),
    Masked = K - (1 bsl (hegel_stream:width(K)-1)),
    Search = [1,Masked,K div 2,K div 3,K div 5,K div 7,K div 10,K-2,K-1],
    Bisect = bisect(K div 2,K),
    [attempt(R,zeros(J)) || J <- Search++Bisect, J > 0],
    Max = bound(R,K),
    [attempt(R,replace(zeros(J),I,K-J)) || I <- lists:seq(1,min(8,K)-1),
                                           J <- Bisect, I =< J, K-J =< Max],
    [attempt(R,replace(zeros(K-1),I,X)) || I <- lists:seq(1,min(K,4)-1),
                                            X <- [2,4,3,7,8,Max], X =< Max].

bisect(N,N) -> [];
bisect(J,N) -> [J|bisect(max(J+1,(J+N) div 2),N)].

groups(R,K,Before) ->
    After = lists:foldl(fun(X,[K0|Tail]=T) ->
        case X /= 0 andalso X == K andalso lists:member(X,Tail) of
            true ->
                [attempt(R,change(lists:sublist(T,J+1),K,J)) || J <- [K div 2,K-2,K-1]];
            false -> ok
        end,
        case X /= 0 andalso repeated(X,Tail) of
            true ->
                New = [K0|change(Tail,X,0)],
                attempt(R,New,true),
                New;
            false -> T
        end
    end,Before,lists:uniq(Before)),
    case After == Before of true -> After; false -> groups(R,K,After) end.

%% Size changes can invalidate later constraints. Retry a bounded random
%% continuation even when its prefix was already visited by a different pass.
sweep(R,K,[N|_],Prefix) ->
    #state{high=H,sized=Sized} = get(R),
    Max = bound(R,K),
    %% A passing zero probe keeps the unit reading on the tape.
    Seen = (get(R))#state.seen,
    Base = case K == 1 andalso maps:get([1,1],Seen,false) andalso not maps:get([1,0],Seen,false) of
        true -> 1;
        false -> 0
    end,
    Tail = lists:duplicate(K,Base),
    Changed = Prefix /= [K|Tail],
    lists:foreach(fun(_) ->
        [probe(R,[J|Tail],16,false) ||
            J <- lists:uniq([K+1,H]), J > K, J =< H],
        elements(R,K,lists:uniq([min(Base+1,Max),Max]),16),
        lists:foreach(fun(_) ->
            lists:foreach(fun(D) ->
                J = K+D,
                if J =< H ->
                    if J /= K+1, J /= H, (J /= N orelse Changed) ->
                        probe(R,[J|Tail],0,false);
                       true -> ok
                    end,
                    case (K == 1 andalso Sized) orelse bound(R,J) /= Max of
                        true -> [probe(R,[J],K,false) || _ <- lists:seq(1,5)];
                        false -> ok
                    end;
                   true -> ok
                end,
                if K >= 3, D < K -> attempt(R,zeros(K-D)); true -> ok end
            end,lists:seq(1,5)),
            elements(R,K,lists:seq(Base+1,min(Base+5,Max)),0)
        end,lists:seq(1,6))
    end,lists:seq(1,if Changed -> 2; true -> 1 end)).

elements(R,K,Values,Extra) ->
    [probe(R,T,Extra,false) || I <- lists:seq(1,K), X <- Values,
                              T <- [replace(zeros(K),I,X)],
                              not maps:is_key(T,(get(R))#state.seen)].
