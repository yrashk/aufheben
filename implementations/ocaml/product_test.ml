(* The outer product has two copy-compatible subproducts despite the
   spelling of the first flag. Compare the first mutated callback. *)
module J = Yojson.Safe
open J.Util

let check path =
  let ic,oc = Unix.open_process_args path [|path|] in
  let reply =
    Fun.protect ~finally:(fun () ->
      if Unix.close_process (ic,oc) <> Unix.WEXITED 0 then failwith path)
      (fun () ->
        let block first = `Assoc ["kind",`String "tuple"; "parts",`List [
          first; `Assoc ["kind",`String "weighted";"p",`Float 0.]]] in
        let parts = [block (`Assoc ["kind",`String "boolean"]);
                     block (`Assoc ["kind",`String "weighted";"p",`Float 0.5])] in
        let program = `Assoc ["kind",`String "tuple";"parts",`List parts] in
        J.to_channel oc (`Assoc ["seed",`Int 1465921; "budget",`Int 11; "program",program]);
        output_char oc '\n';
        flush oc;
        J.from_string (input_line ic))
  in
  let draws = reply |> member "trace" |> index 10 |> member "draws" in
  if not (J.equal draws (J.from_string "[[[false,false],[true,false]]]")) then
    failwith (path ^ " callback 11: " ^ J.to_string draws)

let () = check Sys.argv.(1); check Sys.argv.(2)
