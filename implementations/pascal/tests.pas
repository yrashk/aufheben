program Tests;
{$mode objfpc}
{$modeswitch nestedprocvars}
uses Hegel, Products, WideInts, IntegerTapes, ScalarWindows, DecimalMaps;

procedure CheckListCopies;
const Base: Int64 = 4611686018427387904;
var
  Series: TListSeries;
  Row: TListRow;
  Accepted, Copied: Boolean;
  I, Valid, Calls: Integer;
  Bits: String;
begin
  Series.Init(0,15,4,4,Base,Base+1);
  for Valid := 0 to 14 do begin
    Row := Series.Next(Valid,Valid>0,Copied);
    Bits := '';
    for I := 0 to High(Row) do Bits := Bits + Chr(48 + Row[I] - Base);
    case Valid+1 of
      10: Assert((Bits='1100') and not Copied);
      11: Assert((Bits='1000') and Copied);
      12: Assert((Bits='1110') and Copied);
      13: Assert((Bits='1000') and not Copied);
    end;
    Row[0] := 0; { The caller does not own the proposal cache. }
  end;
  Series.Init(1,11,2,2,Base,Base+1);
  Valid := 0;
  Calls := 0;
  Accepted := False;
  repeat
    Row := Series.Next(Valid,Accepted,Copied);
    Inc(Calls);
    Assert(not Copied);
    Accepted := Row[0]=Row[1];
    if Accepted then Inc(Valid);
    if Calls=24 then Assert((Row[0]=Base+1) and (Row[1]=Base));
  until (Valid=11) or (Calls>25);
  Assert(Calls=25);
end;

procedure CheckDecimalMaps;
const
  D = '170141183460469231731687303715884105727';
  Triple = '510423550381407695195061911147652317181';
var
  X, M, B: Integer;
  Y: AnsiString;
begin
  for X := -11 to 11 do
    for M := -7 to 7 do
      for B := -12 to 12 do begin
        Y := MappedDecimal(Wide(X).Decimal, Wide(M).Decimal, Wide(B).Decimal);
        Assert(Y = Wide(X*M+B).Decimal);
        Assert(IsMultiple(Y, '7') = ((X*M+B) mod 7 = 0));
      end;
  Assert(MappedDecimal('-3', D, Triple) = '0');
  Assert(MappedDecimal('3', D, '-' + Triple) = '0');
  Assert(IsMultiple('-' + Triple, D));
  Assert(not IsMultiple(MappedDecimal('3', D, '2'), D));
  Assert(MappedDecimal('18446744073709551615', '-1', '1') = '-18446744073709551614');
end;

procedure CheckScalarWindow;
var
  Trials: TScalarTrials;
  Final: QWord;
  Tape: TCallbackTape;
  First: Int64;
  function Test(Key: QWord): TScalarVerdict;
  var Y: Int64;
  begin
    Y := (Int64(Key)-540)*5-13;
    if Y mod 6 <> 0 then Exit(svReject);
    if (Y >= First) and (Y <= -1228) then Exit(svFail);
    Result := svPass;
  end;
begin
  { Seed 31, budget five. The raw interval is -540 through -8. }
  First := -2713;
  Final := ReduceScalar(0,532,540,29,@Test,Trials);
  Assert(Length(Trials) = 20);
  Assert(Int64(Final)-540 = -259);
  SetLength(Tape,1);
  Tape[0].Value := Wide(Int64(Final)-540);
  Assert(EncodeCallback(Tape) = 'AAEAAAAACgIAAAD9/g==');
  Tape := DecodeCallback('AAEAAAAACgIAAAD9/g==');
  Final := Int64(Tape[0].Value.Lo)+540;
  Assert(Test(Final) = svFail);
  First := -1307;
  Assert(Test(Final) = svPass);
  Assert(ProjectInteger(Low(Int64),-1,0).Decimal = '9223372036854775808');
  Assert(ProjectInteger(Low(Int64),Low(Int64),1).Decimal = '85070591730234615865843651857942052865');
  Assert(Divisible(ProjectInteger(Low(Int64),3,0),3));
  Assert(not Divisible(ProjectInteger(Low(Int64),3,1),3));
end;

procedure CheckReplay;
const
  Upper = '1' + '00000000000000000000000000000000000000000000000000' +
                '00000000000000000000000000000000000000000000000000';
  Distant = 'AXic7dc5EQAgEATBvZQETfyffyvEIIGUqmkXbbrc9lKIKZfa+phLAAAAAADgFw+jtwNctQcW';
  Big = '1461501637330902918203684832716283019655932542977';
  procedure Invalid(const Blob, Lower, Upper: String);
  begin
    try
      ReplayInteger(Blob, Lower, Upper);
      Assert(False);
    except
      on ERecording do ;
    end;
  end;
begin
  { The 4,096-byte body repeats A..K at distance 4,050. }
  Assert(ReplayInteger(Distant, '0', StringOfChar('9',10000)).Blob = Distant);
  { Two 47-byte bodies. One ties and the other saves just one byte. }
  Assert(ReplayInteger('AXicY2QAAi5VBjgwrTsuELnotUntMf6Iha+Ma47yhS94aVR9hDds/gtDRgDhgg35',
    '0', Upper).Blob = 'AAEAAAAACiUAAAAAAAAAAAAANX7HEFmi6zR9xg9YoeozfMUOV6DpMnvEDVaf6DEB');
  Assert(ReplayInteger('AAEAAAAACiUAAAAAAAAAAAAAADV+xxBZous0fcYPWKHqM3zFDleg6TJ7xA1Wn+gB',
    '0', Upper).Blob = 'AXicY2QAAi5VBgQwrTsuELnotUntMf6Iha+Ma47yhS94aVR9hDds/gtGANOKDcg=');
  Assert(ReplayInteger('AXicY2QAAi5RIMHIgAkYAQNlACM=', Big, Big).Value = Big);
  Assert(ReplayInteger('AXicY2QAAi4mIFH/HwACZwGM', '-200', '200').Blob = 'AAEAAAAACgIAAAB//w==');
  Assert(ReplayInteger('AAEAAAAACgIAAACAAA==', '128', '128').Value = '128');
  Assert(ReplayInteger('AAEAAAAACgEAAACA', '-128', '-128').Value = '-128');
  Invalid('AAEAAAAACgIAAAB//w==', '-128', '128');
  Invalid('AAEAAAAACgIAAAB/', '-200', '200');
  Invalid('AAEAAAAACgIAAACAAA==', '0', '127');
end;

procedure CheckCounted;
const
  Distant = 'AXic7dm5DcAwEANBniE/UP8FW8AVIQWTcAKWsDWSzGtNRmYt7uZp3uY77ysAAAAAAAAAAABgI+d3tR9cwTEe';
  Pair = 'AXicY2EAAi5GIMEEoRghlCKEcgIABPcAlw==';
var
  Tape: TRecordedList;
  Limit: Int64;
  procedure Invalid(const Blob: String; Maximum: Int64);
  begin
    try
      ReplayCounted(Blob, 0, Maximum, True, Limit);
      Assert(False);
    except
      on ERecording do ;
    end;
  end;
begin
  Tape := ReplayCounted(Distant, 0, 8192, True, Limit);
  Assert((Limit = 8) and (Length(Tape.Values) = 1025) and (Tape.Blob = Distant));
  Tape := ReplayCounted(Pair, 0, 66, True, Limit);
  Assert((Limit = 33) and (Length(Tape.Values) = 3));
  Assert(CountedTotal(Tape,17) = '34');
  try
    CountedTotal(Tape,3);
    Assert(False);
  except
    on ERecording do ;
  end;
  Assert((Tape.Values[0] = '2') and (Tape.Values[1] = '1') and (Tape.Values[2] = '33'));
  Assert(Tape.Blob = 'AXicY2YAAi5GIMEEoRghlCIAAlUASQ==');
  Invalid(Tape.Blob, 65);
  Tape := ReplayCounted(Tape.Blob, 0, 65, False, Limit);
  Assert(Limit = 65);
  Tape.Values[1] := '9223372036854775807';
  Tape.Values[2] := Tape.Values[1];
  Assert(CountedTotal(Tape,High(Int64)) = '18446744073709551614');
  Tape := ReplayCounted('AXicY2IAAi5GBjjFDAABCAAc', 0, High(Int64), True, Limit);
  Assert(CountedTotal(Tape) = '0');
  Assert((Length(Tape.Values) = 1) and (Tape.Blob = 'AAEAAAAACgEAAAAA'));
  Invalid('AAIAAAAACgEAAAACAAoBAAAAAQ==', 66);
  Invalid('AAEAAAAACgQAAAD///9/', High(Int64));
end;

procedure CheckCountedSeries;
var
  Series: TCountedSeries;
  Steps: TCountedHistory;
  Values: TReadings;
  Accepted: Boolean;
  I, J, Valid: Integer;

  procedure Expect(const Expected: array of Byte);
  var K: Integer;
  begin
    Assert(Length(Values) = Length(Expected));
    for K := 0 to High(Expected) do Assert(Values[K] = Expected[K]);
  end;
begin
  Series.Init(275, 1, 10, False, 1, True);
  Series.Next(Values, Accepted);
  Steps := Series.ReduceWindow(1,13);
  Assert((Steps[8].Verdict = 'interrupted') and (Steps[9].Verdict = 'interrupted') and Steps[10].Accepted);
  Values := Steps[High(Steps)].Draws;
  Expect([1,1]);
  Series.Init(38, 1, 10, False, 1, True);
  Series.Next(Values, Accepted);
  Steps := Series.ReduceWindow(1,15);
  Assert(Steps[6].Accepted and (Steps[7].Verdict = 'pass'));
  Values := Steps[High(Steps)].Draws;
  Expect([1,1]);
  Series.Init(275, 1, 10, False, 13, True);
  Series.Next(Values, Accepted);
  Expect([7,3,3]);
  Assert(Accepted and (Series.LastValue = 13));
  Steps := Series.ConfirmTotal(13,13);
  Assert((Length(Steps) = 5) and (Steps[4].Phase = 'final'));
  for I := 0 to 4 do begin
    Assert(Steps[I].Verdict = 'fail');
    if I < 4 then Assert(Steps[I].Phase = 'unreported');
    Values := Steps[I].Draws;
    Expect([3,7,3,3]);
  end;
  Steps := Series.ReduceToEmpty(13);
  Assert(not Steps[5].Accepted);
  Values := Steps[5].Draws;
  Expect([0]);
  Values := Steps[High(Steps)].Draws;
  Expect([0]);
  Series.Init(275, 1, 10, True, 1, True);
  Series.Next(Values, Accepted);
  Assert(Accepted and (Series.LastValue <= 10));
  Series.Init(0, 16, 6, False);
  for I := 1 to 16 do begin
    Series.Next(Values, Accepted);
    Assert(Accepted);
    case I of
      10: Expect([2,5,6]);
      11: Expect([2,5,6,4,2,6]);
      12: Expect([2,5]);
      14: Expect([2,5,6,0,1,0]);
    end;
  end;
  Series.Init(0, 13, 6, True, 2);
  Valid := 0;
  for I := 1 to 18 do begin
    Series.Next(Values, Accepted);
    Assert(Accepted = not Odd(Length(Values)));
    for J := 0 to High(Values) do Assert(Values[J] <= 6 div Length(Values));
    if Accepted then Inc(Valid);
  end;
  Assert(Valid = 13);
  Expect([1,1,0,0,0,1]);

  { One random case hits 14. Replace repeated ones, then empty the sample. }
  Series.Init(0, 1, 17, True);
  Series.Next(Values, Accepted);
  Assert(Accepted and (Length(Values) = 14));
  Steps := Series.ReduceToEmpty(14);
  Assert(Length(Steps) = 68);
  for I := 0 to 4 do Assert(Steps[I].Phase = 'unreported');
  for I := 0 to High(Steps) do Assert(Steps[I].Accepted = (I in [13,14]));
  for I := 1 to 14 do Assert(Steps[13].Draws[I] = 0);
  Assert((Length(Steps[14].Draws) = 1) and (Steps[14].Draws[0] = 0));
  Assert((Steps[15].Draws[1] = 6) and (Steps[41].Draws[1] = 11));
  Assert((Steps[16].Verdict = 'interrupted') and (Length(Steps[16].Draws) = 17));
  Assert(Steps[67].Phase = 'final');
  Assert(RecordSmallIntegers(Steps[67].Draws) = 'AAEAAAAACgEAAAAA');
  Assert(RecordSmallIntegers([2,1,33,66]) = 'AXicY2EAAi5GIMEEoRghlCKEcgIABPcAlw==');

  Series.Init(0, 2, 16, False, 2);
  Series.Next(Values, Accepted);
  Steps := Series.ReduceToEmpty(0);
  Assert((Steps[5].Verdict = 'reject') and (Steps[6].Verdict = 'pass'));
  Assert(Steps[7].Verdict = 'interrupted');

  { Empty passes. Keep the first reading, then lower it to zero. }
  Series.Init(1, 12, 6, False);
  Series.Next(Values, Accepted);
  Assert(Length(Values) = 0);
  Series.Next(Values, Accepted);
  Expect([5,6,5]);
  Steps := Series.ReduceWindow(1,6);
  Assert(Length(Steps) = 54);
  Assert((Steps[5].Verdict = 'pass') and Steps[6].Accepted);
  Assert((Steps[6].Draws[0] = 1) and (Steps[6].Draws[1] = 5));
  Assert((Steps[7].Draws[1] = 0) and not Steps[7].Accepted);
  Assert(Steps[53].Phase = 'final');
  Assert(RecordSmallIntegers(Steps[53].Draws) = 'AAIAAAAACgEAAAABAAoBAAAAAA==');

  { A shared limit changes later constraints and triggers fresh partial probes. }
  Series.Init(0, 12, 4, True, 1);
  for I := 1 to 2 do Series.Next(Values, Accepted);
  Steps := Series.ReduceWindow(1,4);
  Assert(Length(Steps) = 104);
  Assert((Steps[11].Verdict = 'interrupted') and (Steps[11].Draws[0] = 2));
  Assert((Steps[11].Draws[1] = 1) and (Steps[12].Draws[1] = 2));

  { The same sample of three can instead require two readings. }
  Series.Init(1, 12, 6, False);
  for I := 1 to 2 do Series.Next(Values, Accepted);
  Steps := Series.ReduceWindow(2,6);
  Assert(Length(Steps) = 57);
  for I := 6 to 9 do Assert(Steps[I].Verdict = 'pass');
  Assert(Steps[10].Accepted and (Steps[10].Draws[1] = 5) and (Steps[10].Draws[2] = 6));
  Assert(Steps[13].Accepted and (Steps[13].Draws[1] = 0) and (Steps[13].Draws[2] = 0));

  { Filtering out odd counts makes two the first admissible failure. }
  Series.Init(0, 12, 6, True, 2);
  Series.Next(Values, Accepted);
  Series.Next(Values, Accepted);
  Assert(not Accepted and (Length(Values) = 5));
  Series.Next(Values, Accepted);
  Assert(Accepted);
  Expect([2,0]);
  Steps := Series.ReduceWindow(1,6);
  Assert(Length(Steps) = 288);
  for I := 0 to High(Steps) do Assert(not Steps[I].Accepted);
  for I := 6 to 9 do Assert(Steps[I].Verdict = 'reject');
  Assert((Steps[20].Verdict = 'interrupted') and (Steps[20].Draws[2] = 2));
  Assert(RecordSmallIntegers(Steps[287].Draws) = 'AXicY2YAAi5GIMEEoaA8BgACLAAn');

  { An exact length keeps the count fixed. Equal fives shrink together. }
  Series.Init(1, 32, 6, False);
  for I := 1 to 2 do Series.Next(Values, Accepted);
  Expect([5,6,5]);
  Steps := Series.ReduceWindow(3,3);
  Assert(Length(Steps) = 66);
  Assert(Steps[17].Accepted and (Steps[17].Draws[2] = 6));
  Assert((Steps[17].Draws[1] = 0) and (Steps[17].Draws[3] = 0));
  Assert(Steps[18].Accepted and (Steps[18].Draws[2] = 0));
  Assert((Steps[19].Verdict = 'interrupted') and (Length(Steps[19].Draws) = 2));
  Assert(RecordSmallIntegers(Steps[65].Draws) = 'AXicY2EAAi5GIMEMoRhQKQADtAA0');

  { Admissible counts are multiples of three. Six can shrink to three. }
  Series.Init(0, 32, 6, False, 3);
  for I := 1 to 6 do Series.Next(Values, Accepted);
  Assert(Accepted and (Length(Values) = 6));
  Steps := Series.ReduceWindow(2,6);
  Assert((Length(Steps) = 67) and Steps[14].Accepted);
  Values := Steps[14].Draws;
  Expect([3,2,5,4]);
  Values := Steps[66].Draws;
  Expect([3,0,0,0]);

  Series.Init(0, 32, 10, True, 5);
  for I := 1 to 15 do Series.Next(Values, Accepted);
  Assert(Accepted and (Length(Values) = 10));
  Steps := Series.ReduceWindow(10,10);
  Assert((Length(Steps) = 82) and Steps[49].Accepted);
  Values := Steps[50].Draws;
  Expect([9,0,0,0]);
  Assert(RecordSmallIntegers(Steps[81].Draws) = 'AXicpcUxEQAADMJAuhb/foFDAhnyhPvLCkYEGegAjw==');
end;

procedure CheckListReplay;
const
  { Reduced from seed 713414. Two header symbols would need eight bits. }
  Bounded =
    'AXicNc4/CoJwFMBxbQnsANEQDY0tXSGi2a2lucGpI9QFwhsoTjo4eAVRjyAeQByd' +
    'VBTUH/7g+/MN78OD9++kyTB0mWLN2EjqAYs9hjoOH9p+lHmHzx7FFz3Vblfo7xhT' +
    'W4MrOhamLf4FPg5YbtESjJeU7whfLprq2mXC9bvExGzG8Y7HM96aBcLiIkw=';
  Stops = 'AAUAAAABAAAKAQAAAPsBAAAKAQAAAAQBAA==';
  MissingFinal = 'AAQAAAAACgEAAAD/AAoBAAAA+wEBAAoBAAAABA==';
  Both = 'AAUAAAABAQAKAQAAAPsBAQAKAQAAAAQBAA==';
  Triple = 'AXicY2YAAi5GIMHOwMUEpBoYIPR/BgAJ1gGt';
  Pair = 'AAIAAAAACgEAAAAHAAoCAAAAgAA=';
  WithBoolean = 'AAMAAAAACgEAAAAHAAoCAAAAgAABAQ==';
var
  Prefix: TRecordedList;
  procedure Invalid(const Blob, Upper: String; Count: Integer);
  begin
    try
      ReplayIntegers(Blob, '0', Upper, Count);
      Assert(False);
    except
      on ERecording do ;
    end;
  end;
begin
  { Raising the minimum replaces an ordinary stop with a continuation. }
  Prefix := ReplayIntegerList(Stops, '-9', '9', 0, 3);
  Assert((Length(Prefix.Values) = 0) and (Prefix.Blob = 'AAEAAAABAA=='));
  Prefix := ReplayIntegerList(Stops, '-9', '9', 1, 3);
  Assert((Length(Prefix.Values) = 1) and (Prefix.Values[0] = '-5')
    and (Prefix.Blob = 'AAMAAAABAQAKAQAAAPsBAA=='));
  Prefix := ReplayIntegerList(Stops, '-9', '9', 2, 3);
  Assert((Length(Prefix.Values) = 2) and (Prefix.Values[1] = '4') and (Prefix.Blob = Both));
  { The first slot contains an integer. The last forced stop has no slot. }
  Assert(ReplayIntegerList(MissingFinal, '-9', '9', 1, 2).Blob = Both);
  try
    ReplayIntegerList(MissingFinal, '-9', '9', 1, 3);
    Assert(False);
  except
    on ERecording do ;
  end;
  Assert(ReplayIntegers(Bounded, '-32768', '32767', 31).Blob = Bounded);
  Prefix := ReplayIntegers(Triple, '0', '128', 2);
  Assert((Length(Prefix.Values) = 2) and (Prefix.Values[0] = '7')
    and (Prefix.Values[1] = '128') and (Prefix.Blob = Pair));
  Assert(ReplayIntegers('AAMAAAAACgEAAAAHAAoCAAAAgAAACgIAAAD/AA==', '0', '255', 3).Blob = Triple);
  Assert(ReplayIntegers(Triple, '0', '1', 0).Blob = 'AAAAAAA=');
  Assert(ReplayIntegers(WithBoolean, '0', '255', 2).Blob = Pair);
  Invalid(WithBoolean, '255', 3);
  Invalid(Pair, '255', 3);
  Invalid(Triple, '127', 2);
  Invalid('AAMAAAAACgEAAAAHAAoCAAAAgAAACgIAAAD/', '255', 2);
end;

procedure CheckCopies;
const
  Expected: array[10..16] of String = ('0001','0001','0001','0001','0011','1001','1011');
var
  Runner: TRunner;
  Calls: Integer;
  procedure RecordFlags(const T: TFlags);
  var
    K: Integer;
  begin
    Inc(Calls);
    Assert(not T[1] and T[3]);
    if Calls >= 10 then
      for K := 0 to High(T) do Assert(T[K] = (Expected[Calls][K+1] = '1'));
  end;
begin
  Calls := 0;
  Runner.Init(0,16);
  Generate(Runner,'[[?,?],[?,?]]',[0.5,0.0,0.5,1.0],16,@RecordFlags);
  Assert(Calls = 16);
end;

procedure CheckMixed;
const
  Expected: array[10..11,0..5] of Int64 = ((0,35,1,1,-67,0),(0,35,1,0,-66,1));
var
  Runner: TRunner;
  Fields: array[0..5] of TSite;
  I,Calls: Integer;
  procedure RecordMixed(const T: TChoices);
  var
    K: Integer;
  begin
    Inc(Calls);
    Assert((T[1] >= 33) and (T[1] <= 36) and (T[4] >= -68) and (T[4] <= -65));
    if Calls >= 10 then
      for K := 0 to High(T) do Assert(T[K] = Expected[Calls,K]);
  end;
begin
  Calls := 0;
  for I := 0 to High(Fields) do begin
    Fields[I].IsFlag := I mod 3 <> 1;
    Fields[I].Probability := 0.5;
  end;
  Fields[1].Lo := 33;
  Fields[1].Hi := 36;
  Fields[4].Lo := -68;
  Fields[4].Hi := -65;
  Runner.Init(1467011,11);
  GenerateProduct(Runner,'[[?,[#,?]],[?,[#,?]]]',Fields,11,@RecordMixed);
  Assert(Calls = 11);
end;

procedure CheckMapped;
const
  Expected: array[10..12,0..3] of Int64 = ((7,3,-5,-8),(7,3,3,-8),(7,3,-5,-5));
var
  Runner: TRunner;
  Fields: array[0..3] of TSite;
  I,Calls: Integer;
  procedure RecordChoices(const T: TChoices);
  var
    K: Integer;
  begin
    Inc(Calls);
    if Calls >= 10 then
      for K := 0 to High(T) do Assert(T[K] = Expected[Calls,K]);
  end;
begin
  Calls := 0;
  for I := 0 to High(Fields) do begin
    Fields[I].IsFlag := False;
    Fields[I].Lo := -8;
    Fields[I].Hi := 8;
  end;
  Runner.Init(42,12);
  GenerateProduct(Runner,'[@,#,@,@]',Fields,12,@RecordChoices);
  Assert(Calls = 12);
end;

function OnlyFalse(var TC: TCase): Boolean;
begin
  Result := not TC.DrawBoolean;
end;

function Ordered(var TC: TCase): Boolean;
var
  A, B, C, Swap: Int64;
  U: QWord;
begin
  A := TC.DrawInteger(Low(Int64),High(Int64));
  B := TC.DrawInteger(Low(Int64),High(Int64));
  if A > B then begin Swap := A; A := B; B := Swap; end;
  C := TC.DrawInteger(A,B);
  U := TC.DrawUnsigned(High(QWord)-100,High(QWord));
  Result := (A <= C) and (C <= B) and (U >= High(QWord)-100);
end;

var
  LastWeight, Threshold: Int64;
  LastFlag: Boolean;
  LastWide: TWide;

function UnderLimit(var TC: TCase): Boolean;
begin
  LastWeight := TC.DrawInteger(0,10);
  Result := LastWeight < Threshold;
end;

function SignedLimit(var TC: TCase): Boolean;
begin
  LastWeight := TC.DrawInteger(-100,-1);
  Result := LastWeight > -17;
end;

function MixedCallback(var TC: TCase): Boolean;
var
  U: QWord;
begin
  LastFlag := TC.DrawBoolean;
  LastWeight := TC.DrawInteger(1,10);
  U := TC.DrawUnsigned(High(QWord),High(QWord));
  Assert(U = High(QWord));
  LastWide := TC.DrawWide(TWide.Parse('-170141183460469231731687303715884105728'),
                         TWide.Parse('-170141183460469231731687303715884105728'));
  Result := LastWeight < Threshold;
end;

function DependentCallback(var TC: TCase): Boolean;
var A,B: Int64;
begin
  A := TC.DrawInteger(0,10);
  B := TC.DrawInteger(0,A);
  Result := B < 3;
end;

function EmptyBasket(var TC: TCase): Boolean;
var N,I: Integer;
begin
  N := TC.DrawInteger(0,10);
  for I := 1 to N do TC.DrawInteger(0,10);
  Result := N = 0;
end;

function BasketUnderLimit(var TC: TCase): Boolean;
var N,I,Total: Integer;
begin
  N := TC.DrawInteger(0,10);
  Total := 0;
  for I := 1 to N do Inc(Total,TC.DrawInteger(0,10));
  Result := Total < Threshold;
end;

function BoundedBasket(var TC: TCase): Boolean;
var N,I: Integer;
begin
  N := TC.DrawInteger(0,10);
  for I := 1 to N do TC.DrawInteger(0,N);
  Result := N = 0;
end;

function FixedBasket(var TC: TCase): Boolean;
var N,I: Integer;
begin
  N := TC.DrawInteger(0,10);
  for I := 1 to N do TC.DrawInteger(N,N);
  Result := N = 0;
end;

function PositiveReading(var TC: TCase): Boolean;
var N: Integer;
begin
  N := TC.DrawInteger(0,10);
  TC.DrawInteger(1,N);
  Result := False;
end;

function Outside(var TC: TCase): Boolean;
begin
  Result := TC.DrawInteger(4,10) > 0;
end;

function NoChoices(var TC: TCase): Boolean;
begin
  Result := False;
end;

procedure CheckWideProduct;
var
  Runner: TRunner;
  Fields: array[0..2] of TWideSite;
  Origin: TWide;
  Calls: Integer;
  procedure Inspect(const Values: TWideChoices);
  var K: Integer;
  begin
    Inc(Calls);
    for K := 0 to High(Values) do
      Assert(not (Values[K] < Origin) and not (Fields[K].Hi < Values[K]));
    if Calls >= 10 then begin
      Assert(Values[0] = Origin + Wide(21));
      Assert(Values[1] = Origin + Wide(46));
      if Calls = 10 then Assert(Values[2] = Origin + Wide(231))
      else Assert(Values[2] = Values[1]);
    end;
  end;
var I: Integer;
begin
  Origin := TWide.Parse('18446744073709551616');
  for I := 0 to High(Fields) do begin
    Fields[I].IsFlag := False;
    Fields[I].Lo := Origin;
    Fields[I].Hi := Origin + Wide(255);
  end;
  Calls := 0;
  Runner.Init(42,11);
  GenerateWideProduct(Runner,'[#,#,#]',Fields,11,@Inspect);
  Assert(Calls=11);
end;

procedure CheckPrefix;
var
  Saved, Rewritten: AnsiString;
  function Forced(var TC: TCase): Boolean;
  var Old: Boolean;
  begin
    Old := TC.DrawBoolean(0);
    LastWeight := TC.DrawInteger(0,9);
    Result := not Old and (LastWeight=7) and TC.DrawBoolean(1);
  end;
  function Released(var TC: TCase): Boolean;
  begin
    Result := TC.DrawBoolean or (TC.DrawInteger(0,9) <> 7) or not TC.DrawBoolean;
  end;
begin
  Assert(ReplayPrefix(RecordSmallIntegers([5,7]),@Forced,Saved));
  Assert(not ReplayPrefix(Saved,@Released,Rewritten));
  Assert(Saved=Rewritten);
  Assert(ReplayPrefix(RecordSmallIntegers([5,7,0,1]),@Forced,Rewritten));
  Assert(Saved=Rewritten);
  try
    ReplayPrefix(RecordSmallIntegers([5]),@Forced,Rewritten);
    Assert(False);
  except
    on ECallbackReplay do ;
  end;
end;

procedure CheckCallbacks;
var
  F: TFailure;
  Saved: AnsiString;
  procedure Invalid(const Blob: AnsiString; Prop: TProperty);
  begin
    try
      Replay(Blob,Prop);
      Assert(False);
    except
      on ECallbackReplay do ;
    end;
  end;
begin
  Threshold := 2;
  Assert(not Check(275,1,@UnderLimit,F,False));
  Assert((F.CaseNumber=1) and (LastWeight=3) and (F.Blob=RecordSmallIntegers([3])));
  Saved := F.Blob;
  Assert(not Check(275,1,@UnderLimit,F));
  Assert((LastWeight=2) and (F.Blob=RecordSmallIntegers([2])));
  Assert(not Replay(F.Blob,@UnderLimit));
  Threshold := 3;
  Assert(Replay(F.Blob,@UnderLimit));
  Assert(not Replay(Saved,@UnderLimit));
  Invalid(Saved,@Outside);
  Invalid(Saved,@NoChoices);
  Invalid(Saved,@DependentCallback);
  Invalid(Saved,@OnlyFalse);
  Invalid('not a recording',@UnderLimit);
  Invalid('AAEAAAAACgIAAAAB',@UnderLimit);
  Assert(not Check(0,1,@SignedLimit,F));
  Assert((LastWeight=-17) and (ReplayInteger(F.Blob,'-100','-1').Value='-17'));
  Assert(not Replay(F.Blob,@SignedLimit));
  Threshold := 1;
  Assert(not Check(0,1,@MixedCallback,F));
  Assert((not LastFlag) and (LastWeight=1));
  Assert(LastWide.Decimal='-170141183460469231731687303715884105728');
  Assert(not Replay(F.Blob,@MixedCallback));
  Threshold := 2;
  Assert(Replay(F.Blob,@MixedCallback));
  Assert(not Check(42,128,@DependentCallback,F));
  Assert(not Replay(F.Blob,@DependentCallback));
  Assert(not Check(275,1,@EmptyBasket,F,False));
  Saved := F.Blob;
  Assert(Saved=RecordSmallIntegers([3,7,3,3]));
  Assert(not Check(275,1,@EmptyBasket,F));
  Assert(F.Blob=RecordSmallIntegers([1,0]));
  Assert(not Replay(F.Blob,@EmptyBasket));
  Threshold := 1;
  Assert(Replay(F.Blob,@BasketUnderLimit));
  Assert(not Replay(Saved,@BasketUnderLimit));
  Assert(not Check(275,1,@BasketUnderLimit,F));
  Assert(F.Blob=RecordSmallIntegers([1,1]));
  Invalid(RecordSmallIntegers([1,1,2]),@BasketUnderLimit);
  Threshold := 2;
  Assert(Replay(F.Blob,@BasketUnderLimit));
  Invalid(RecordSmallIntegers([1,1,2]),@BasketUnderLimit);
  Invalid(RecordSmallIntegers([2,1]),@BasketUnderLimit);
  Threshold := 0;
  Assert(not Check(275,1,@BasketUnderLimit,F));
  Assert(F.Blob=RecordSmallIntegers([0]));
  Invalid(RecordSmallIntegers([1,2]),@BoundedBasket);
  Assert(not Check(275,1,@BoundedBasket,F,False));
  { The first item blocks a count of one until reduced on a later step. }
  Assert(DecodeCallback(F.Blob)[1].Value.Decimal='2');
  Assert(not Check(275,1,@BoundedBasket,F));
  Assert(F.Blob=RecordSmallIntegers([1,0]));
  Assert(not Check(275,1,@FixedBasket,F));
  Assert(F.Blob=RecordSmallIntegers([3,3,3,3]));
  Invalid(RecordSmallIntegers([0,1]),@PositiveReading);
  Assert(not Check(275,1,@PositiveReading,F));
  Assert(F.Blob=RecordSmallIntegers([1,1]));
  Assert(not Check(0,4,@OnlyFalse,F));
  Assert(not Replay(F.Blob,@OnlyFalse));
  Assert(not Check(42,1,@NoChoices,F));
  Assert(not Replay(F.Blob,@NoChoices));
  Assert(Check(123,12,@Ordered,F));
  Assert((F.Blob='') and (F.CaseNumber=0));
end;

const
  Negative: array[1..12] of Int64 = (-1,-22,-63,-38,-36,-11,-66,-15,-39,-46,-8,-42);
var
  R: TRunner;
  TC, Other: TCase;
  P: Double;
  Bits: QWord;
  I: Integer;
begin
  CheckWideProduct;
  CheckPrefix;
  CheckCallbacks;
  CheckListCopies;
  CheckDecimalMaps;
  CheckScalarWindow;
  CheckReplay;
  CheckListReplay;
  CheckCounted;
  CheckCountedSeries;
  CheckCopies;
  CheckMixed;
  CheckMapped;
  { The second draw crosses the signed 64-bit boundary. }
  R.Init(42,4);
  for I := 1 to 2 do TC := R.NextCase;
  Assert(TC.DrawWide(TWide.Parse('-9223372036854775908'),
                     TWide.Parse('-9223372036854775708')).Decimal='-9223372036854775823');
  R.Init(42,4);
  for I := 1 to 2 do TC := R.NextCase;
  Assert(TC.DrawWide(TWide.Parse('1208907372870555465154560'),
                     TWide.Parse('1208925819614629174706175')).Decimal='1208911870970047850610688');
  { Near the minimum, equal CDF endpoints require a wide uniform draw. }
  R.Init(42,4);
  for I := 1 to 2 do TC := R.NextCase;
  Assert(TC.DrawWide(TWide.Parse('-170141183460469231731687303715884105728'),
                     TWide.Parse('-170141183460469222286954337976593678336')).Decimal=
                     '-170141183460469227707849181501738376579');
  R.Init(0,12);
  for I := 1 to 12 do begin
    TC := R.NextCase;
    Assert(TC.DrawInteger(-100,-1) = Negative[I]);
  end;
  { The two interior values are adjacent binary64 probabilities at the
    decision boundary for this seed. Neither endpoint consumes a word. }
  R.Init(1464091,1);
  TC := R.NextCase;
  Other := TC;
  P := 0.17378238329117288;
  Assert(not TC.DrawBoolean(0.0));
  Assert(TC.DrawBoolean(1.0));
  Assert(not TC.DrawBoolean(P));
  Move(P,Bits,SizeOf(Bits));
  Inc(Bits);
  Move(Bits,P,SizeOf(P));
  Assert(Other.DrawBoolean(P));
  Assert(TC.DrawInteger(-100,100) = Other.DrawInteger(-100,100));
  { The smallest positive probability still consumes a word. Seed 3
    distinguishes the first two random Boolean draws. }
  R.Init(3,1);
  TC := R.NextCase;
  Other := TC;
  Bits := 1;
  Move(Bits,P,SizeOf(P));
  Assert(not Other.DrawBoolean);
  Assert(not TC.DrawBoolean(P));
  Assert(TC.DrawBoolean(1.0));
  Assert(not TC.DrawBoolean(0.0));
  Assert(TC.DrawBoolean and Other.DrawBoolean);

  R.Init(0,1);
  TC := R.NextCase;
  Assert(TC.DrawInteger(1,1) = 1);
  Assert(TC.DrawInteger(-100,-1) = -22);

  { Single precision in the unit variate changes large quantiles. }
  R.Init(4354685572956187025,8);
  for I := 1 to 3 do TC := R.NextCase;
  Assert(TC.DrawInteger(-17179869184,17179869183) = 16401990759);
  { A unit in the last place is one or more at these magnitudes. }
  R.Init(16633418754874828672,3);
  for I := 1 to 3 do TC := R.NextCase;
  Assert(TC.DrawInteger(-144115188075855872,-2251799813685248) = -4742195031299787);
  R.Init(16633418754874828798,64);
  for I := 1 to 39 do TC := R.NextCase;
  Assert(TC.DrawInteger(-144115188075855872,-2251799813685248) = -3186543074237674);

  Assert(Check(123,512,@Ordered));
  Assert(not Check(0,4,@OnlyFalse));
  WriteLn('Pascal stream, tail regressions, range property and negative control passed');
end.
