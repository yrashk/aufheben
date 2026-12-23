-module(hegel_tree).
-export([draw/4]).

-define(GROW,0.95).

draw(TC,Leaf,Depth,Max) ->
    Target = case Max >= 2 andalso hegel:choice(TC,{boolean,0.75}) of
        true -> hegel:choice(TC,{tree_target,Max});
        false -> 1
    end,
    attempt(TC,Leaf,Depth,Max,Target,0,0).

%% All completed branches have two children. The arity estimate therefore
%% stays at two, including after an attempt exhausts its leaf budget.
attempt(_,_,_,_,_,9,_) -> throw(hegel_overrun);
attempt(TC,Leaf,Depth,Max,Target,I,Reprices) ->
    Effective = max(1,Target bsr I),
    Tail = 1.0/(2*(2+I)-1),
    {Boundary,Middle,_} = profile(Effective,Tail,Depth),
    case subtree(TC,Leaf,{Depth,Boundary,Middle,Tail},0,Max) of
        exhausted -> attempt(TC,Leaf,Depth,Max,Target,I+1,Reprices);
        {Tree,Left} ->
            {_,_,Reachable} = profile(Effective,0.0,Depth),
            Short = 2*(Max-Left) < Effective andalso Effective =< 2*Reachable,
            case hegel:choice(TC,{tree_retry,Short,Reprices >= 2}) of
                true -> attempt(TC,Leaf,Depth,Max,Target,I+1,Reprices+1);
                false -> Tree
            end
    end.

%% Interpolate at the depth where one more level of rapid branching
%% would overshoot the target. Beyond it the process uses the tail rate.
profile(_,Tail,0) -> {0,Tail,1.0};
profile(Target,Tail,Depth) ->
    Lo = (1.0-Tail)/(1.0-2.0*Tail),
    level(Target,Tail,Depth,0,Lo).

level(Target,Tail,Depth,I,Lo) ->
    Hi = (1.0-?GROW) + ?GROW*2.0*Lo,
    if Hi < Target, I < Depth -> level(Target,Tail,Depth,I+1,Hi);
       Hi =< Target -> {I,?GROW,Hi};
       Lo >= Target -> {I,Tail,Lo};
       true -> {I,Tail+(?GROW-Tail)*((Target-Lo)/(Hi-Lo)),Target}
    end.

%% Return exhaustion through every open span. A discarded attempt still
%% contributes both choice nodes and span boundaries to later mutations.
subtree(TC,Leaf,{Depth,Boundary,Middle,Tail}=Profile,I,Left) ->
    P = if I >= Depth -> 0.0; I < Boundary -> ?GROW;
           I == Boundary -> Middle; true -> Tail end,
    case hegel:choice(TC,{tree_branch,P}) of
        false when Left == 0 -> exhausted;
        false -> {hegel_gen:run(Leaf,TC),Left-1};
        true ->
            Child = fun(N) ->
                hegel:span(TC,tree,fun() -> subtree(TC,Leaf,Profile,I+1,N) end)
            end,
            hegel:span(TC,pair,fun() ->
                case Child(Left) of
                    exhausted -> exhausted;
                    {A,Remaining} ->
                        case Child(Remaining) of
                            exhausted -> exhausted;
                            {B,After} -> {{A,B},After}
                        end
                end
            end)
    end.
