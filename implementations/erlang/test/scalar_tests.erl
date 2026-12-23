-module(scalar_tests).
-include_lib("eunit/include/eunit.hrl").
-include("hegel.hrl").
opts() -> #{test_cases => 32,seed => 7,print_blob => false}.

dependent_prefix_test() ->
    Bit = hegel_gen:integer(0,1),
    Body = fun(TC) ->
        A = hegel:draw(TC,Bit),
        B = hegel:draw(TC,Bit),
        C = hegel:draw(TC,hegel_gen:integer(min(A,B),max(A,B))),
        ?assert(min(A,B) =< C andalso C =< max(A,B))
    end,
    Ref = make_ref(),
    Observe = fun(#{draws := Xs}) -> self() ! {Ref,Xs} end,
    hegel:check(Body,#{seed => 15755400384264957320,test_cases => 11,observe => Observe}),
    Rows = [receive {Ref,Xs} -> Xs after 100 -> error(no_draw) end || _ <- lists:seq(1,11)],
    ?assertEqual([[1,0,0],[1,1,1]],lists:nthtail(9,Rows)),
    Blob = hegel_tape:encode([0,0,1]),
    ?assertError({hegel_stale_reproduction,Blob},
                 hegel:reproduce(fun(TC) -> Body(TC),error(unexpected) end,Blob)).

nested_threshold_test() ->
    ?HEGEL_CHECK(fun(Outer) ->
        ?DRAW(Start,hegel_gen:integer(1,50)),
        P = fun(_) ->
            ?DRAW(X,hegel_gen:integer(0,255)),
            hegel:assume(X rem 2 == 0),
            X >= Start andalso error({found,X})
        end,
        Min = Start + Start rem 2,
        #{status := failed,failures := [#{reason := {found,Min},blob := Blob}]} =
            hegel:run(P,(opts())#{seed := Start,test_cases := 128}),
        ?assertError({found,Min},hegel:reproduce(P,Blob)),
        ?assertEqual(Outer,hegel:current_test_case())
    end,opts()),
    ?assertError(hegel_not_in_property,hegel:current_test_case()).

serialization_test() ->
    ?HEGEL_CHECK(fun(_) ->
        ?DRAW(N,hegel_gen:integer(1,128)),
        ?DRAW_SILENT(B,hegel_gen:boolean()),
        Edge = 1 bsl (8*N-1),
        Values = [Edge-1,Edge,B,-Edge,-Edge-1],
        ?assertEqual(Values,hegel_tape:decode(hegel_tape:encode(Values))),
        ?DRAW(X,hegel_gen:integer(-Edge,Edge)),
        ?assert(X >= -Edge andalso X =< Edge)
    end,opts()).

invalid_replay_test() ->
    P = fun(_) -> ?DRAW(X,hegel_gen:integer(-1,1)), error({found,X}) end,
    [?assertError({hegel_stale_reproduction,Blob},hegel:reproduce(P,Blob))
        || Values <- [[],[true],[2]], Blob <- [hegel_tape:encode(Values)]],
    ?assertException(error,_,hegel:reproduce(P,<<"!">>)),
    ?assertError({found,-1},hegel:reproduce(P,hegel_tape:encode([-1,false]))).

health_test() ->
    P = fun(TC) -> hegel:draw(TC,hegel_gen:boolean()), hegel:reject() end,
    ?assertMatch(#{error := filter_too_much},hegel:run(P,opts())),
    ?assertMatch(#{error := unsatisfiable},hegel:run(P,(opts())#{suppress_filter => true})).

cleanup_test() ->
    R = make_ref(),
    P = fun(_) ->
        hegel:on_cleanup(fun() -> self() ! {R,first} end),
        hegel:on_cleanup(fun() -> self() ! {R,second} end)
    end,
    ok = hegel:check(P,opts()),
    ?assertEqual([second,first],[receive {R,X} -> X after 0 -> missing end || _ <- [1,2]]).

%% Reduced from the 64 choices of seed 713414. The header would need eight bits.
code_length_limit_test() ->
    Values = [-63, -1811, 6103, 428, 28664, -128, -2603, -2218, 32766, 417, -6769, 2983, -8,
              12456, 27038, -2876, -371, 6469, 2019, -407, -29, -20379, -24741,
              335, -981, -32768, 20419, -571, 17403, 8989, -3263],
    Expected = <<"AXicNc4/CoJwFMBxbQnsANEQDY0tXSGi2a2lucGpI9QFwhsoTjo4eAVRjyAeQBydVBTU"
                 "H/7g+/MN78OD9++kyTB0mWLN2EjqAYs9hjoOH9p+lHmHzx7FFz3Vblfo7xhTW4MrOham"
                 "Lf4FPg5YbtESjJeU7whfLprq2mXC9bvExGzG8Y7HM96aBcLiIkw=">>,
    ?assertEqual(Expected, hegel_tape:encode(Values)).

distant_readings_test() ->
    %% Two runs 4,896 or 7,296 bytes apart in an 8 KiB body.
    Motif = lists:seq(150,161),
    lists:foreach(fun({Gap,Saved}) ->
        Xs = [1024] ++ Motif ++ lists:duplicate(Gap,128) ++ Motif ++
             lists:duplicate(988-Gap,128) ++ lists:duplicate(12,0),
        ?assertEqual(Saved,hegel_tape:encode(Xs)),
        ?assertEqual(Xs,hegel_tape:decode(Saved))
    end, [{600,<<"AXic7djJDYMAEAPAJeKVqlNFLu5OAeESEOIxfnjkFty0VfV8bFXt4Tv7E7/xF/+xi30c4hinOMclvkiSJEmSJMkb6x8jSZIkeYVN7TmTFXtpLLw=">>},
          {900,<<"AXic7dm5EYMAEAPAw0Pkql2FP/5OgUEhIRmrQDuqQU1bVc/HVtUevrM/8Rt/8R+72MchjnGKc1ziiyRJkiRJkiRJkuRt9D+S5za150pWZPUsvA==">>}]).

counted_sum_unit_test() ->
    Prop = fun(TC) -> lists:sum(hegel:draw_counted(TC,10,false)) >= 1 andalso error(over_budget) end,
    lists:foreach(fun(Seed) ->
        #{failures := [#{blob := Blob}]} =
            hegel:run(Prop,#{seed => Seed,test_cases => 1,shrink => true,print_blob => false}),
        ?assertEqual([1,1],hegel_tape:decode(Blob))
    end,[38,275]).

counted_sum_empty_test() ->
    Prop = fun(TC) -> lists:sum(hegel:draw_counted(TC,10,false)) >= 0 andalso error(over_budget) end,
    #{failures := [#{blob := Blob}]} =
        hegel:run(Prop,#{seed => 275,test_cases => 1,shrink => true,print_blob => false}),
    ?assertEqual([0],hegel_tape:decode(Blob)).

counted_sum_generation_test() ->
    Check = fun(Shared) ->
        Prop = fun(TC) ->
            Total = lists:sum(hegel:draw_counted(TC,10,Shared)),
            Total >= 13 andalso error({over_budget,Total})
        end,
        hegel:run(Prop,#{seed => 275,test_cases => 1,shrink => false,print_blob => false})
    end,
    #{failures := [#{reason := {over_budget,13},blob := Blob}]} = Check(false),
    ?assertEqual(hegel_tape:encode([3,7,3,3]),Blob),
    ?assertMatch(#{status := passed},Check(true)).

counted_sum_replay_test() ->
    Saved = hegel_tape:encode([2,3,4,8]),
    Check = fun(Limit) ->
        fun(TC) ->
            Total = lists:sum(hegel:draw_counted(TC,8,true)),
            Total >= Limit andalso error({over_budget,Total})
        end
    end,
    ?assertError({over_budget,7},hegel:reproduce(Check(7),Saved)),
    ?assertError({hegel_stale_reproduction,Saved},hegel:reproduce(Check(8),Saved)).

short_block_test() ->
    ?assertEqual(<<"eJztwIEAAAAAgKD9qVcY4GCVASwAAQ==">>,
                 base64:encode(hegel_short_deflate:pack(<<0:2400>>))),
    Distant = <<"!ABCDEFGHIJK",0:2216,"ABCDEFGHIJK">>,
    ?assertEqual(<<"eJzt0EcRADAIALBaqRT28u+HL3dYIBLyAYlFzSPrnW38NK2BBiY=">>,
                 base64:encode(hegel_short_deflate:pack(Distant))),
    ?assertEqual(<<"AXicpcQxAQAACALB19FWNiM6dOCGG+I+LRVhFlkAzw==">>,
                 hegel_tape:encode([(1 bsl 511)+2])),
    Far = <<"!ABCDEFGHIJK",0:8008,"ABCDEFGHIJK">>,
    ?assertEqual(Far,zlib:uncompress(hegel_short_deflate:pack(Far))),
    ?assertEqual(<<"AXic7cCxEQAACMJAODv3n9Va9iBvxd4IQBs/DjIBBg==">>,
                 hegel_tape:encode([1 bsl 8104])),
    [begin
        Raw = << <<((I rem P)*131+254):8>> || I <- lists:seq(1,N) >>,
        ?assertEqual(Raw,zlib:uncompress(hegel_short_deflate:pack(Raw)))
     end || N <- lists:seq(0,128) ++ [147,148,193,257,258,259,300,301,512,1024,1025,4096,4097], P <- [1,3,7,19,37,71]],
    ok.

f262_recording_test() ->
    %% The first body above the old 1,024-byte limit.
    Prefix = binary:decode_unsigned(<<0,1,0,1,0,1,0,1,0,1>>,little),
    Number = Prefix + (Prefix bsl 8032) + (1 bsl 8112),
    ?assertEqual(<<"AXic7dOxDQAACAJBiZ3772orFUOYPxI2eJXNtl8ZgM/Sug4nCgER">>,
                 hegel_tape:encode([Number])).

long_distance_recording_test() ->
    %% Repeat the prefix after 4,050 bytes in a 4,096-byte body.
    Prefix = binary:decode_unsigned(<<"ABCDEFGHIJK">>,little),
    Number = Prefix + (Prefix bsl 32400) + (1 bsl 32680),
    Saved = <<"AXic7dc5EQAgEATBvZQETfyffyvEIIGUqmkXbbrc9lKIKZfa+phLAAAAAADgFw+jtwNctQcW">>,
    ?assertEqual(Saved,hegel_tape:encode([Number])),
    ?assertEqual([Number],hegel_tape:decode(Saved)).

boolean_pair_mutation_test() ->
    Bit = hegel_gen:boolean(),
    Pair = hegel_gen:tuple([Bit,Bit]),
    Ref = make_ref(),
    Observe = fun(#{draws := [Xs]}) -> self() ! {Ref,Xs} end,
    hegel:check(fun(TC) -> hegel:draw(TC,Pair) end,
                #{seed => 3326683751766406156,test_cases => 11,observe => Observe}),
    Rows = [receive {Ref,Xs} -> Xs after 100 -> error(no_draw) end || _ <- lists:seq(1,11)],
    ?assertEqual({false,false},lists:last(Rows)).

sample_index_test() ->
    G = hegel_gen:tuple([hegel_gen:constant(42),hegel_gen:sampled_from([a,b])]),
    Ref = make_ref(),
    Observe = fun(E) -> self() ! {Ref,E} end,
    hegel:check(fun(TC) -> hegel:draw(TC,G) end,#{seed => 7,test_cases => 12,observe => Observe}),
    lists:foreach(fun(_) ->
        receive
            {Ref,#{draws := [{42,Value}],choice_nodes := [#{value := I}]}} ->
                ?assertEqual(lists:nth(I+1,[a,b]),Value)
        after 100 -> error(no_sample)
        end
    end,lists:seq(1,12)).

bounded_list_test() ->
    G = hegel_gen:list(hegel_gen:integer(-1,1),1,3),
    Observe = fun(#{draws := [Xs],choice_nodes := Nodes}) ->
        N = length(Xs),
        ?assert(N >= 1 andalso N =< 3),
        ?assertEqual(2*N+1,length(Nodes)),
        ?assertMatch(#{value := true,was_forced := true},hd(Nodes)),
        ?assertEqual([X || #{type := integer,value := X} <- Nodes],Xs),
        ?assertEqual(N == 3,maps:get(was_forced,lists:last(Nodes))),
        ?assertEqual(false,maps:get(value,lists:last(Nodes)))
    end,
    hegel:check(fun(TC) -> hegel:draw(TC,G) end,(opts())#{observe => Observe}),
    Body = fun(TC) -> error({found,hegel:draw(TC,G)}) end,
    ?assertError({found,[1]},hegel:reproduce(Body,hegel_tape:encode([true,1,false]))),
    lists:foreach(fun(Tape) ->
        Blob = hegel_tape:encode(Tape),
        ?assertError({hegel_stale_reproduction,Blob},hegel:reproduce(Body,Blob))
    end,[[false],[true,0,1],[true,0],[false,2,false],[true,false,false]]).

forced_continuation_test() ->
    P = #{<<"kind">> => <<"list">>,<<"minimum">> => 1,<<"maximum">> => 2,
          <<"lo">> => 0,<<"hi">> => 1,<<"fail_at">> => 1},
    Request = #{<<"op">> => <<"replay">>,<<"program">> => P},
    Short = hegel_tape:encode([true,1,false]),
    Full = hegel_tape:encode([true,1,true,0,false]),
    lists:foreach(fun(Slot) ->
        lists:foreach(fun({Tape,Canonical}) ->
            Result = aufheben_check:run(Request#{<<"blob">> => hegel_tape:encode(Tape)}),
            ?assertMatch(#{event := #{verdict := fail},blob := Canonical},Result)
        end,[{[Slot,1,false],Short},{[Slot,1,true,0],Full},{[Slot,1,true,0,Slot],Full}])
    end,[false,true,7,1.0,{bytes,<<"x">>},{string,<<"x">>},{clone,[3]}]).

fixed_empty_list_test() ->
    G = hegel_gen:list(hegel_gen:boolean(),0,0),
    Ref = make_ref(),
    Observe = fun(Event) -> self() ! {Ref,Event} end,
    hegel:check(fun(TC) -> hegel:draw(TC,G) end,(opts())#{observe => Observe}),
    receive {Ref,#{draws := [[]],choice_nodes := []}} -> ok after 100 -> error(no_draw) end,
    receive {Ref,_} -> error(extra_draw) after 0 -> ok end.

fixed_pair_reduction_test() ->
    lists:foreach(fun(High) ->
        G = hegel_gen:list(hegel_gen:integer(0,High),2,2),
        Threshold = High + High div 2,
        Body = fun(TC) ->
            Xs = hegel:draw(TC,G),
            lists:sum(Xs) >= Threshold andalso error({found,Xs})
        end,
        Expected = [Threshold-High,High],
        #{failures := [#{reason := {found,Expected},blob := Blob}]} =
            hegel:run(Body,(opts())#{seed => 1,test_cases => 256}),
        ?assertEqual(Expected,hegel_tape:decode(Blob)),
        ?assertError({found,Expected},hegel:reproduce(Body,Blob))
    end,[1,3,9,31,127,256]).

variable_list_reduction_test() ->
    lists:foreach(fun({Min,Max,High,Threshold,Expected,Count,Interrupted}) ->
        G = hegel_gen:list(hegel_gen:integer(0,High),Min,Max),
        Body = fun(TC) ->
            Xs = hegel:draw(TC,G),
            lists:sum(Xs) >= Threshold andalso error({found,Xs})
        end,
        Ref = make_ref(),
        Observe = fun(E) -> self() ! {Ref,E} end,
        Options = (opts())#{seed => 7,test_cases => 256,observe => Observe},
        #{failures := [#{reason := {found,Expected},blob := Blob}]} = hegel:run(Body,Options),
        Rows = [receive {Ref,E} -> E after 100 -> error(missing_callback) end
                || _ <- lists:seq(1,Count)],
        receive {Ref,_} -> error(extra_callback) after 0 -> ok end,
        ?assertEqual(Interrupted,length([ok || #{verdict := interrupted,phase := shrink,
                                                  accepted := false,draws := []} <- Rows])),
        ?assertMatch(#{phase := final,draws := [Expected]},lists:last(Rows)),
        ?assertEqual(lists:flatmap(fun(X) -> [true,X] end,Expected) ++ [false],
                     hegel_tape:decode(Blob)),
        ?assertError({found,Expected},hegel:reproduce(Body,Blob)),
        Fixed = fun(TC) -> lists:sum(hegel:draw(TC,G)) > Threshold andalso error(unexpected) end,
        ?assertError({hegel_stale_reproduction,Blob},hegel:reproduce(Fixed,Blob))
    end,[{0,6,9,7,[7],32,12},
         {1,4,10,7,[7],32,12},
         {2,4,10,7,[0,7],54,23},
         {0,2,6,10,[4,6],63,9},
         {0,4,5,11,[1,5,5],140,48},
         {0,4,5,16,[1,5,5,5],217,61},
         {1,10,1,1,[1],19,0}]).

repeat_cuts_test() ->
    G = hegel_gen:list(hegel_gen:integer(0,2),3,4),
    lists:foreach(fun({Threshold,Count}) ->
        Body = fun(TC) ->
            Xs = hegel:draw(TC,G),
            lists:sum(Xs) >= Threshold andalso error({found,Xs})
        end,
        Ref = make_ref(),
        Options = (opts())#{seed => 1451875,test_cases => 1,
                            observe => fun(E) -> self() ! {Ref,E} end},
        Expected = [0,0,Threshold],
        #{failures := [#{reason := {found,Expected},blob := Blob}]} = hegel:run(Body,Options),
        Rows = [receive {Ref,E} -> E after 100 -> error(missing_callback) end
                || _ <- lists:seq(1,Count)],
        lists:foreach(fun(#{verdict := interrupted,phase := shrink,accepted := false,
                            draws := [],choice_nodes := Ns}) ->
            ?assertEqual([true,0,true,2,true],[maps:get(value,N) || N <- Ns])
        end,lists:sublist(Rows,37,3)),
        ?assertMatch(#{phase := final,draws := [Expected]},lists:last(Rows)),
        ?assertError({found,Expected},hegel:reproduce(Body,Blob))
    end,[{1,58},{2,63}]).

record_spans_test() ->
    %% F158. A singleton sample contributes a selection and a primitive
    %% choice, but must not contribute a second selection wrapper.
    Pair = hegel_gen:tuple([hegel_gen:boolean(),hegel_gen:sampled_from([v0])]),
    G = hegel_gen:list(Pair,0,3),
    Ref = make_ref(),
    Observe = fun(#{draws := [Xs]}) -> self() ! {Ref,Xs} end,
    hegel:check(fun(TC) -> hegel:draw(TC,G) end,
                #{seed => 7681369315912972329,test_cases => 15,observe => Observe}),
    Rows = [receive {Ref,Xs} -> Xs after 100 -> error(no_draw) end || _ <- lists:seq(1,15)],
    ?assertEqual([{true,v0},{true,v0},{false,v0}],lists:last(Rows)).

distinct_attempts_test() ->
    G = hegel_gen:unique(hegel_gen:integer(0,3),2,5),
    Ref = make_ref(),
    Observe = fun
        (#{verdict := interrupted,choice_nodes := Ns,draws := []}) ->
            ?assertEqual(10,length(Ns)), self() ! {Ref,miss};
        (#{verdict := pass,draws := [Xs]}) ->
            ?assertEqual(lists:uniq(Xs),Xs),
            ?assert(2 =< length(Xs) andalso length(Xs) =< 4)
    end,
    hegel:check(fun(TC) -> hegel:draw(TC,G) end,(opts())#{observe => Observe}),
    receive {Ref,miss} -> ok after 0 -> error(no_duplicate_attempts) end.

distinct_replay_test() ->
    G = hegel_gen:unique(hegel_gen:integer(0,2),1,2),
    Body = fun(TC) -> error({found,hegel:draw(TC,G)}) end,
    Attempts = lists:append(lists:duplicate(5,[true,1])),
    Blob = hegel_tape:encode(Attempts ++ [false]),
    ?assertError({found,[1]},hegel:reproduce(Body,Blob)),
    Fixed = fun(TC) -> [1] = hegel:draw(TC,G) end,
    ?assertError({hegel_stale_reproduction,Blob},hegel:reproduce(Fixed,Blob)),
    lists:foreach(fun(Suffix) ->
        Stale = hegel_tape:encode(Attempts ++ Suffix),
        ?assertError({found,[1]},hegel:reproduce(Body,Stale))
    end,[[],[true,2,false],[42]]).

filtered_attempts_test() ->
    G = hegel_gen:filter(fun(N) -> N rem 2 /= 0 end,hegel_gen:integer(0,6)),
    Body = fun(TC) -> error({found,hegel:draw(TC,G)}) end,
    ?assertError({found,3},hegel:reproduce(Body,hegel_tape:encode([0,2,3]))),
    Bad = hegel_tape:encode([0,2,4,3]),
    ?assertError({hegel_stale_reproduction,Bad},hegel:reproduce(Body,Bad)),
    Never = hegel_gen:filter(fun(_) -> false end,hegel_gen:integer(1,1)),
    P = fun(TC) -> hegel:draw(TC,Never) end,
    ?assertMatch(#{error := filter_too_much},hegel:run(P,opts())),
    ?assertMatch(#{error := unsatisfiable},hegel:run(P,(opts())#{suppress_filter => true})).

position_replay_test() ->
    Pick = fun(G,Tape) ->
        hegel:reproduce(fun(TC) -> error({found,hegel:draw(TC,G)}) end,hegel_tape:encode(Tape))
    end,
    G = hegel_gen:subsequence([a,b,a],2,2),
    ?assertError({found,[a,a]},Pick(G,[2,0])),
    ?assertError({found,[b,a]},Pick(G,[2,1])),
    ?assertError({found,[b,a,a]},Pick(hegel_gen:permutation([a,b,a]),[1,1,0])),
    Bad = hegel_tape:encode([2,2]),
    ?assertError({hegel_stale_reproduction,Bad},Pick(G,[2,2])),
    Dict = hegel_gen:dict([a,b],hegel_gen:boolean(),1,2),
    ?assertError({found,#{a := true,b := false}},Pick(Dict,[true,1,false,true,0,true])),
    ?assertError(badarg,hegel_gen:dict([a,a],hegel_gen:boolean(),1,2)).

branch_replay_test() ->
    G = hegel_gen:one_of([hegel_gen:constant(a),hegel_gen:boolean()]),
    Body = fun(TC) -> error({found,hegel:draw(TC,G)}) end,
    ?assertError({found,a},hegel:reproduce(Body,hegel_tape:encode([0]))),
    ?assertError({found,true},hegel:reproduce(Body,hegel_tape:encode([1,true]))),
    Bad = hegel_tape:encode([1,1]),
    ?assertError({hegel_stale_reproduction,Bad},hegel:reproduce(Body,Bad)).

list_pass_priority_test() ->
    %% F163. A deletion changes the priority of later passes. Matching the
    %% final sum alone would miss a different ordering of rejected probes.
    G = hegel_gen:list(hegel_gen:integer(0,3),3,5),
    Body = fun(TC) ->
        Xs = hegel:draw(TC,G),
        lists:sum(Xs) >= 9 andalso error({found,Xs})
    end,
    Ref = make_ref(),
    Observe = fun(E) -> self() ! {Ref,E} end,
    Options = (opts())#{seed => 1451900,test_cases => 3,observe => Observe},
    #{failures := [#{reason := {found,[3,3,3]},blob := Blob}]} = hegel:run(Body,Options),
    Rows = [receive {Ref,E} -> E after 100 -> error(missing_callback) end
            || _ <- lists:seq(1,198)],
    receive {Ref,_} -> error(extra_callback) after 0 -> ok end,
    ?assertMatch(#{phase := shrink,accepted := true},lists:nth(131,Rows)),
    ?assertEqual([[3,0,3],[3,1,3],[3,3,0],[3,3,1],[3,3,2],[1,1,1]],
                 [Xs || #{draws := [Xs]} <- lists:sublist(Rows,132,6)]),
    ?assertError({found,[3,3,3]},hegel:reproduce(Body,Blob)).

list_replay_requires_threshold_test() ->
    List = #{<<"kind">> => <<"list">>,<<"minimum">> => 1,<<"maximum">> => 3,
             <<"lo">> => 0,<<"hi">> => 2},
    Request = #{<<"op">> => <<"replay">>,<<"program">> => List,
                <<"blob">> => hegel_tape:encode([true,1,false])},
    ?assertError(missing_list_threshold,aufheben_check:run(Request)),
    ?assertMatch(#{event := #{verdict := pass}},
                 aufheben_check:run(Request#{<<"program">> := List#{<<"fail_at">> => 2}})).

binary_tree_mutation_test() ->
    Tree = hegel_gen:binary_tree(hegel_gen:integer(-2,2),3,5),
    Ref = make_ref(),
    Observe = fun(Event) -> self() ! {Ref,Event} end,
    ok = hegel:check(fun(TC) -> hegel:draw(TC,Tree) end,(opts())#{observe => Observe}),
    Events = [receive {Ref,E} -> E after 0 -> error(missing_event) end || _ <- lists:seq(1,32)],
    %% The copied prefix requests two retries. The next finish must stop.
    #{draws := [-2],choice_nodes := Nodes} = lists:nth(11,Events),
    ?assertEqual([true,4,false,2,true,false,0,true,false,-2,false],
                 [V || #{value := V} <- Nodes]),
    ?assertMatch(#{was_forced := true,constraints := #{p := 0.5}},lists:last(Nodes)),
    ?assertMatch(#{draws := [{{-2,-2},-2}]},lists:last(Events)).

binary_tree_replay_test() ->
    Tree = hegel_gen:binary_tree(hegel_gen:integer(-2,2),3,5),
    Property = fun(TC) -> error({found,hegel:draw(TC,Tree)}) end,
    #{status := failed,failures := [#{blob := Blob,reason := {found,X}}]} =
        hegel:run(Property,(opts())#{test_cases := 1}),
    ?assertEqual({{-2,{-2,2}},0},X),
    ?assertError({found,X},hegel:reproduce(Property,Blob)),
    RetryPrefix = [true,4,false,2,true,false,0,true,false,-2],
    %% The third retry is forced false even on a missing or stale slot.
    [?assertError({found,-2},hegel:reproduce(Property,hegel_tape:encode(RetryPrefix++Suffix)))
     || Suffix <- [[],[false],[true],[1]]],
    [begin
        Bad = hegel_tape:encode(Tape),
        ?assertError({hegel_stale_reproduction,Bad},hegel:reproduce(Property,Bad))
     end || Tape <- [[true,4,false,2], [true,6,false,0,false],
                     [false,true,true,true,true]]],
    ok.

binary_tree_leaf_budget_test() ->
    Tree = hegel_gen:binary_tree(hegel_gen:integer(0,1),1,1),
    Fail = fun(TC) -> error({found,hegel:draw(TC,Tree)}) end,
    %% A second leaf exceeds the cap before its value or a retry flag is drawn.
    Cut = [true,false,1,false],
    Last = hegel_tape:encode(lists:append(lists:duplicate(8,Cut))++[false,0,false]),
    ?assertError({found,0},hegel:reproduce(Fail,Last)),
    Exhausted = hegel_tape:encode(lists:append(lists:duplicate(9,Cut))++[false,0,false]),
    ?assertError({hegel_stale_reproduction,Exhausted},hegel:reproduce(Fail,Exhausted)).

binary_tree_bounds_test() ->
    ?HEGEL_CHECK(fun(TC) ->
        Depth = hegel:draw(TC,hegel_gen:integer(0,9)),
        Leaves = hegel:draw(TC,hegel_gen:integer(1,32)),
        G = hegel_gen:binary_tree(hegel_gen:boolean(),Depth,Leaves),
        {D,N} = tree_size(hegel:draw(TC,G)),
        ?assert(D =< Depth andalso N =< Leaves)
    end,(opts())#{test_cases := 128}).

tree_size({A,B}) ->
    {DA,NA} = tree_size(A),
    {DB,NB} = tree_size(B),
    {1+max(DA,DB),NA+NB};
tree_size(X) when is_boolean(X) -> {0,1}.

counted_bounds_test() ->
    ?HEGEL_CHECK(fun(TC) ->
        High = hegel:draw(TC,hegel_gen:integer(0,65)),
        Sized = hegel:draw(TC,hegel_gen:boolean()),
        Xs = hegel:draw_counted(TC,High,Sized),
        ?assert(length(Xs) =< High),
        Limit = if Sized -> High div max(1,length(Xs)); true -> High end,
        ?assert(lists:all(fun(X) -> X >= 0 andalso X =< Limit end,Xs))
    end,(opts())#{test_cases := 128}).

counted_run(High,Sized,K,Seed,Budget) ->
    Ref = make_ref(),
    Observe = fun(E) -> self() ! {Ref,E} end,
    Body = fun(TC) ->
        Xs = hegel:draw_counted(TC,High,Sized),
        hegel:assume(length(Xs) rem max(1,K) == 0),
        length(Xs) >= K andalso error({found,Xs})
    end,
    #{status := failed,failures := [#{blob := Blob,reason := {found,Xs}}]} =
        hegel:run(Body,#{observe => Observe,seed => Seed,test_cases => Budget,print_blob => false}),
    ?assertEqual(lists:duplicate(K,0),Xs),
    ?assertEqual([K|Xs],hegel_tape:decode(Blob)),
    ?assertError({found,Xs},hegel:reproduce(Body,Blob)),
    collect_events(Ref).

collect_events(Ref) -> receive {Ref,E} -> [E|collect_events(Ref)] after 0 -> [] end.

counted_continuation_test() ->
    Events = counted_run(17,true,0,0,3),
    ?assertEqual(33,length(Events)),
    ?assertMatch(#{phase := shrink,verdict := interrupted,
                   draws := [17,0,1,0,1,1,0,0,0,0,1,1,0,0,1,1,0]},lists:nth(8,Events)).

counted_duplicates_test() ->
    Events = counted_run(15,false,0,7624080738303461111,1),
    ?assertEqual(67,length(Events)),
    ?assertEqual([[11,0,0,2,12,8,8,0,9,6,0,0],[11,0,0,2,12,0,0,0,9,6,0,0],[0]],
                 [Xs || #{accepted := true,draws := Xs} <- Events]).

counted_positive_minimum_test() ->
    Sized = counted_run(10,true,3,7,32),
    ?assertEqual(395,length(Sized)),
    ?assertMatch(#{draws := [4,2,1,0],verdict := interrupted},lists:nth(42,Sized)),
    Ordinary = counted_run(10,false,7,301,32),
    ?assertEqual(169,length(Ordinary)),
    ?assertMatch(#{draws := [7,2,0,4,2,2,0,0],accepted := true},lists:nth(66,Ordinary)).

counted_replay_test() ->
    Blob = hegel_tape:encode([1,10,9]),
    P = #{<<"kind">> => <<"counted">>,<<"lo">> => 0,<<"hi">> => 10,
          <<"sized">> => true,<<"fail_at">> => 2},
    Req = #{<<"op">> => <<"replay">>,<<"program">> => P,<<"blob">> => Blob},
    #{event := #{verdict := pass,draws := [1,10]},blob := Used} = aufheben_check:run(Req),
    ?assertEqual([1,10],hegel_tape:decode(Used)),
    ?assertError(missing_replay_threshold,
                 aufheben_check:run(Req#{<<"program">> := maps:remove(<<"fail_at">>,P)})),
    Fail = fun(TC) -> error({found,hegel:draw_counted(TC,10,true)}) end,
    ?assertError({found,[10]},hegel:reproduce(Fail,Blob)),
    [begin B = hegel_tape:encode(T),
           ?assertError({hegel_stale_reproduction,B},hegel:reproduce(Fail,B))
     end || T <- [[2,10,9],[2,1],[true,1],[1,true]]],
    ok.

address_mutation_test() ->
    Ref = make_ref(),
    Body = fun(TC) -> self() ! {Ref,hegel:draw(TC,hegel_gen:ipv4())} end,
    hegel:check(Body,#{seed => 6260705749513799524,test_cases => 11}),
    Rows = [receive {Ref,X} -> X after 100 -> error(no_draw) end || _ <- lists:seq(1,11)],
    ?assertEqual({7,236,38,127},lists:last(Rows)).

address_constraints_test() ->
    G = hegel_gen:ipv4({192,0,2,254},31),
    hegel:check(fun(TC) ->
        {192,0,2,N} = hegel:draw(TC,G),
        ?assert(N == 254 orelse N == 255),
        ?assert(lists:member(tuple_size(hegel:draw(TC,hegel_gen:ip())),[4,8])),
        ?assertMatch(<<_:48,4:4,_:12,2:2,_:62>>,hegel:draw(TC,hegel_gen:uuid(4,false)))
    end,(opts())#{test_cases => 128}),
    ?assertError(badarg,hegel_gen:ipv4({192,0,2,1},24)),
    ?assertError(function_clause,hegel_gen:uuid(5,true)).

address_replay_test() ->
    Blob = hegel_tape:encode([1,18,(1 bsl 121)-1,true,0,0]),
    Body = fun(TC) ->
        IP = hegel:draw(TC,hegel_gen:ipv6()),
        Nil = hegel:draw(TC,hegel_gen:uuid(undefined,true)),
        Raw = hegel:draw(TC,hegel_gen:uuid()),
        {IP,Nil,Raw}
    end,
    Expected = {{16#fdff,65535,65535,65535,65535,65535,65535,65535},<<0:128>>,<<1:128>>},
    ?assertError({found,Expected},hegel:reproduce(fun(TC) -> error({found,Body(TC)}) end,Blob)),
    ?assertError({hegel_stale_reproduction,Blob},
                 hegel:reproduce(fun(TC) -> ?assertEqual(Expected,Body(TC)) end,Blob)).

sized_draws_test() ->
    Bytes = hegel_gen:binary(255,257),
    Text = hegel_gen:text(5,13,<<$a,16#1f642/utf8,0,16#1f642/utf8>>),
    Char = hegel_gen:characters(#{min_codepoint => 16#d7ff,max_codepoint => 16#e000,
        include_characters => <<"!">>,exclude_characters => <<16#e000/utf8>>}),
    hegel:check(fun(TC) ->
        N = byte_size(hegel:draw(TC,Bytes)),
        ?assert(N >= 255 andalso N =< 257),
        Xs = unicode:characters_to_list(hegel:draw(TC,Text)),
        ?assert(length(Xs) >= 5 andalso length(Xs) =< 13),
        ?assert(lists:all(fun(X) -> lists:member(X,[0,$a,16#1f642]) end,Xs)),
        ?assert(lists:member(hegel:draw(TC,Char),[<<"!">>,<<16#d7ff/utf8>>])),
        ?assertEqual(<<>>,hegel:draw(TC,hegel_gen:text(0,5,<<>>)))
    end,(opts())#{test_cases => 128}),
    ?assertError(badarg,hegel_gen:text(1,3,<<>>)),
    ?assertError(badarg,hegel_gen:characters(#{codec => ascii,include_characters => <<16#1f642/utf8>>})).

sized_replay_test() ->
    B = <<0,255>>,
    S = <<$a,16#1f642/utf8,0>>,
    P = fun(TC) ->
        error({found,hegel:draw(TC,hegel_gen:binary(2,2)),hegel:draw(TC,hegel_gen:text(3,3,S))})
    end,
    Blob = hegel_tape:encode([{bytes,B},{string,S}]),
    ?assertError({found,B,S},hegel:reproduce(P,Blob)),
    Changed = fun(TC) ->
        B = hegel:draw(TC,hegel_gen:binary(2,2)),
        S = hegel:draw(TC,hegel_gen:text(3,3,S))
    end,
    ?assertError({hegel_stale_reproduction,Blob},hegel:reproduce(Changed,Blob)),
    lists:foreach(fun(Xs) ->
        Bad = hegel_tape:encode(Xs),
        ?assertError({hegel_stale_reproduction,Bad},hegel:reproduce(P,Bad))
    end,[[],[{string,<<"ab">>}],[{bytes,B}],[{bytes,B},{bytes,<<"aaa">>}],[{bytes,B},{string,<<"aab">>}]]).

floating_open_bounds_test() ->
    lists:foreach(fun(W) ->
        Positive = hegel_gen:float(W,-0.0,1.0,true,false),
        Negative = hegel_gen:float(W,-1.0,0.0,false,true),
        hegel:check(fun(TC) ->
            ?assert(hegel:draw(TC,Positive) > 0.0),
            ?assert(hegel:draw(TC,Negative) < 0.0)
        end,opts()),
        ?assertError(badarg,hegel_gen:float(W,-0.0,+0.0,true,true))
    end,[32,64]).

floating_replay_test() ->
    hegel:check(fun(TC) ->
        X = hegel:draw(TC,hegel_gen:float(32,-1,1)),
        ?assert(is_float(X) andalso X >= -1 andalso X =< 1)
    end,opts()),
    ?assertError(badarg,hegel_gen:float(+0.0,-0.0)),
    Blob = <<"AAEAAAACNQXqTEdiT84=">>,
    Draw = fun(TC) -> hegel:draw(TC,hegel_gen:float(32,undefined,undefined)) end,
    ?assertError({found,16#47ed891d20000000},
                 hegel:reproduce(fun(TC) -> error({found,hegel_floats:bits(Draw(TC))}) end,Blob)),
    ?assertError({hegel_stale_reproduction,Blob},hegel:reproduce(Draw,Blob)),
    lists:foreach(fun(N) ->
        V = {ieee,N}, B = hegel_tape:encode([V]),
        ?assertEqual([V],hegel_tape:decode(B)),
        ?assertError({found,V},hegel:reproduce(fun(TC) -> error({found,Draw(TC)}) end,B))
    end,[16#7ff0000000000123,16#fff8000000000123]).

unused_text_replay_test() ->
    Prefix = <<0,2:32/little,1,1,4,1:32/little>>,
    First = fun(TC) -> hegel:draw(TC,hegel_gen:boolean()) end,
    Stop = fun(TC) -> error({found,First(TC)}) end,
    More = fun(TC) -> First(TC), error({unexpected,hegel:draw(TC,hegel_gen:text(1,1))}) end,
    lists:foreach(fun(C) ->
        Blob = base64:encode(<<Prefix/binary,C:32/little>>),
        Values = hegel_tape:decode(Blob),
        ?assertEqual(Values,hegel_tape:decode(hegel_tape:encode(Values))),
        ?assertError({found,true},hegel:reproduce(Stop,Blob)),
        ?assertError({hegel_stale_reproduction,Blob},hegel:reproduce(More,Blob))
    end,[16#d800,16#110000,16#ffffffff]),
    Short = base64:encode(<<Prefix/binary,0:24>>),
    ?assertError(function_clause,hegel_tape:decode(Short)).

clone_interleaving_test() ->
    Ref = make_ref(),
    G = hegel_gen:integer(0,255),
    Body = fun(TC) ->
        Child = hegel:clone(TC),
        X = hegel:draw(TC,G),
        Other = hegel:clone(TC),
        Grand = hegel:clone(Child),
        Flag = hegel:draw(Child,hegel_gen:boolean()),
        A = hegel:draw(Grand,G),
        B = hegel:draw(Other,G),
        C = hegel:draw(Child,G),
        self() ! {Ref,Child,Grand,[X,Flag,A,B,C]}
    end,
    Observe = fun(#{draws := Xs,choice_nodes := Nodes}) -> self() ! {Ref,Xs,Nodes} end,
    hegel:check(Body,#{seed => 13247,test_cases => 1,observe => Observe}),
    Expected = [75,true,43,232,77],
    receive {Ref,Child,Grand,Expected} ->
        ?assertEqual(undefined,get(Child)),
        ?assertEqual(undefined,get({hegel_stream,Grand})),
        ?assertEqual(undefined,get({hegel_stream,Child,float}))
    after 100 -> error(missing_interleaving) end,
    receive {Ref,Expected,Nodes} ->
        ?assertEqual([{clone,[{clone,[43]},true,77]},75,{clone,[232]}],
                     lists:map(fun hegel_tape:value/1,Nodes)),
        ?assertMatch(#{constraints := #{spans := [[_,1,2,false],[_,1,2,false],
                                                   [_,2,3,false],[_,2,3,false]]}},hd(Nodes))
    after 100 -> error(missing_observation) end.

clone_scalar_test() ->
    Ref = make_ref(),
    Draw = fun(TC) -> hegel:draw(hegel:clone(TC),hegel_gen:integer(0,10)) end,
    Body = fun(TC) -> error({found,Draw(TC)}) end,
    Observe = fun(E) -> self() ! {Ref,E} end,
    #{failures := [#{blob := Blob,reason := {found,0}}]} =
        hegel:run(Body,#{seed => 3,test_cases => 1,observe => Observe,print_blob => false}),
    Rows = [receive {Ref,E} -> E after 100 -> error(missing_event) end || _ <- lists:seq(1,52)],
    ?assertMatch(#{draws := [8],phase := generate},hd(Rows)),
    ?assertMatch(#{phase := shrink,accepted := false,verdict := interrupted,
                   choice_nodes := [#{value := [],constraints :=
                       #{spans := [[_,0,0,false],[_,0,0,false]]}}]},lists:nth(7,Rows)),
    ?assertMatch(#{phase := final,draws := [0]},lists:last(Rows)),
    ?assertEqual([{clone,[0]}],hegel_tape:decode(Blob)),
    ?assertError({found,0},hegel:reproduce(Body,Blob)),
    ?assertError({hegel_stale_reproduction,Blob},hegel:reproduce(Draw,Blob)),
    Raw = hegel_tape:encode([0]),
    ?assertError({hegel_stale_reproduction,Raw},hegel:reproduce(Body,Raw)),
    Empty = hegel_tape:encode([{clone,[]}]),
    ?assertError({hegel_stale_reproduction,Empty},hegel:reproduce(Body,Empty)).

clone_offset_test() ->
    Base = 1 bsl 255,
    Body = fun(TC) ->
        Child = hegel:clone(hegel:clone(TC)),
        X = hegel:draw(Child,hegel_gen:integer(Base,Base+20)),
        X >= Base+5 andalso error({found,X})
    end,
    Minimum = Base+5,
    #{failures := [#{blob := Blob,reason := {found,Minimum}}]} = hegel:run(Body,opts()),
    ?assertEqual([{clone,[{clone,[Minimum]}]}],hegel_tape:decode(Blob)),
    ?assertError({found,Minimum},hegel:reproduce(Body,Blob)).

%% Check the public callback, including interruptions, separately from the
%% portable adapter. Counts are from the pinned oracle at seed 7, budget 32.
clone_window(Draw,Low,High,Want,Expected) ->
    Ref = make_ref(),
    Observe = fun(E) -> self() ! {Ref,E} end,
    Body = fun(TC) ->
        {A,B} = Draw(TC),
        Low =< A+B andalso A+B =< High andalso error({found,A,B})
    end,
    #{failures := [#{blob := Blob}]} = hegel:run(Body,(opts())#{observe => Observe}),
    Gather = fun Collect(Acc) ->
        receive {Ref,E} -> Collect([E|Acc]) after 0 -> lists:reverse(Acc) end
    end,
    Trace = Gather([]),
    Interrupted = [Xs || #{verdict := interrupted,draws := Xs} <- Trace],
    Wins = [Xs || #{accepted := true,draws := Xs} <- Trace],
    ?assertEqual(Expected,{length(Trace),length(Interrupted),length(Wins)}),
    ?assertEqual(Want,maps:get(draws,lists:last(Trace))),
    [X,Y] = Want,
    ?assertError({found,X,Y},hegel:reproduce(Body,Blob)),
    ?assertError({hegel_stale_reproduction,Blob},hegel:reproduce(Draw,Blob)),
    {hegel_tape:decode(Blob),Interrupted,Wins}.

clone_pair_transfer_test() ->
    Draw = fun(TC) ->
        Leaf = hegel:clone(hegel:clone(TC)),
        A = hegel:draw(Leaf,hegel_gen:integer(0,300)),
        {A,hegel:draw(Leaf,hegel_gen:integer(0,9))}
    end,
    {Tape,Cuts,_} = clone_window(Draw,25,9999,[16,9],{188,108,8}),
    ?assertEqual([{clone,[{clone,[16,9]}]}],Tape),
    ?assertEqual([[0],[289],[0],[9]],lists:sublist([Xs || Xs <- Cuts,Xs /= []],4)).

clone_pair_negative_test() ->
    Draw = fun(TC) ->
        Leaf = hegel:clone(TC),
        G = hegel_gen:integer(-40,13),
        A = hegel:draw(Leaf,G),
        {A,hegel:draw(Leaf,G)}
    end,
    {_,_,Wins} = clone_window(Draw,-39,-11,[0,-11],{87,46,3}),
    ?assertEqual([[0,-26],[0,-13],[0,-11]],Wins).

clone_sibling_cancellation_test() ->
    Base = 1 bsl 255,
    Draw = fun(TC) ->
        Left = hegel:clone(TC),
        Right = hegel:clone(TC),
        Y = hegel:draw(Right,hegel_gen:integer(-Base-20,-Base)),
        {Y,hegel:draw(Left,hegel_gen:integer(Base,Base+20))}
    end,
    {Tape,Cuts,_} = clone_window(Draw,7,16,[-Base,Base+7],{162,109,8}),
    ?assertEqual([{clone,[Base+7]},{clone,[-Base]}],Tape),
    ?assert(lists:member([-Base-3],Cuts)).
