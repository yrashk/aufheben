type value = Flag of bool | Number of Z.t | Clone of value list
  | Float of int64 | Bytes of string | Text of string
  | Non_scalar_text of string

let limit = 16 lsl 20
let transform run input =
  let pos = ref 0 and out = Buffer.create 128 in
  let read buf =
    let n = min (Bytes.length buf) (String.length input - !pos) in
    Bytes.blit_string input !pos buf 0 n;
    pos := !pos + n;
    n
  in
  let write buf n =
    if Buffer.length out + n > limit then invalid_arg "oversize tape";
    Buffer.add_subbytes out buf 0 n
  in
  run read write;
  Buffer.contents out

let encode values =
  let buf = Buffer.create 64 in
  let count n = Buffer.add_int32_le buf (Int32.of_int n) in
  let rec records values =
    count (List.length values);
    List.iter (function
      | Float raw -> Buffer.add_uint8 buf 2; Buffer.add_int64_le buf raw
      | Bytes s ->
        Buffer.add_uint8 buf 3; count (String.length s); Buffer.add_string buf s
      | Non_scalar_text words ->
        Buffer.add_uint8 buf 4; count (String.length words / 4); Buffer.add_string buf words
      | Text s ->
        let xs = Sized.scalars s in
        Buffer.add_uint8 buf 4; count (List.length xs); List.iter count xs
      | Clone xs -> Buffer.add_uint8 buf 5; records xs
      | Flag b -> Buffer.add_uint8 buf 1; Buffer.add_uint8 buf (Bool.to_int b)
      | Number x ->
        Buffer.add_uint8 buf 0;
        Buffer.add_uint8 buf 10;
        let mag = if Z.sign x < 0 then Z.lognot x else x in
        let n = Z.numbits mag / 8 + 1 in
        count n;
        for j = 0 to n-1 do
          Buffer.add_uint8 buf (Z.to_int (Z.extract x (8*j) 8))
        done) values in
  records values;
  let raw = Buffer.contents buf in
  let packed = match Short_deflate.pack raw with
    | Some block -> block
    | None -> transform (Zlib.compress ~level:6 ~header:true) raw in
  Base64.encode_string (if String.length packed < String.length raw
    then "\001" ^ packed else "\000" ^ raw)

let decode blob =
  let data = Base64.decode_exn blob in
  let input = String.sub data 1 (String.length data - 1) in
  let raw = match String.get_uint8 data 0 with
    | 0 when String.length input <= limit -> input
    | 1 -> transform (Zlib.uncompress ~header:true) input
    | _ -> invalid_arg "bad envelope"
  in
  let pos = ref 0 in
  let take n =
    if n < 0 || n > String.length raw - !pos then invalid_arg "short tape";
    let start = !pos in pos := start + n; start
  in
  let byte () = String.get_uint8 raw (take 1) in
  let count () = Int32.to_int (String.get_int32_le raw (take 4)) in
  let rec records depth =
    if depth > 100 then invalid_arg "clone depth";
    let length = count () in
    if length > (String.length raw - !pos) / 2 then invalid_arg "short tape";
    List.init length (fun _ ->
      let tag = byte () in
      if tag = 5 then Clone (records (depth+1)) else
      match tag with
      | 2 -> Float (String.get_int64_le raw (take 8))
      | 3 ->
        let size = count () in
        let start = take size in
        Bytes (String.sub raw start size)
      | 4 ->
        let size = count () in
        if size<0 || size>(String.length raw - !pos)/4 then invalid_arg "short text choice";
        (* The tape permits arbitrary u32 words. Only a requested text
           choice needs Unicode scalars. Keep other words distinguishable
           from both a valid string and an incomplete record. *)
        let start = take (4 * size) in
        let buf = Buffer.create size in
        let rec text i =
          if i = size then Text (Buffer.contents buf)
          else
            let x = Int32.to_int (String.get_int32_le raw (start + 4 * i)) in
            if not (Uchar.is_valid x) then Non_scalar_text (String.sub raw start (4 * size))
            else (Buffer.add_utf_8_uchar buf (Uchar.of_int x); text (i + 1))
        in
        text 0
      | 1 -> Flag (byte () <> 0)
      | 0 ->
        let sub = byte () in
        if sub>10 then invalid_arg "unsupported integer tag";
        let n = if sub = 10 then count () else 1 lsl (sub mod 5) in
        let start = take n in
        let x = Z.of_bits (String.sub raw start n) in
        let negative = (sub < 5 || sub = 10) && n > 0 && Z.testbit x (8*n-1) in
        Number (if negative then Z.sub x (Z.shift_left Z.one (8*n)) else x)
      | _ -> invalid_arg "unsupported choice") in
  records 0
