-module(hegel).
-export([check/1, check/2, run/1, run/2, reproduce/2, reproduce/3,
         clone/1, draw/2, draw/3, draw_counted/3, draw_silent/2, current_test_case/0,
         assume/1, reject/0, note/1, note/2,
         choice/2, span/3, on_cleanup/1]).

-define(TC_KEY, '$hegel_test_case').
-define(CLEANUP_KEY, '$hegel_cleanups').

check(Property) -> check(Property, #{}).
check(Property, Options) ->
    case run(Property, Options) of
        #{status := passed} -> ok;
        #{status := failed, failures := [Failure]} -> report_failure(Failure), raise_failure(Failure);
        #{status := failed, failures := Failures} ->
            lists:foreach(fun report_failure/1, Failures), error({hegel_multiple_failures, Failures});
        #{status := error, error := Reason, failures := [First | _] = Failures} ->
            %% Preserve the native error and original BEAM diagnostic. Do not
            %% replay an unstable case or print draws/reproduction blobs.
            erlang:raise(error, {hegel_run_error, Reason, Failures},
                         maps:get(stacktrace, First));
        #{status := error, error := Reason} -> error({hegel_run_error, Reason})
    end.

run(Property) -> run(Property, #{}).
run(Property, Options0) when is_function(Property, 1), is_map(Options0) ->
    Seed = case maps:get(seed,Options0,undefined) of
        undefined ->
            case os:getenv("HEGEL_SEED") of
                false -> rand:uniform(1 bsl 64)-1;
                S -> list_to_integer(S)
            end;
        N -> N
    end,
    Count = maps:get(test_cases,Options0,100),
    is_integer(Count) andalso Count > 0 andalso is_integer(Seed) andalso
        Seed >= 0 andalso Seed < 1 bsl 64 orelse error(badarg),
    validate(Options0),
    generate({Property,Options0},hegel_stream:root(Seed),Count,0,0,#{},none).

validate(Opts) ->
    Allowed = [seed,test_cases,location,observe,print_blob,suppress_filter],
    maps:foreach(fun
        (shrink,V) when is_boolean(V) -> ok;
        (database,disabled) -> ok;
        (profile,default) -> ok;
        (K,false) when K == derandomize; K == report_multiple_failures; K == show_statistics -> ok;
        (K,V) -> lists:member(K,Allowed) orelse error({unsupported_setting,K,V})
    end,Opts).

reproduce(Property,Blob) -> reproduce(Property,Blob,#{}).
reproduce(Property,Blob,Options) ->
    validate(Options),
    Tape = hegel_tape:decode(iolist_to_binary(Blob)),
    case invoke({Property,Options},final,Tape,false) of
        #{result := {failed,F}} -> raise_failure(F);
        _ -> error({hegel_stale_reproduction,Blob})
    end.

clone(TC) -> hegel_clones:new(TC).

draw(TC, Generator) -> draw(TC, "value", Generator).
draw(TC, Name, Generator) ->
    Value = hegel_gen:run(Generator, TC),
    note(TC, [to_text(Name), " = ", hegel_gen:format(Generator, Value)]),
    record_value(TC,draws,Value),
    Value.
%% The count and each element are independent public draws. Keep their
%% integer spans separate so a copied count can change the callback length.
draw_counted(TC,High,Sized) when is_integer(High), High >= 0, is_boolean(Sized) ->
    State = get(TC),
    case maps:get(pos,State) of
        1 -> put(TC,State#{counted => {High,Sized}});
        _ -> ok
    end,
    N = draw(TC,"count",hegel_gen:integer(0,High)),
    Limit = hegel_counted:limit(High,Sized,N),
    G = hegel_gen:integer(0,Limit),
    draw_elements(TC,G,N,[]).

draw_elements(_,_,0,Acc) -> lists:reverse(Acc);
draw_elements(TC,G,N,Acc) -> draw_elements(TC,G,N-1,[draw(TC,G)|Acc]).

draw_silent(TC, Generator) -> hegel_gen:run(Generator, TC).

current_test_case() ->
    case get(?TC_KEY) of undefined -> error(hegel_not_in_property); TC -> TC end.
assume(true) -> ok;
assume(false) -> throw(hegel_reject).
reject() -> throw(hegel_reject).
note(Text) -> note(current_test_case(), Text).
note(TC,Text) -> record_value(TC,notes,unicode:characters_to_binary(Text)).
on_cleanup(Fun) when is_function(Fun, 0) ->
    put(?CLEANUP_KEY, [Fun | case get(?CLEANUP_KEY) of undefined -> []; X -> X end]), ok.
execute(Property, TC) ->
    put(?TC_KEY, TC), put(?CLEANUP_KEY, []),
    try Property(TC) of _ -> valid
    catch
        throw:hegel_reject -> invalid;
        throw:hegel_overrun -> overrun;
        Class:Reason:Stack ->
            {failed, #{class => Class, reason => Reason, stacktrace => Stack,
                       origin => failure_origin(Stack)}}
    after
        try run_cleanups(get(?CLEANUP_KEY))
        after erase(?CLEANUP_KEY), erase(?TC_KEY) end
    end.
failure_origin([{Module, Function, Args, Info} | _]) ->
    File = proplists:get_value(file, Info, "unknown"), Line = proplists:get_value(line, Info, 0),
    io_lib:format("~s:~B ~p:~p/~p", [File, Line, Module, Function, arity(Args)]);
failure_origin([]) -> "unknown".
arity(Args) when is_list(Args) -> length(Args);
arity(N) -> N.
raise_failure(#{class := Class, reason := Reason, stacktrace := Stack}) ->
    erlang:raise(Class, Reason, Stack).
report_failure(#{output := <<>>}) -> ok;
report_failure(#{output := Output}) -> io:put_chars(standard_error, ["Property test failed:\n", Output, "\n"]);
report_failure(_) -> ok.
run_cleanups(undefined) -> ok;
run_cleanups(Funs) ->
    Errors = lists:foldl(fun(F, Acc) ->
        try F() of _ -> Acc catch C:R:S -> [{C, R, S} | Acc] end
    end, [], Funs),
    case Errors of [] -> ok; _ -> error({hegel_cleanup_failed, lists:reverse(Errors)}) end.
to_text(Value) when is_binary(Value); is_list(Value) -> Value;
to_text(Value) when is_atom(Value) -> atom_to_binary(Value);
to_text(Value) -> io_lib:format("~tp", [Value]).

record_value(TC,K,V) ->
    #{root := Root} = get(TC),
    State = get(Root),
    put(Root,State#{K := [V|maps:get(K,State)]}), ok.

%% Save the entry order even though a nested generator finishes first.
span(TC,Label,Run) ->
    #{pos := Start,serial := Id} = State = get(TC),
    put(TC,State#{serial := Id+1}),
    try Run()
    after
        #{pos := End,spans := Spans,depth := Depth} = After = get(TC),
        %% A missing leaf still closes both zero-length child spans.
        Extra = case {Depth > 0 andalso Start == End,Label} of
            {true,integers} -> [{Id+1,integer,{Start,End}}];
            {true,booleans} -> [{Id+1,boolean,{Start,End}}];
            _ -> []
        end,
        put(TC,After#{spans := [{Id,Label,{Start,End}}|Extra ++ Spans]})
    end.

%% The tree target and retry marker have ordinary integer/boolean spans,
%% but the first uses a uniform word and the second consumes no randomness.
choice(TC,{tree_target,Max}) ->
    choose(TC,integer,#{min_value => 2,max_value => Max,shrink_towards => 0,weights => null},
           false,fun(S) -> hegel_stream:tree_target(S,Max) end,
           fun(X) -> is_integer(X) andalso X >= 2 andalso X =< Max end);
choice(TC,{tree_branch,P}) when P == 0 -> forced_flag(TC,boolean,0.0,false);
choice(TC,{tree_branch,P}) -> choice(TC,{boolean,P});
choice(TC,{tree_retry,_,true}) -> forced_flag(TC,boolean,0.5,false);
choice(TC,{tree_retry,Retry,false}) ->
    choose(TC,boolean,#{p => 0.5},false,
           fun(S) -> S /= simple andalso Retry end,fun is_boolean/1);
choice(TC,{continuation,P,Required,Stop}) ->
    Forced = Required orelse Stop,
    %% Final replay can supply a missing forced stop. A shrink probe
    %% still interrupts when it reaches the end of its candidate.
    case Forced andalso maps:get(phase,get(TC)) == final of
        true -> forced_flag(TC,continuation,P,Required);
        false ->
            choose(TC,continuation,#{p => P},Forced,
                   fun(S) -> Required orelse (not Stop andalso S /= simple andalso hegel_stream:continue_list(S,P)) end,
                   fun(X) -> is_boolean(X) andalso (not Forced orelse X == Required) end)
    end;
choice(TC,{K,L,H}) when K == integer; K == dependent; K == raw_integer ->
    choose(TC,K,#{min_value => L,max_value => H,shrink_towards => 0,weights => null},
           false,fun(S) -> hegel_stream:integer(S,L,H) end,
           fun(X) -> is_integer(X) andalso X >= L andalso X =< H end);
choice(TC,{Kind,C,Sample,Valid}) when Kind == bytes; Kind == string; Kind == float ->
    choose(TC,Kind,C,false,Sample,Valid);
choice(TC,{K,P}) when K == boolean; K == raw_boolean ->
    Forced = P == 0 orelse P == 1,
    choose(TC,K,#{p => P},Forced,
           fun(S) -> P == 1 orelse (not Forced andalso S /= simple andalso hegel_stream:coin(S,P)) end,
           fun(X) -> is_boolean(X) andalso (not Forced orelse X == (P == 1)) end).

%% Tree and collection limits determine the flag. Consume one slot if
%% present, regardless of its type, and record the canonical decision.
forced_flag(TC,Kind,P,Value) ->
    Source = maps:get(source,get(TC)),
    Next = case Source of [_|Rest] -> Rest; _ -> Source end,
    record_choice(TC,Kind,#{p => P},true,Value,Next).

choose(TC,Kind,C,Forced,Draw,Valid) ->
    #{source := Source} = State = get(TC),
    {X,Next} = case Source of
        [] -> throw(hegel_overrun);
        [Item|Ys] ->
            Y = case Item of
                {Kind,V} when Kind == bytes; Kind == string -> V;
                _ -> Item
            end,
            case maps:get(phase,State) == generate andalso not Valid(Y) of
                true -> {repair(Kind,C,Forced,Draw),Ys};
                false -> {Y,Ys}
            end;
        S -> {Draw(S),S}
    end,
    Valid(X) orelse throw(hegel_overrun),
    record_choice(TC,Kind,C,Forced,X,Next).

record_choice(TC,Kind,C,Forced,X,Next) ->
    #{nodes := Nodes,pos := Pos,serial := Id,spans := Spans} = State = get(TC),
    %% A continuation occupies a choice position but is not an element.
    {Type,Updated} = case Kind of
        continuation -> {boolean,Spans};
        %% Address fields are visible choices without independent copy spans.
        raw_integer -> {integer,Spans};
        raw_boolean -> {boolean,Spans};
        dependent -> {integer,[{Id,integer,{Pos,Pos+1}}|Spans]};
        _ -> {Kind,[{Id,Kind,{Pos,Pos+1}}|Spans]}
    end,
    Node = #{type => Type,constraints => C,value => X,was_forced => Forced},
    put(TC,State#{source := Next,nodes := [Node|Nodes],pos := Pos+1,serial := Id+1,
                  spans := Updated}), X.

%% Copied choices may land on different types or bounds. Explicit replay
%% never calls this repair path.
repair(K,#{min_value := L,max_value := H},_,Draw) when K == integer; K == raw_integer ->
    X = Draw(simple),
    if X < H -> X+1; X > L -> X-1; true -> X end;
repair(K,_,_,Draw) when K == dependent; K == bytes; K == string; K == float -> Draw(simple);
repair(_,_,true,Draw) -> Draw(simple);
repair(_,_,false,_) -> true.

invoke({Property,Opts},Phase,Source,Eligible) ->
    TC = make_ref(),
    put(TC,#{root => TC,depth => 0,source => Source,phase => Phase,nodes => [],pos => 1,serial => 0,spans => [],draws => [],notes => []}),
    Previous = {get(?TC_KEY),get(?CLEANUP_KEY)},
    {Result,State} = try {execute(Property,TC),hegel_clones:collect(get(TC))}
             after
                 {Case,Cleanups} = Previous,
                 case Case of undefined -> ok; _ -> put(?TC_KEY,Case),put(?CLEANUP_KEY,Cleanups) end,
                 hegel_clones:close(TC)
             end,
    #{nodes := Rev,draws := Draws,notes := Notes} = State,
    Nodes = lists:reverse(Rev),
    Verdict = case Result of valid -> pass; invalid -> reject; overrun -> interrupted; _ -> fail end,
    case Opts of
        #{observe := F} ->
            E = #{phase => Phase,draws => lists:reverse(Draws),verdict => Verdict,
                  choice_nodes => if Phase == unreported -> null; true -> Nodes end},
            F(if Phase == shrink -> E#{accepted => Eligible andalso Verdict == fail}; true -> E end);
        _ -> ok
    end,
    #{nodes => Nodes,spans => maps:get(spans,State),counted => maps:get(counted,State,none),
      values => lists:map(fun hegel_tape:value/1,Nodes),result => Result,
      output => iolist_to_binary(lists:join(<<"\n">>,lists:reverse(Notes)))}.

propose(Root,Seen,{Xs,Groups,N}) when N > 0 ->
    {Ys,Next} = hegel_stream:copy_pair(Root,Xs,Groups),
    More = {Xs,Groups,N-1},
    case Ys == none orelse maps:is_key(Ys,Seen) of
        true -> propose(Next,Seen,More);
        false -> {Ys,Next,More}
    end;
propose(Root,_,_) -> {none,Root,none}.

mutation_groups(Spans) ->
    Ordered = [{Id,hegel_gen:shape(Label),Pair} || {Id,Label,Pair} <- lists:keysort(1,Spans)],
    Labels = lists:uniq([Label || {_,Label,_} <- Ordered]),
    Groups = [lists:usort([Pair || {_,L,Pair} <- Ordered,L == Label]) || Label <- Labels],
    [G || [_,_|_]=G <- Groups].

generate(_,_,0,_,_,_,_) -> passed();
generate({_,Opts}=Config,Parent,Left,V,I,Seen,Pending) ->
    {Prefix,Root,More} = propose(Parent,Seen,Pending),
    R = make_ref(),
    {Source,Next} = if V+I == 0, Left > 1 -> {simple,Root};
                       true -> hegel_stream:child(Root,R) end,
    %% A mutation can consume more choices than its source. Continue
    %% with the fresh child stream when the copied prefix is exhausted.
    Input = case Prefix of none -> Source; _ -> Prefix ++ Source end,
    Row = try invoke(Config,generate,Input,false) after hegel_stream:close(R) end,
    Suppress = maps:get(suppress_filter,Opts,false),
    case Row of
        #{result := valid,nodes := []} -> passed();
        #{result := valid,nodes := Nodes,values := Xs} ->
            P = if Prefix == none, V >= 9 ->
                        case mutation_groups(maps:get(spans,Row)) of
                            [] -> none;
                            Groups -> {Nodes,Groups,5}
                        end;
                   true -> More
                end,
            generate(Config,Next,Left-1,V+1,I,Seen#{Xs => true},P);
        #{result := {failed,F}} -> finish(Config,Row,F,Next);
        #{result := Kind,values := Xs} when Kind == invalid; Kind == overrun ->
            if V < 10, I+1 >= 50, not Suppress -> failed_run(filter_too_much,[]);
               I+1 > 458+100*V ->
                    if V == 0 -> failed_run(unsatisfiable,[]); true -> passed() end;
               true -> generate(Config,Next,Left,V,I+1,Seen#{Xs => true},More)
            end
    end.
passed() -> #{status => passed,failures => []}.
failed_run(Reason,Fs) -> #{status => error,error => Reason,failures => Fs}.

finish({_,Opts}=Config,#{nodes := Nodes,values := Xs,spans := Spans,counted := Counted},#{origin := Origin}=First,Root) ->
    Confirm = fun(Phase,Tape) ->
        case invoke(Config,Phase,Tape,false) of
            #{result := {failed,#{origin := Origin}=F},values := Tape,output := Out} -> F#{output => Out};
            _ -> throw(flaky)
        end
    end,
    try
        Shrink = maps:get(shrink,Opts,true),
        [Confirm(unreported,Xs) || _ <- lists:seq(1,if Shrink -> 5; true -> 4 end)],
        Evaluate = fun(Tape,Eligible) ->
            case invoke(Config,shrink,Tape,Eligible) of
                #{result := {failed,#{origin := Origin}},values := Tape} -> true;
                _ -> false
            end
        end,
        Outer = lists:keyfind(0,1,Spans),
        Best = case Nodes of
            _ when not Shrink -> Xs;
            [#{type := clone}] -> hegel_clones:reduce(Nodes,Evaluate);
            [#{type := clone,value := [#{type := integer}=Left]},
             #{type := clone,value := [#{type := integer}=Right]}] ->
                hegel_clones:siblings(Left,Right,Evaluate);
            _ when Counted /= none, length(Xs) == hd(Xs)+1 ->
                hegel_counted:reduce(Root,Counted,Xs,Evaluate);
            [#{type := integer,value := X,constraints := #{min_value := L,max_value := H}}] ->
                [hegel_shrink:integer(L,H,X,fun(N,Eligible) ->
                    Coarse = L == 0 andalso X =< 10 andalso N == 0,
                    case invoke(Config,shrink,[N],Eligible andalso not Coarse) of
                        #{result := {failed,#{origin := Origin}}} -> true;
                        _ -> false
                    end
                end)];
            [#{type := integer,constraints := #{min_value := 0,max_value := H}},
             #{type := integer,constraints := #{min_value := 0,max_value := H}}] ->
                case Outer of
                    {0,{list,2,2,_,integers},{1,3}} -> hegel_shrink:pair(H,Xs,Evaluate);
                    _ -> Xs
                end;
            [#{type := boolean,constraints := #{p := Q}},
             #{type := integer,constraints := #{min_value := 0,max_value := H}} | _] ->
                case Outer of
                    {0,{list,Min,Max,Grouped,integers},{1,End}}
                      when Min < Max, End == length(Nodes)+1 ->
                        hegel_list_shrink:reduce(Root,Min,Max,Q,Grouped,H,Nodes,Evaluate);
                    _ -> Xs
                end;
            _ -> Xs
        end,
        Final = Confirm(final,Best),
        Blob = hegel_tape:encode(Best),
        maps:get(print_blob,Opts,true) andalso io:format(standard_error,"reproduction blob: ~s~n",[Blob]),
        #{status => failed,failures => [Final#{blob => Blob}]}
    catch throw:flaky -> failed_run(flaky,[First]) end.
