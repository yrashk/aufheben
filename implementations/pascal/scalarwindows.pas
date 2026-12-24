unit ScalarWindows;
{$mode objfpc}{$H+}{$modeswitch nestedprocvars}
interface

type
  TScalarVerdict = (svPass, svReject, svFail);
  TScalarPredicate = function(Key: QWord): TScalarVerdict is nested;
  TScalarTrial = record
    Key: QWord;
    Verdict: TScalarVerdict;
    Accepted: Boolean;
  end;
  TScalarTrials = array of TScalarTrial;

{ Keys are monotonically ordered, with Zero denoting the key for zero.
  Carry distances as unsigned magnitudes, including the distance to Low(Int64). }
function ReduceScalar(Lo, Hi, Zero, Initial: QWord; Predicate: TScalarPredicate;
                      out Trials: TScalarTrials): QWord;

implementation

type
  TMode = (Reduce, Inspect, Probe);
  TSearch = (MaskBits, ShiftBits, ByTwo, ByOne);

function Width(X: QWord): Integer;
begin
  Result := 0;
  while X <> 0 do begin Inc(Result); X := X shr 1 end;
end;

{ Pass ordering and searches follow Aufheben's C scalar.inc. The cache
  stores raw keys so a later pass can adopt an inspected failure silently. }
function ReduceScalar(Lo, Hi, Zero, Initial: QWord; Predicate: TScalarPredicate;
                      out Trials: TScalarTrials): QWord;
var
  Anchor, Positive, Negative, Paired, Best: QWord;
  Reflected, Coarse: Boolean;
  Used, Adopted: Integer;

  function Distance(X: QWord): QWord;
  begin
    if X >= Anchor then Result := X-Anchor else Result := Anchor-X;
  end;

  function Candidate(D: QWord; Minus: Boolean; Mode: TMode): Boolean;
  var
    Key: QWord;
    I: Integer;
    Better, Fresh: Boolean;
  begin
    if D = 0 then Minus := False;
    if Minus then begin
      if D > Negative then Exit(False);
    end else if D > Positive then Exit(False);
    if Minus or Reflected then Key := Anchor-D else Key := Anchor+D;
    if Key = Best then Exit(True);
    if Key = Initial then Exit(False);
    if Adopted >= 500 then Exit(False);
    Better := (D < Distance(Best)) or ((D = Distance(Best)) and (Key > Best));
    if not Better and (Mode = Reduce) then Exit(False);
    I := 0;
    while (I < Used) and (Trials[I].Key <> Key) do Inc(I);
    Fresh := I = Used;
    if Fresh then begin
      if Used = Length(Trials) then SetLength(Trials, Used*2+32);
      Inc(Used);
      Trials[I].Key := Key;
      Trials[I].Verdict := Predicate(Key);
      Trials[I].Accepted := False;
    end;
    Result := Better and (Mode <> Inspect) and (Trials[I].Verdict = svFail);
    if Result then begin
      if Fresh then Trials[I].Accepted := not (Coarse and (D = 0));
      Best := Key;
      Inc(Adopted);
    end;
  end;

  function Lower(D: QWord): Boolean;
  begin
    Result := Candidate(D, False, Reduce);
    if not Result and (D <> 0) then Result := Candidate(D, True, Reduce);
  end;

  function Step(Kind: TSearch; Base, K: QWord): Boolean;
  var Bits: Integer;
  begin
    case Kind of
      MaskBits: begin
        Bits := Width(Base);
        if K >= QWord(Bits) then Exit(False);
        Exit(Lower(Base and ((QWord(1) shl (Bits-Integer(K)))-1)));
      end;
      ShiftBits: begin
        if K >= 64 then Exit(Lower(0));
        Exit(Lower(Base shr K));
      end;
      ByTwo: begin
        if K > Base div 2 then Exit(False);
        K := K*2;
      end;
      ByOne: if K > Base then Exit(False);
    end;
    Result := Lower(Base-K);
  end;

  procedure Search(Kind: TSearch);
  var Base, K, A, B: QWord;
  begin
    Base := Distance(Best);
    K := 1;
    while Step(Kind, Base, K) do begin
      if K < 5 then Inc(K)
      else if K > High(QWord) div 2 then begin
        if K = High(QWord) then Exit;
        K := High(QWord);
      end else K := K*2;
    end;
    if K <= 5 then Exit;
    A := K div 2;
    B := K;
    while B-A > 1 do begin
      K := A+(B-A) div 2;
      if Step(Kind, Base, K) then A := K else B := K;
    end;
  end;

  procedure Minimize;
  const Divisors: array[0..3] of Integer = (3,5,7,10);
  var X, Previous, N, Power: QWord;
      D, Base, Bits, Keep, Stride: Integer;
  begin
    Lower(0);
    Lower(1);
    Search(MaskBits);
    X := Distance(Best);
    if X > 255 then begin
      Lower(X shr (Width(X)-8));
      Lower(X and 255);
    end;
    while Best <> Anchor do begin
      Previous := Distance(Best);
      Search(ShiftBits);
      for D in Divisors do
        if Distance(Best) >= QWord(D) then Lower(Distance(Best) div QWord(D));
      N := Distance(Best);
      for D := 2 to 1000 do begin
        if QWord(D*D) > N then Break;
        if N mod QWord(D) <> 0 then Continue;
        if D > 7 then Lower(Distance(Best) div QWord(D));
        repeat N := N div QWord(D) until N mod QWord(D) <> 0;
      end;
      if N > 7 then Lower(Distance(Best) div N);
      Base := 10;
      while Base >= 2 do begin
        N := Distance(Best);
        Power := Base;
        while (Power < N) and (N mod Power = 0) do begin
          if (N div Power) mod QWord(Base) <> 0 then begin Lower(Power); Break end;
          Power := Power*QWord(Base);
        end;
        Dec(Base, 8);
      end;
      Search(ByTwo);
      Search(ByOne);
      if Distance(Best) = Previous then Break;
    end;
    X := Distance(Best);
    Bits := Width(X);
    Keep := 2;
    Stride := 1;
    while (Bits > 8) and (Keep < Bits) do begin
      if Candidate(X shr (Bits-Keep), (Best < Anchor) and not Reflected, Reduce) then Break;
      if (Keep >= 8) and (Keep and (Keep-1) = 0) then Stride := Keep div 2;
      Inc(Keep, Stride);
    end;
  end;

  procedure Neighbor(Key: QWord; Delta: Integer);
  var D, Index: QWord;
  begin
    D := Distance(Key);
    if D <= Paired then begin
      Index := 2*D;
      if Key > Anchor then Dec(Index);
    end else Index := D+Paired;
    if Delta < 0 then begin
      if Index < QWord(-Delta) then Exit;
      Dec(Index, -Delta);
    end else begin
      if Hi-Lo-Index < QWord(Delta) then Exit;
      Inc(Index, Delta);
    end;
    if Index <= 2*Paired then Candidate((Index+1) div 2, not Odd(Index), Probe)
    else Candidate(Index-Paired, Negative > Positive, Probe);
  end;

  procedure RunPass(Id: Integer);
  var Previous, A, B, Mid: QWord;
      D: Integer;
  begin
    case Id of
      0: Candidate(0, False, Reduce);
      1: if (Best < Anchor) and not Reflected then Candidate(Distance(Best), False, Reduce);
      2: repeat Previous := Best; Minimize until Previous = Best;
      3,4: begin
        repeat
          Previous := Best;
          A := 0;
          if Best > Anchor then B := Best-Anchor else B := 0;
          while B-A > 1 do begin
            Mid := A+(B-A) div 2;
            if Candidate(Mid, False, Reduce) then B := Mid else A := Mid;
          end;
        until Previous = Best;
        if (Id = 4) and (Best <> Anchor) then
          Candidate(Distance(Best)-1, (Best < Anchor) and not Reflected, Inspect);
      end;
      5: begin
        Neighbor(Best, 1);
        if Negative >= Positive then Candidate(Negative, True, Probe)
        else Candidate(Positive, False, Probe);
      end;
      6: begin
        Previous := Best;
        for D := 1 to 5 do begin Neighbor(Previous, D); Neighbor(Previous, -D) end;
      end;
    end;
  end;

var
  Order, Improved, Idle: array[0..6] of Integer;
  I, N, M: Integer;
  Old: QWord;
begin
  Reflected := Hi < Zero;
  Anchor := Zero;
  if Lo > Zero then Anchor := Lo else if Reflected then Anchor := Hi;
  Coarse := (Lo = Zero) and (Initial-Lo <= 10);
  Positive := Hi-Anchor;
  Negative := Anchor-Lo;
  if Reflected then begin Positive := Negative; Negative := 0 end;
  Paired := Positive;
  if Negative < Paired then Paired := Negative;
  Best := Initial;
  Adopted := 0;
  Used := 0;
  Trials := nil;
  for I := 0 to 6 do Order[I] := I;
  repeat
    N := 0;
    M := 0;
    for I := 0 to 6 do begin
      Old := Best;
      RunPass(Order[I]);
      if Best <> Old then begin Improved[N] := Order[I]; Inc(N) end
      else begin Idle[M] := Order[I]; Inc(M) end;
    end;
    for I := 0 to N-1 do Order[I] := Improved[I];
    for I := 0 to M-1 do Order[N+I] := Idle[I];
  until N = 0;
  SetLength(Trials, Used);
  Result := Best;
end;
end.
