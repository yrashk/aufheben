:- use_module('../prolog/protocol', []).
:- initialization(logtalk_load(hegel, [report(off), scratch_directory('./.lgt_tmp/')])).

holds_for(Property, Value) :- Property::holds(Value).

count_for(Property, Count, Verdict) :- Property::judge(Count, Verdict).

dispatch(Request, Response) :- hegel::answer(Request, Response).
main :- protocol:serve(user:dispatch).
test :- logtalk_load(properties, [report(off),scratch_directory('./.lgt_tmp/')]), examples::test.
