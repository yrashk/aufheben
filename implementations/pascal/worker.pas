program Worker;
{$mode objfpc}{$H+}
uses SysUtils, fpjson, jsonparser, Hegel;

type
  TTriple = array[0..2] of QWord;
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

{ Only the projected value is nested. A single case supplies the flat
  choice tape in left-to-right order, including forced markers. }
procedure DrawFlags(var TC: TCase; Part: TJSONObject; var Draws, Nodes: String; Depth: Integer);
var
  Kind, Forced, Flag, PText: String;
  Children: TJSONArray;
  I: Integer;
  Probability: Double;
begin
  if Depth > 32 then raise EUnsupported.Create('tuple nesting');
  Kind := Part.Strings['kind'];
  if Kind = 'tuple' then begin
    Children := Part.Arrays['parts'];
    Draws := Draws + '[';
    for I := 0 to Children.Count-1 do begin
      if I > 0 then Draws := Draws + ',';
      DrawFlags(TC,Children.Objects[I],Draws,Nodes,Depth+1);
    end;
    Draws := Draws + ']';
  end else if (Kind = 'boolean') or (Kind = 'weighted') then begin
    Probability := 0.5;
    if Kind = 'weighted' then Probability := Part.Elements['p'].AsFloat;
    PText := FloatToStrF(Probability,ffGeneral,17,0);
    if (Probability = 0.0) or (Probability = 1.0) then begin
      Forced := 'true';
      PText := PText + '.0';
    end else Forced := 'false';
    if TC.DrawBoolean(Probability) then Flag := 'true' else Flag := 'false';
    Draws := Draws + Flag;
    if Nodes <> '' then Nodes := Nodes + ',';
    Nodes := Nodes + '{"type":"boolean","constraints":{"p":'+PText+
      '},"was_forced":'+Forced+',"value":'+Flag+'}';
  end else raise EUnsupported.Create('tuple leaf');
end;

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

  procedure Emit(const Draws, Nodes: String; Rejected: Boolean);
  var
    Verdict: String;
  begin
    if Rejected then begin
      Inc(Invalid);
      Verdict := 'reject';
    end else begin
      Inc(Valid);
      Verdict := 'pass';
    end;
    if Trace <> '' then Trace := Trace + ',';
    Trace := Trace + '{"draws":[' + Draws + '],"choice_nodes":[' + Nodes
      + '],"phase":"generate","verdict":"' + Verdict + '"}';
  end;

  function EmitTriple(T: TTriple; Proposal: Boolean): TTriple;
  var
    A, B: QWord;
    I: Integer;
  begin
    Result := T;
    if T[0] < T[1] then begin A := T[0]; B := T[1]; end
    else begin A := T[1]; B := T[0]; end;
    if Proposal then begin
      for I := 0 to Valid-1 do
        if CompareMem(@History[I], @T, SizeOf(T)) then Exit;
      TC := R.NextCase;
      if (T[2] < A) or (T[2] > B) then begin
        T[2] := Mask;
        if T[2] < A then T[2] := A;
        if T[2] > B then T[2] := B;
        if not Signed and (A <> B) then Inc(T[2]);
      end;
    end else T[2] := Draw(A,B);
    History[Valid] := T;
    Emit(Image(T[0])+','+Image(T[1])+','+Image(T[2]),
         Node(Lo,Hi,T[0])+','+Node(Lo,Hi,T[1])+','+Node(A,B,T[2]), False);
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
    if (J = 2) and not (((T[0] = Lo) and (T[1] = Hi)) or
                        ((T[0] = Hi) and (T[1] = Lo))) then Exit;
    if R.CopyLeft then T[J] := T[I] else T[I] := T[J];
    EmitTriple(T, True);
  end;

var
  I: Integer;
  Draws, Nodes: String;
  Rejected: Boolean;
  Upper: String;
begin
  P := Input.Objects['program'];
  Kind := P.Strings['kind'];
  if (Input.Get('op','') = 'replay') or (P.Find('fail_at') <> nil)
     or ((Kind <> 'integer') and (Kind <> 'boolean') and (Kind <> 'weighted') and (Kind <> 'tuple') and (Kind <> 'dependent'))
    then raise EUnsupported.Create('program');
  Budget := Input.Get('budget',10);
  if Budget <= 0 then raise EUnsupported.Create('budget');
  R.Init(StrToQWord(Digits(Input.Elements['seed'])),Budget);
  if (Kind = 'tuple') and (Budget > 10) then raise EUnsupported.Create('tuple mutation');
  if (Kind = 'integer') or (Kind = 'dependent') then begin
    Upper := Digits(P.Elements['hi']);
    Signed := (Upper[1] = '-') or (StrToQWord(Upper) <= High(Int64));
    if Signed then Mask := QWord(1) shl 63 else Mask := 0;
    Lo := Key(Digits(P.Elements['lo']));
    Hi := Key(Upper);
    if Lo > Hi then raise EUnsupported.Create('interval');
  end;
  EvenOnly := P.Get('even_only',False);
  Suppressed := P.Get('suppress_filter',False);
  Modulus := P.Get('multiple_of',Int64(1));
  Valid := 0;
  Invalid := 0;
  Trace := '';
  Status := '{"status":"pass"}';
  if Kind = 'dependent' then SetLength(History,Budget);
  while Valid < Budget do begin
    TC := R.NextCase;
    if (Kind = 'boolean') or (Kind = 'weighted') or (Kind = 'tuple') then begin
      Draws := '';
      Nodes := '';
      DrawFlags(TC,P,Draws,Nodes,0);
      Emit(Draws,Nodes,False);
      if Nodes = '' then Break;
    end else if Kind = 'dependent' then begin
      Current[0] := Draw(Lo,Hi);
      Current[1] := Draw(Lo,Hi);
      Current[2] := 0;
      Current := EmitTriple(Current,False);
      if Valid >= 10 then
        for I := 1 to 5 do begin
          if Valid >= Budget then Break;
          Mutate;
        end;
    end else begin
      V := Draw(Lo,Hi);
      Rejected := EvenOnly and Odd(V xor Mask);
      if Signed then Rejected := Rejected or (Int64(V xor Mask) mod Modulus <> 0)
      else Rejected := Rejected or (V mod QWord(Modulus) <> 0);
      Emit(Image(V),Node(Lo,Hi,V),Rejected);
      if (Invalid >= 50) and (Valid < 10) and not Suppressed then begin
        Status := '{"status":"health_check","check":"filter_too_much"}';
        Break;
      end;
      if Invalid > 458 + 100*Valid then begin
        if Valid = 0 then Status := '{"status":"unsatisfiable"}';
        Break;
      end;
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
