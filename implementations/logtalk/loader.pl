:- use_module('../prolog/protocol', []).
:- initialization(logtalk_load(hegel, [report(off), scratch_directory('./.lgt_tmp/')])).

dispatch(Request, Response) :- hegel::answer(Request, Response).
main :- protocol:serve(user:dispatch).
test :- logtalk_load(properties, [report(off),scratch_directory('./.lgt_tmp/')]), examples::test.
