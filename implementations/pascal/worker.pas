program Worker;
{$mode objfpc}{$H+}{$modeswitch nestedprocvars}
uses SysUtils, fpjson, jsonparser, Hegel, Products, WideInts, IntegerTapes, ScalarWindows, DecimalMaps;

type
  TTriple = array[0..2] of TWide;
  EUnsupported = class(Exception);

function Digits(Value: TJSONData): String;
begin
  if Value.JSONType = jtArray then begin
    if (Value.Count <> 2) or (Value.Items[0].AsString <> 'integer') then
      raise EUnsupported.Create('integer encoding');
    Exit(Value.Items[1].AsString);
  end;
  if Value.JSONType <> jtNumber then raise EUnsupported.Create('not a number');
  Result := Value.AsString;
end;

function Tagged(const Value: String): String;
begin
  if (CompareInteger(Value, '-9223372036854775808') <= 0) or
     (CompareInteger(Value, '9223372036854775807') > 0) then
    Exit('["integer","' + Value + '"]');
  Result := Value;
end;

function TupleOrder(A,B: TJSONData; Depth: Integer = 0): Integer;
var I: Integer;
  function IsTuple(X: TJSONData): Boolean;
  begin
    Result := (X.JSONType = jtArray) and
      ((X.Count = 0) or (X.Items[0].JSONType <> jtString));
  end;
  function Numeric(X: TJSONData): String;
  begin
    if X.JSONType = jtBoolean then Exit(IntToStr(Ord(X.AsBoolean)));
    Result := Digits(X);
  end;
begin
  if (Depth > 32) or (IsTuple(A) <> IsTuple(B)) then
    raise EUnsupported.Create('incompatible tuple bound');
  if not IsTuple(A) then Exit(CompareInteger(Numeric(A),Numeric(B)));
  for I := 0 to A.Count-1 do begin
    if I >= B.Count then Exit(1);
    Result := TupleOrder(A.Items[I],B.Items[I],Depth+1);
    if Result <> 0 then Exit;
  end;
  Result := A.Count - B.Count;
end;

function ReplayVerdict(P: TJSONObject; const Value: String): String;
begin
  Result := 'pass';
  if (P.Find('fail_at') <> nil) and (CompareInteger(Value, Digits(P.Elements['fail_at'])) >= 0)
     and ((P.Find('fail_through') = nil) or (CompareInteger(Value, Digits(P.Elements['fail_through'])) <= 0))
    then Result := 'fail';
end;

{$push}{$Q+}
procedure ListBounds(P: TJSONObject; out A,B: String; out Minimum,Maximum: Integer);
var I: Integer;
begin
  for I := 0 to P.Count-1 do
    case P.Names[I] of
      'kind','lo','hi','minimum','maximum','fail_at','fail_through','even_only','multiple_of','suppress_filter': ;
      else raise EUnsupported.Create('list modifier');
    end;
  Minimum := StrToInt(Digits(P.Elements['minimum']));
  Maximum := StrToInt(Digits(P.Elements['maximum']));
  if (IntToStr(Minimum) <> Digits(P.Elements['minimum']))
     or (IntToStr(Maximum) <> Digits(P.Elements['maximum'])) then
    raise EUnsupported.Create('list length');
  A := Digits(P.Elements['lo']);
  B := Digits(P.Elements['hi']);
end;

function ListEvent(P: TJSONObject; const Tape: TRecordedList; const A,B: String;
                   Minimum,Maximum: Integer; const Phase: String; out Verdict: String): String;
var
  Values, Nodes, Constraints, Value, Sum, Probability: String;
  N, I: Integer;
  function Marker(Index: Integer): String;
  const Bool: array[Boolean] of String = ('false', 'true');
  begin
    Result := '{"type":"boolean","value":' + Bool[Index < N]
      + ',"was_forced":' + Bool[(Index < Minimum) or (Index = Maximum)]
      + ',"constraints":{"p":' + Probability + '}}';
  end;
begin
  N := Length(Tape.Values);
  Probability := FloatToStrF(Tape.ContinueProbability, ffFixed, 18, 18);
  Constraints := ',"was_forced":false,"constraints":{"min_value":' + Tagged(A)
    + ',"max_value":' + Tagged(B) + ',"weights":null,"shrink_towards":0}}';
  Values := '';
  Nodes := '';
  Sum := '0';
  for I := 0 to N-1 do begin
    if I > 0 then begin
      Values := Values + ',';
      Nodes := Nodes + ',';
    end;
    if Minimum <> Maximum then Nodes := Nodes + Marker(I) + ',';
    if (CompareInteger(Tape.Values[I], '-9223372036854775808') < 0)
       or (CompareInteger(Tape.Values[I], '9223372036854775807') > 0) then
      raise EUnsupported.Create('list element outside Int64');
    { Add in decimal so a wide prefix may cancel before the filter. }
    Sum := MappedDecimal(Tape.Values[I], '1', Sum);
    Value := Tagged(Tape.Values[I]);
    Values := Values + Value;
    Nodes := Nodes + '{"type":"integer","value":' + Value + Constraints;
  end;
  if Minimum <> Maximum then begin
    if N > 0 then Nodes := Nodes + ',';
    Nodes := Nodes + Marker(N);
  end;
  if ((P.Find('multiple_of') <> nil) and not IsMultiple(Sum, Digits(P.Elements['multiple_of'])))
      or (P.Get('even_only',False) and Odd(Ord(Sum[Length(Sum)]))) then begin
    Verdict := 'reject';
  end else Verdict := ReplayVerdict(P, Sum);
  Result := '{"phase":"' + Phase + '","verdict":"' + Verdict
    + '","draws":[[' + Values + ']],"choice_nodes":[' + Nodes + ']}';
end;

function ReplayList(P: TJSONObject; const Blob: String; Observe: Boolean): String;
var
  Tape: TRecordedList;
  A, B, Verdict, Event: String;
  Minimum, Maximum: Integer;
begin
  ListBounds(P,A,B,Minimum,Maximum);
  Tape := ReplayIntegerList(Blob,A,B,Minimum,Maximum);
  Event := ListEvent(P,Tape,A,B,Minimum,Maximum,'final',Verdict);
  if (Verdict='reject') and not Observe then raise EUnsupported.Create('filtered list');
  Result := '{"blob":"' + Tape.Blob + '","event":' + Event + '}';
end;

function CountedEvent(P: TJSONObject; const Blob: String): String;
var
  Tape: TRecordedList;
  A, B, Limit, N, Divisor: Int64;
  Values, Nodes, X, Verdict, Metric: String;
  I: Integer;
  Sized: Boolean;
begin
  for I := 0 to P.Count-1 do
    case P.Names[I] of
      'kind','lo','hi','sized','fail_at','fail_through','multiple_of','even_only': ;
      else raise EUnsupported.Create('counted replay modifier');
    end;
  if P.Find('fail_at') = nil then raise EUnsupported.Create('missing counted predicate');
  A := StrToInt64(Digits(P.Elements['lo']));
  B := StrToInt64(Digits(P.Elements['hi']));
  Sized := P.Get('sized', False);
  Tape := ReplayCounted(Blob, A, B, Sized, Limit);
  N := Length(Tape.Values) - 1;
  Divisor := 1;
  if P.Find('multiple_of') <> nil then Divisor := StrToInt64(Digits(P.Elements['multiple_of']));
  if P.Strings['kind'] = 'counted-sum' then
    Metric := CountedTotal(Tape, Divisor)
  else begin
    if (Divisor <= 0) or (N mod Divisor <> 0) then raise EUnsupported.Create('rejected count');
    Metric := IntToStr(N);
  end;
  if P.Get('even_only', False) and Odd(Ord(Metric[Length(Metric)])) then
    raise EUnsupported.Create('rejected odd value');
  Verdict := ReplayVerdict(P, Metric);
  Values := '';
  Nodes := '';
  for I := 0 to N do begin
    if I > 0 then begin
      Values := Values + ',';
      Nodes := Nodes + ',';
      if Sized then A := 0;
      B := Limit;
    end;
    X := Tape.Values[I];
    Values := Values + X;
    Nodes := Nodes + '{"type":"integer","value":' + X
      + ',"was_forced":false,"constraints":{"min_value":' + IntToStr(A)
      + ',"max_value":' + IntToStr(B) + ',"weights":null,"shrink_towards":0}}';
  end;
  Result := '{"blob":"' + Tape.Blob + '","event":{"phase":"final","verdict":"' + Verdict
    + '","draws":[' + Values + '],"choice_nodes":[' + Nodes + ']}}';
end;

function TripleNode(const Lower, Upper, V: String): String;
begin
  Result := '{"type":"integer","value":' + Tagged(V)
    + ',"was_forced":false,"constraints":{"min_value":' + Tagged(Lower)
    + ',"max_value":' + Tagged(Upper) + ',"weights":null,"shrink_towards":0}}';
end;

function ReplayDependent(P: TJSONObject; const Blob, Lo, Hi: String; Observe: Boolean): String;
var
  Tape: TRecordedList;
  X, Y, Z, A, B, Verdict: String;
begin
  Tape := ReplayIntegers(Blob, Lo, Hi, 3);
  X := Tape.Values[0];
  Y := Tape.Values[1];
  Z := Tape.Values[2];
  if CompareInteger(X,Y) <= 0 then begin A := X; B := Y; end
  else begin A := Y; B := X; end;
  if (CompareInteger(Z,A) < 0) or (CompareInteger(Z,B) > 0) then
    raise ERecording.Create('outside dependent bounds');
  if ((P.Find('multiple_of') <> nil) and not IsMultiple(Z, Digits(P.Elements['multiple_of'])))
      or (P.Get('even_only',False) and Odd(Ord(Z[Length(Z)]))) then begin
    if not Observe then raise EUnsupported.Create('filtered choice');
    Verdict := 'reject';
  end else Verdict := ReplayVerdict(P,Z);
  Result := '{"blob":"' + Tape.Blob + '","event":{"phase":"final","verdict":"' + Verdict
    + '","draws":[' + Tagged(X) + ',' + Tagged(Y) + ',' + Tagged(Z)
    + '],"choice_nodes":[' + TripleNode(Lo,Hi,X) + ',' + TripleNode(Lo,Hi,Y) + ',' + TripleNode(A,B,Z) + ']}}';
end;

function Replay(P: TJSONObject; const Blob: String; Observe: Boolean): String;
var
  Choice: TRecordedInteger;
  A, B, Value, Verdict: String;
  I: Integer;
begin
  for I := 0 to P.Count-1 do
    case P.Names[I] of
      'kind','lo','hi','fail_at','fail_through','multiple_of','even_only','suppress_filter': ;
      'offset','scale': if P.Strings['kind'] <> 'affine' then raise EUnsupported.Create('mapping');
      else raise EUnsupported.Create('replay modifier');
    end;
  A := Digits(P.Elements['lo']);
  B := Digits(P.Elements['hi']);
  if P.Find('fail_at') = nil then raise EUnsupported.Create('missing replay predicate');
  if P.Strings['kind'] = 'dependent' then Exit(ReplayDependent(P,Blob,A,B,Observe));
  Choice := ReplayInteger(Blob, A, B);
  Value := Choice.Value;
  if P.Strings['kind'] = 'affine' then
    Value := MappedDecimal(Value, Digits(P.Elements['scale']), Digits(P.Elements['offset']))
  else if P.Strings['kind'] <> 'integer' then raise EUnsupported.Create('replay kind');
  if (P.Find('multiple_of') <> nil) and not IsMultiple(Value, Digits(P.Elements['multiple_of'])) then
    raise EUnsupported.Create('filtered choice');
  if P.Get('even_only', False) and Odd(Ord(Value[Length(Value)])) then
    raise EUnsupported.Create('odd choice');
  Verdict := ReplayVerdict(P, Value);
  Result := '{"blob":"' + Choice.Blob + '","event":{"phase":"final","verdict":"' + Verdict
    + '","draws":[' + Tagged(Value) + '],"choice_nodes":[{"type":"integer","value":'
    + Tagged(Choice.Value) + ',"was_forced":false,"constraints":{"min_value":'
    + Tagged(A) + ',"max_value":' + Tagged(B) + ',"weights":null,"shrink_towards":0}}]}}';
end;
{$pop}

function Run(Input: TJSONObject): String;
var
  P: TJSONObject;
  Kind, Status, Trace: String;
  R: TRunner;
  TC: TCase;
  Signed, EvenOnly, Suppressed: Boolean;
  Mask, Lo, Hi, V: QWord;
  Budget, Valid, Invalid: Integer;
  Modulus: Int64;
  History: array of TTriple;
  Current: TTriple;
  ParentLo, ParentHi: TWide;
  LastRejected: Boolean;
  Counts: TCountedSeries;
  Lists: TListSeries;
  ListLo, ListHi: String;
  MinSize, MaxSize: Integer;
  Share, Failed, UseTotal, Counted, Window: Boolean;
  Scale, Offset, Divisor: String;
  MinimumCount, Through: Integer;

  function Key(const S: String): QWord;
  begin
    if Signed then Exit(QWord(StrToInt64(S)) xor Mask);
    if S[1] = '-' then raise EUnsupported.Create('mixed range');
    Result := StrToQWord(S);
  end;

  function Draw(A,B: QWord): QWord;
  begin
    if Signed then Exit(QWord(TC.DrawInteger(Int64(A xor Mask),Int64(B xor Mask))) xor Mask);
    Result := TC.DrawUnsigned(A,B);
  end;

  function Image(X: QWord): String;
  begin
    X := X xor Mask;
    if Signed then Result := IntToStr(Int64(X)) else Result := UIntToStr(X);
    if (Signed and (Int64(X) = Low(Int64))) or (not Signed and (X > High(Int64))) then
      Result := '["integer","' + Result + '"]';
  end;

  function Node(A,B,X: QWord): String;
  begin
    Result := '{"type":"integer","constraints":{"min_value":' + Image(A)
      + ',"max_value":' + Image(B) + ',"shrink_towards":0,"weights":null},'
      + '"was_forced":false,"value":' + Image(X) + '}';
  end;

  function Projected(X: QWord): String;
  begin
    if Signed then Result := IntToStr(Int64(X xor Mask))
    else Result := UIntToStr(X);
    if Kind = 'affine' then Result := MappedDecimal(Result, Scale, Offset);
  end;

  function Evaluate(X: QWord): TScalarVerdict;
  var Value: String;
  begin
    Value := Projected(X);
    if (EvenOnly and Odd(Ord(Value[Length(Value)]))) or not IsMultiple(Value, Divisor) then Exit(svReject);
    if ReplayVerdict(P, Value) = 'fail' then Exit(svFail);
    Result := svPass;
  end;

  procedure FinishScalar(Initial: QWord);
  const Names: array[TScalarVerdict] of String = ('pass','reject','fail');
        Bool: array[Boolean] of String = ('false','true');
  var Trials: TScalarTrials;
      Tape: TCallbackTape;
      Final, X: QWord;
      J: Integer;
      Value: String;
  begin
    Value := Tagged(Projected(Initial));
    for J := 1 to 5 do
      Trace := Trace + ',{"phase":"unreported","draws":['+Value+'],"choice_nodes":null,"verdict":"fail"}';
    Final := ReduceScalar(Lo, Hi, Mask, Initial, @Evaluate, Trials);
    for J := 0 to High(Trials) do begin
      X := Trials[J].Key;
      Trace := Trace + ',{"phase":"shrink","draws":['+Tagged(Projected(X))+'],"choice_nodes":['
        + Node(Lo,Hi,X)+'],"verdict":"'+Names[Trials[J].Verdict]+'","accepted":'+Bool[Trials[J].Accepted]+'}';
    end;
    Value := Tagged(Projected(Final));
    Trace := Trace + ',{"phase":"final","draws":['+Value+'],"choice_nodes":['+Node(Lo,Hi,Final)+'],"verdict":"fail"}';
    SetLength(Tape, 1);
    if Signed then Tape[0].Value := Wide(Int64(Final xor Mask))
    else Tape[0].Value := UnsignedWide(Final);
    Status := '{"status":"fail","draws":['+Value+'],"blob":"'+EncodeCallback(Tape)+'"}';
  end;

  procedure Emit(const Draws, Nodes: String; Rejected: Boolean);
  var
    Verdict: String;
  begin
    if Rejected then begin
      Inc(Invalid);
      Verdict := 'reject';
    end else if Failed then Verdict := 'fail'
    else begin
      Inc(Valid);
      Verdict := 'pass';
    end;
    if Trace <> '' then Trace := Trace + ',';
    Trace := Trace + '{"draws":[' + Draws + '],"choice_nodes":[' + Nodes
      + '],"phase":"generate","verdict":"' + Verdict + '"}';
  end;

  procedure EmitList;
  var
    Row: TListRow;
    Tape: TRecordedList;
    Event, Verdict: String;
    Copied: Boolean;
    J: Integer;
  begin
    Row := Lists.Next(Valid,not LastRejected,Copied);
    SetLength(Tape.Values,Length(Row));
    for J := 0 to High(Row) do Tape.Values[J] := IntToStr(Row[J]);
    Tape.ContinueProbability := Lists.ContinueProbability;
    Event := ListEvent(P,Tape,ListLo,ListHi,MinSize,MaxSize,'generate',Verdict);
    LastRejected := Verdict='reject';
    if LastRejected then Inc(Invalid) else Inc(Valid);
    if Trace <> '' then Trace := Trace + ',';
    Trace := Trace + Event;
  end;

  procedure CountedFields(const Row: TReadings; out Draws, Nodes: String);
  var I, Limit: Integer;
  begin
    Draws := IntToStr(Row[0]);
    Nodes := Node(0, Hi, Row[0]);
    Limit := Hi;
    if Share and (Row[0] > 0) then Limit := Limit div Row[0];
    for I := 1 to High(Row) do begin
      Draws := Draws + ',' + IntToStr(Row[I]);
      Nodes := Nodes + ',' + Node(0, Limit, Row[I]);
    end;
  end;

  procedure EmitCounted;
  const Bool: array[Boolean] of String = ('false','true');
  var
    Values, Row: TReadings;
    Accepted: Boolean;
    I: Integer;
    Draws, Nodes, Flag: String;
    Steps: TCountedHistory;
  begin
    Counts.Next(Values, Accepted);
    SetLength(Row, Length(Values) + 1);
    Row[0] := Length(Values);
    for I := 0 to High(Values) do Row[I+1] := Values[I];
    CountedFields(Row, Draws, Nodes);
    Failed := Accepted and (Counts.LastValue >= MinimumCount) and (Counts.LastValue <= Through);
    if not Failed then begin
      Emit(Draws, Nodes, not Accepted);
      Exit;
    end;
    if Trace <> '' then Trace := Trace + ',';
    Trace := Trace + '{"draws":[' + Draws + '],"choice_nodes":[' + Nodes
      + '],"phase":"generate","verdict":"fail"}';
    if UseTotal and not P.Booleans['shrink'] then Steps := Counts.ConfirmTotal(MinimumCount, Through)
    else Steps := Counts.ReduceWindow(MinimumCount, Through);
    for I := 0 to High(Steps) do begin
      CountedFields(Steps[I].Draws, Draws, Nodes);
      if Steps[I].Phase = 'unreported' then Nodes := 'null'
      else Nodes := '[' + Nodes + ']';
      Flag := '';
      if Steps[I].Phase = 'shrink' then Flag := ',"accepted":' + Bool[Steps[I].Accepted];
      Trace := Trace + ',{"phase":"' + Steps[I].Phase + '","draws":[' + Draws +
        '],"choice_nodes":' + Nodes + ',"verdict":"' + Steps[I].Verdict + '"' + Flag + '}';
    end;
    Status := '{"status":"fail","draws":[' + Draws + '],"blob":"'
      + RecordSmallIntegers(Steps[High(Steps)].Draws) + '"}';
  end;

  procedure Scalar;
  var
    A,B,X: TWide;
    Prefix,Value: String;
    function Encoded(N: TWide): String;
    begin
      Result := N.Decimal;
      if not (Wide(Low(Int64)) < N) or (Wide(High(Int64)) < N) then
        Result := '["integer","'+Result+'"]';
    end;
  begin
    A := TWide.Parse(Digits(P.Elements['lo']));
    B := TWide.Parse(Digits(P.Elements['hi']));
    Prefix := '{"type":"integer","constraints":{"min_value":' + Encoded(A) +
      ',"max_value":' + Encoded(B) + ',"shrink_towards":0,"weights":null},' +
      '"was_forced":false,"value":';
    while Valid < Budget do begin
      TC := R.NextCase;
      X := TC.DrawWide(A,B);
      Value := Encoded(X);
      Emit(Value,Prefix+Value+'}',False);
    end;
  end;

  function EmitTriple(T: TTriple; Proposal: Boolean): TTriple;
  var
    A,B: TWide;
    X,Y,Z,L,H: String;
    I: Integer;
  begin
    Result := T;
    if T[0] < T[1] then begin A := T[0]; B := T[1]; end
    else begin A := T[1]; B := T[0]; end;
    if Proposal then begin
      for I := 0 to Valid+Invalid-1 do
        if CompareMem(@History[I], @T, SizeOf(T)) then Exit;
      TC := R.NextCase;
      { Copying one parent onto the other forces a singleton. A copy
        involving the child always writes a value inside its new range. }
      if A = B then T[2] := A;
    end else T[2] := TC.DrawWide(A,B);
    { Cache all executed triples, including rejected proposals. }
    if Valid+Invalid = Length(History) then SetLength(History,2*Length(History));
    History[Valid+Invalid] := T;
    X := T[0].Decimal;
    Y := T[1].Decimal;
    Z := T[2].Decimal;
    L := ParentLo.Decimal;
    H := ParentHi.Decimal;
    LastRejected := (EvenOnly and Odd(Ord(Z[Length(Z)]))) or not IsMultiple(Z,Divisor);
    Emit(Tagged(X)+','+Tagged(Y)+','+Tagged(Z), TripleNode(L,H,X)+','+
         TripleNode(L,H,Y)+','+TripleNode(A.Decimal,B.Decimal,Z), LastRejected);
    Result := T;
  end;

  procedure Mutate;
  var
    T: TTriple;
    I,J,K: Integer;
  begin
    { Two eligible groups share the same three integer spans. }
    R.IndexOf(2);
    I := R.IndexOf(3);
    J := R.IndexOf(2);
    if J >= I then Inc(J);
    if I > J then begin K := I; I := J; J := K; end;
    T := Current;
    if (J = 2) and not (((T[0] = ParentLo) and (T[1] = ParentHi)) or
                        ((T[0] = ParentHi) and (T[1] = ParentLo))) then Exit;
    if R.CopyLeft then T[J] := T[I] else T[I] := T[J];
    EmitTriple(T, True);
  end;

  function ProductHistory(Replaying: Boolean): String;
  var
    Layout: String;
    Sites: array of TWideSite;
    Maps: array of record
      Lower, Upper, Scale, Offset: String;
    end;
    Constraints, Raw: array of String;
    Draws, Nodes, Consumed: String;
    procedure CompilePart(Part: TJSONObject; Depth: Integer);
    var
      Name, Forced, PText: String;
      Children: TJSONArray;
      I: Integer;
      Probability: Double;
    begin
      if Depth > 32 then raise EUnsupported.Create('tuple nesting');
      Name := Part.Strings['kind'];
      if Name = 'tuple' then begin
        Children := Part.Arrays['parts'];
        Layout := Layout + '[';
        for I := 0 to Children.Count-1 do begin
          if I > 0 then Layout := Layout + ',';
          CompilePart(Children.Objects[I],Depth+1);
        end;
        Layout := Layout + ']';
        Exit;
      end;
      I := Length(Sites);
      SetLength(Sites,I+1);
      SetLength(Constraints,I+1);
      SetLength(Maps,I+1);
      if (Name = 'integer') or (Name = 'affine') then begin
        if Name = 'affine' then begin
          Layout := Layout + '@';
          Maps[I].Scale := Digits(Part.Elements['scale']);
          Maps[I].Offset := Digits(Part.Elements['offset']);
        end else Layout := Layout + '#';
        Maps[I].Lower := Digits(Part.Elements['lo']);
        Maps[I].Upper := Digits(Part.Elements['hi']);
        Sites[I].Lo := TWide.Parse(Maps[I].Lower);
        Sites[I].Hi := TWide.Parse(Maps[I].Upper);
        Constraints[I] := '{"type":"integer","constraints":{"min_value":' +
          Tagged(Maps[I].Lower) + ',"max_value":' + Tagged(Maps[I].Upper) +
          ',"shrink_towards":0,"weights":null},"was_forced":false,"value":';
      end else if (Name = 'boolean') or (Name = 'weighted') then begin
        Probability := 0.5;
        if Name = 'weighted' then Probability := Part.Elements['p'].AsFloat;
        PText := FloatToStrF(Probability,ffGeneral,17,0);
        if (Probability = 0.0) or (Probability = 1.0) then begin
          Forced := 'true';
          PText := PText + '.0';
        end else Forced := 'false';
        Layout := Layout + '?';
        Sites[I].IsFlag := True;
        Sites[I].Probability := Probability;
        Constraints[I] := '{"type":"boolean","constraints":{"p":'+PText+
                          '},"was_forced":'+Forced+',"value":';
      end else raise EUnsupported.Create('tuple leaf');
    end;

    procedure Render;
    var
      ValueText: String;
      I, Slot: Integer;
    begin
      Draws := '';
      Nodes := '';
      Slot := 0;
      for I := 1 to Length(Layout) do begin
        if Layout[I] in ['?', '#', '@'] then begin
          if Layout[I] <> '?' then ValueText := Tagged(Raw[Slot])
          else if Raw[Slot] = '1' then ValueText := 'true' else ValueText := 'false';
          if Layout[I] = '@' then
            Draws := Draws + Tagged(MappedDecimal(Raw[Slot],Maps[Slot].Scale,Maps[Slot].Offset))
          else Draws := Draws + ValueText;
          if Slot > 0 then Nodes := Nodes + ',';
          Nodes := Nodes + Constraints[Slot] + ValueText + '}';
          Inc(Slot);
        end else Draws := Draws + Layout[I];
      end;
    end;

    procedure Project(const Values: TWideChoices);
    var I: Integer;
    begin
      for I := 0 to High(Values) do Raw[I] := Values[I].Decimal;
      Render;
      Emit(Draws,Nodes,False);
    end;

    function Visit(var CaseData: TCase): Boolean;
    var I: Integer;
        Value: TJSONData;
    begin
      for I := 0 to High(Sites) do
        if Sites[I].IsFlag then Raw[I] := IntToStr(Ord(CaseData.DrawBoolean(Sites[I].Probability)))
        else Raw[I] := CaseData.DrawWide(Sites[I].Lo,Sites[I].Hi).Decimal;
      Render;
      Value := GetJSON(Draws);
      try
        Result := (P.Find('fail_at') <> nil) and
          ((TupleOrder(Value,P.Elements['fail_at']) < 0) or
           ((P.Find('fail_through') <> nil) and (TupleOrder(Value,P.Elements['fail_through']) > 0)));
      finally
        Value.Free;
      end;
    end;
  var Verdict: String;
  begin
    Layout := '';
    CompilePart(P,0);
    SetLength(Raw,Length(Sites));
    if not Replaying then begin
      GenerateWideProduct(R,Layout,Sites,Budget,@Project);
      Exit('');
    end;
    if ReplayPrefix(Input.Strings['blob'],@Visit,Consumed) then Verdict := 'pass'
    else Verdict := 'fail';
    Result := '{"blob":"' + Consumed + '","event":{"phase":"final","verdict":"' + Verdict
      + '","draws":[' + Draws + '],"choice_nodes":[' + Nodes + ']}}';
  end;

var
  I: Integer;
  Rejected: Boolean;
  Upper: String;
begin
  P := Input.Objects['program'];
  Kind := P.Strings['kind'];
  if Input.Get('op','') = 'replay' then begin
    if (Kind = 'counted') or (Kind = 'counted-sum') then Exit(CountedEvent(P, Input.Strings['blob']));
    if Kind = 'tuple' then Exit(ProductHistory(True));
    if Kind = 'list' then Exit(ReplayList(P, Input.Strings['blob'], Input.Get('observe_rejection', False)));
    Exit(Replay(P, Input.Strings['blob'], Input.Get('observe_rejection', False)));
  end;
  Failed := False;
  UseTotal := Kind = 'counted-sum';
  Counted := (Kind = 'counted') or UseTotal;
  if UseTotal and ((P.Find('shrink') = nil) or (P.Elements['shrink'].JSONType <> jtBoolean)
    or (P.Find('fail_at') = nil)) then
    raise EUnsupported.Create('counted sum requires explicit generation mode');
  MinimumCount := 0;
  Through := -1;
  Window := ((Kind = 'integer') or (Kind = 'affine')) and (P.Find('fail_at') <> nil);
  if Window and ((P.Find('weights') <> nil) or (P.Find('shrink_towards') <> nil)) then
    raise EUnsupported.Create('scalar distribution');
  if not Window and (P.Find('fail_at') <> nil) then begin
    MinimumCount := StrToInt(Digits(P.Elements['fail_at']));
    if not Counted or (MinimumCount < 0) or ((MinimumCount > 10) and not UseTotal) then
      raise EUnsupported.Create('failure predicate');
    Through := P.Get('fail_through', High(Integer));
    if Through < MinimumCount then raise EUnsupported.Create('invalid upper threshold');
  end;
  if ((Kind <> 'integer') and (Kind <> 'boolean') and (Kind <> 'weighted') and (Kind <> 'tuple') and (Kind <> 'affine') and (Kind <> 'dependent') and (Kind <> 'list') and not Counted)
    then raise EUnsupported.Create('program');
  Budget := Input.Get('budget',10);
  if Budget <= 0 then raise EUnsupported.Create('budget');
  R.Init(StrToQWord(Digits(Input.Elements['seed'])),Budget);
  if Kind = 'dependent' then begin
    ParentLo := TWide.Parse(Digits(P.Elements['lo']));
    ParentHi := TWide.Parse(Digits(P.Elements['hi']));
    if ParentHi < ParentLo then raise EUnsupported.Create('interval');
  end else if Window or (Kind = 'affine') or ((Kind = 'integer') and
    (P.Get('even_only',False) or (P.Find('multiple_of') <> nil))) then begin
    Upper := Digits(P.Elements['hi']);
    Signed := (Upper[1] = '-') or (StrToQWord(Upper) <= High(Int64));
    if Signed then Mask := QWord(1) shl 63 else Mask := 0;
    Lo := Key(Digits(P.Elements['lo']));
    Hi := Key(Upper);
    if Lo > Hi then raise EUnsupported.Create('interval');
  end;
  if Kind = 'affine' then begin
    Scale := Digits(P.Elements['scale']);
    Offset := Digits(P.Elements['offset']);
  end;
  EvenOnly := P.Get('even_only',False);
  Suppressed := P.Get('suppress_filter',False);
  Modulus := 1;
  Divisor := '1';
  if P.Find('multiple_of') <> nil then Divisor := Digits(P.Elements['multiple_of']);
  if CompareInteger(Divisor, '0') <= 0 then raise EUnsupported.Create('divisor');
  if Counted then Modulus := StrToInt64(Divisor);
  Valid := 0;
  Invalid := 0;
  Trace := '';
  Status := '{"status":"pass"}';
  if Kind = 'list' then begin
    ListBounds(P,ListLo,ListHi,MinSize,MaxSize);
    Lists.Init(StrToQWord(Digits(Input.Elements['seed'])),Budget,MinSize,MaxSize,
               StrToInt64(ListLo),StrToInt64(ListHi));
    LastRejected := True;
  end;
  if Kind = 'dependent' then SetLength(History,Budget);
  if Counted then begin
    if Digits(P.Elements['lo']) <> '0' then raise EUnsupported.Create('count lower bound');
    Hi := StrToQWord(Digits(P.Elements['hi']));
    if (Hi > MaxGeneratedCount) or (Budget > 1000) then raise EUnsupported.Create('count settings');
    if UseTotal and (EvenOnly or Suppressed) then raise EUnsupported.Create('unsupported sum settings');
    if UseTotal and P.Booleans['shrink'] then begin
      if (MinimumCount > 1) or ((Budget = 1) and (Hi > 10)) or
        ((MinimumCount = 1) and ((Hi < 1) or (Hi > 10) or (Modulus <> 1))) then
        raise EUnsupported.Create('unsupported total reduction');
    end else if UseTotal and ((Hi < 1) or (Hi > 10) or (Budget > 24)) then
      raise EUnsupported.Create('counted total settings');
    Signed := False;
    Mask := 0;
    Share := P.Get('sized', False);
    if EvenOnly and Odd(Modulus) and (Modulus <= MaxGeneratedCount) then Modulus := Modulus * 2;
    { A window missing every admissible count needs no reducer. }
    if (MinimumCount > 0) and (Modulus <= Through) and (Modulus <= Int64(Hi))
       and (Hi > 10) then
      raise EUnsupported.Create('unsupported counted reduction');
    Counts.Init(StrToQWord(Digits(Input.Elements['seed'])),Budget,Hi,Share,Modulus,UseTotal);
  end;
  if (Kind = 'boolean') or (Kind = 'weighted') or (Kind = 'tuple') then
    ProductHistory(False)
  else if (Kind = 'integer') and not Window and not EvenOnly and (P.Find('multiple_of') = nil) then
    Scalar
  else while Valid < Budget do begin
    if not Counted and (Kind <> 'list') then TC := R.NextCase;
    if (Kind = 'integer') or (Kind = 'affine') then begin
      V := Draw(Lo,Hi);
      Rejected := False;
      case Evaluate(V) of
        svFail: Failed := True;
        svReject: Rejected := True;
      end;
      Emit(Tagged(Projected(V)), Node(Lo,Hi,V), Rejected);
      if Failed then FinishScalar(V);
    end else if Kind = 'dependent' then begin
      Current[0] := TC.DrawWide(ParentLo,ParentHi);
      Current[1] := TC.DrawWide(ParentLo,ParentHi);
      Current[2] := Wide(0);
      Current := EmitTriple(Current,False);
      if (Valid >= 10) and not LastRejected then
        for I := 1 to 5 do begin
          if (Valid >= Budget) or (Invalid > 458 + 100*Valid) then Break;
          Mutate;
        end;
    end else if Kind='list' then begin
      EmitList;
      if MaxSize = 0 then Break;
    end else if Counted then EmitCounted;
    if Failed then Break;
    if (Invalid >= 50) and (Valid < 10) and not Suppressed then begin
      Status := '{"status":"health_check","check":"filter_too_much"}';
      Break;
    end;
    if Invalid > 458 + 100*Valid then begin
      if Valid = 0 then Status := '{"status":"unsatisfiable"}';
      Break;
    end;
  end;
  Result := '{"trace":[' + Trace + '],"result":' + Status + '}';
end;

var
  Line: String;
  Data: TJSONData;
begin
  while not EOF do begin
    ReadLn(Line);
    try
      Data := GetJSON(Line);
      try
        WriteLn(Run(Data as TJSONObject));
      finally
        Data.Free;
      end;
    except
      on E: Exception do WriteLn('{"error":"unsupported Pascal program"}');
    end;
    Flush(Output);
  end;
end.
