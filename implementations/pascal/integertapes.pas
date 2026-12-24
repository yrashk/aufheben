unit IntegerTapes;
{$mode objfpc}{$H+}
interface

uses SysUtils, WideInts;

type
  ERecording = class(Exception);
  { The V1 tape stores type and value. The callback supplies bounds on
    each execution, including after an earlier dependent draw changes. }
  TCallbackChoice = record
    IsBoolean: Boolean;
    Value, Lower, Upper: TWide;
  end;
  TCallbackTape = array of TCallbackChoice;
  TRecordedInteger = record
    Value, Blob: String;
  end;

  TRecordedList = record
    Values: array of String;
    ContinueProbability: Double;
    Blob: String;
  end;

function EncodeCallback(const Tape: TCallbackTape): String;
function DecodeCallback(const Blob: String): TCallbackTape;
function CountedTotal(const Tape: TRecordedList; MultipleOf: Int64 = 1): String;
function RecordSmallIntegers(const Values: array of Byte): String;
function ReplayCounted(const Blob: String; Lower, Upper: Int64; Sized: Boolean;
                       out ElementLimit: Int64): TRecordedList;
function ReplayIntegerList(const Blob, Lower, Upper: String; Minimum, Maximum: Integer): TRecordedList;
function ReplayIntegers(const Blob, Lower, Upper: String; Needed: Integer): TRecordedList;
function ReplayInteger(const Blob, Lower, Upper: String): TRecordedInteger;
procedure CheckDecimal(const S: String);
function CompareInteger(const A, B: String): Integer;

implementation

uses Classes, Base64, ZStream, ShortDeflate, Math;

const
  MaxTape = 1024 * 1024;
  MaxInteger = 4096;

procedure Require(Condition: Boolean);
begin
  if not Condition then raise ERecording.Create('invalid integer recording or bounds');
end;

procedure CheckDecimal(const S: String);
var I, First: Integer;
begin
  Require(S <> '');
  First := 1 + Ord(S[1] = '-');
  Require(First <= Length(S));
  if S[First] = '0' then Require(S = '0');
  for I := First to Length(S) do Require(S[I] in ['0'..'9']);
end;

function CompareInteger(const A, B: String): Integer;
begin
  CheckDecimal(A);
  CheckDecimal(B);
  if (A[1] = '-') <> (B[1] = '-') then Exit(1 - 2 * Ord(A[1] = '-'));
  Result := Length(A) - Length(B);
  if Result = 0 then Result := CompareStr(A, B);
  if A[1] = '-' then Result := -Result;
end;

function Unpack(const Blob: String): String;
var
  Data: String;
  Source: TStringStream;
  Stream: TDecompressionStream;
  Count: Integer;
begin
  Require(Length(Blob) <= 2 * MaxTape);
  Data := DecodeStringBase64(Blob, True);
  Require(Length(Data) > 1);
  Require(Data[1] in [#0, #1]);
  if Data[1] = #0 then begin
    Require(Length(Data) <= MaxTape + 1);
    Exit(Copy(Data, 2, MaxTape));
  end;
  Source := TStringStream.Create(Copy(Data, 2, Length(Data)-1));
  try
    Stream := TDecompressionStream.Create(Source);
    try
      SetLength(Result, MaxTape + 1);
      Count := Stream.Read(Result[1], Length(Result));
      Require(Count <= MaxTape);
      SetLength(Result, Count);
    finally
      Stream.Free;
    end;
  finally
    Source.Free;
  end;
end;

{ Convert signed little-endian bytes to base 10^9. For negative inputs
  accumulate the complement starting at zero, then add one. }
function Decimal(const Bytes: String): String;
const Base = 1000000000;
var
  Parts: array of LongWord;
  N, I, J: Integer;
  Negative: Boolean;
  Carry: QWord;
begin
  Negative := Ord(Bytes[Length(Bytes)]) >= 128;
  SetLength(Parts, Length(Bytes) + 1);
  N := 1;
  for I := Length(Bytes) downto 1 do begin
    Carry := Ord(Bytes[I]);
    if Negative then Carry := 255 - Carry + Ord(I = 1);
    for J := 0 to N-1 do begin
      Carry := Carry + QWord(Parts[J]) * 256;
      Parts[J] := Carry mod Base;
      Carry := Carry div Base;
    end;
    if Carry > 0 then begin
      Parts[N] := Carry;
      Inc(N);
    end;
  end;
  Result := UIntToStr(Parts[N-1]);
  for I := N-2 downto 0 do Result := Result + Format('%.9d', [Parts[I]]);
  if Negative then Result := '-' + Result;
end;

{ A callback emits a flat sequence of Boolean and signed integers.
  Serialize the same V1 signed little-endian representation as the list codec. }
function EncodeCallback(const Tape: TCallbackTape): String;
var
  Body, Bytes: String;
  I, J, N, Used: Integer;
  Value: TWide;
begin
  Require(Length(Tape) <= (MaxTape - 4) div 2);
  SetLength(Body, Min(MaxTape, 4 + Length(Tape) * 22));
  for J := 0 to 3 do Body[J+1] := Chr((Length(Tape) shr (8*J)) and 255);
  Used := 4;
  SetLength(Bytes,16);
  for I := 0 to High(Tape) do begin
    Value := Tape[I].Value;
    if Tape[I].IsBoolean then begin
      Require(Used + 2 <= MaxTape);
      Body[Used+1] := #1;
      Body[Used+2] := Chr(Value.Lo);
      Inc(Used,2);
    end else begin
      for J := 0 to 7 do begin
        Bytes[J+1] := Chr((Value.Lo shr (8*J)) and 255);
        Bytes[J+9] := Chr((Value.Hi shr (8*J)) and 255);
      end;
      N := 16;
      while (N > 1) and (((Bytes[N] = #0) and (Bytes[N-1] < #128)) or
                         ((Bytes[N] = #255) and (Bytes[N-1] >= #128))) do Dec(N);
      Require(Used + 6 + N <= MaxTape);
      Body[Used+1] := #0;
      Body[Used+2] := #10;
      Body[Used+3] := Chr(N);
      FillChar(Body[Used+4],3,0);
      Move(Bytes[1], Body[Used+7], N);
      Inc(Used,6+N);
    end;
  end;
  SetLength(Body,Used);
  Result := EncodeStringBase64(Envelope(Body));
end;

function DecodeCallback(const Blob: String): TCallbackTape;
var
  Data, Bytes: String;
  Posn, I, Width, N, Tag: Integer;
  function ReadByte: Byte;
  begin
    Require(Posn <= Length(Data));
    Result := Ord(Data[Posn]);
    Inc(Posn);
  end;
  function Size: Integer;
  var J: Integer;
  begin
    Result := 0;
    for J := 0 to 3 do Result := Result or (Integer(ReadByte) shl (8*J));
    Require((Result >= 0) and (Result <= Length(Data) - Posn + 1));
  end;
begin
  Result := nil;
  Data := Unpack(Blob);
  Posn := 1;
  N := Size;
  Require(N <= (Length(Data)-4) div 2);
  SetLength(Result,N);
  for I := 0 to High(Result) do begin
    Tag := ReadByte;
    Require(Tag in [0,1]);
    Result[I].IsBoolean := Tag = 1;
    if Tag = 1 then begin
      N := ReadByte;
      Require(N <= 1);
      Result[I].Value := Wide(N);
    end else begin
      Width := ReadByte;
      Require(Width <= 10);
      if Width = 10 then N := Size else N := 1 shl (Width mod 5);
      Require((N <= 16) and (N <= Length(Data) - Posn + 1));
      Bytes := Copy(Data,Posn,N);
      Inc(Posn,N);
      if (N = 0) or (Width in [5..9]) then Bytes := Bytes + #0;
      Result[I].Value := TWide.Parse(Decimal(Bytes));
    end;
  end;
  Require(Posn = Length(Data)+1);
end;

function RecordSmallIntegers(const Values: array of Byte): String;
var
  Body: String;
  I: Integer;
begin
  Require(Length(Values) <= 255);
  Body := Chr(Length(Values)) + #0#0#0;
  for I := 0 to High(Values) do begin
    Require(Values[I] <= 127);
    Body := Body + #0#10#1#0#0#0 + Chr(Values[I]);
  end;
  Result := EncodeStringBase64(Envelope(Body));
end;

function ReplayCounted(const Blob: String; Lower, Upper: Int64; Sized: Boolean;
                       out ElementLimit: Int64): TRecordedList;
var
  Count, I: Int64;
  First: TRecordedInteger;
begin
  Require((Lower >= 0) and (Lower <= Upper));
  First := ReplayInteger(Blob, IntToStr(Lower), IntToStr(Upper));
  Count := StrToInt64(First.Value);
  { Reserve one of the fixed reader's slots for the count itself. }
  Require(Count <= 1024);
  ElementLimit := Upper;
  if Sized then begin
    Lower := 0;
    if Count > 0 then ElementLimit := Upper div Count;
  end;
  Result := ReplayIntegers(Blob, '0', IntToStr(Upper), Count + 1);
  for I := 1 to Count do
    Require((CompareInteger(Result.Values[I], IntToStr(Lower)) >= 0) and
            (CompareInteger(Result.Values[I], IntToStr(ElementLimit)) <= 0));
end;

{ The decoder retains exactly the count followed by its readings.
  Accumulate in 128 bits, reducing the remainder after each reading.
  A remainder and one nonnegative Int64 always fit together in a QWord. }
function CountedTotal(const Tape: TRecordedList; MultipleOf: Int64): String;
var
  Total: TWide;
  X, Remainder: QWord;
  I: Integer;
begin
  Require((MultipleOf > 0) and (Length(Tape.Values) > 0));
  Require(Tape.Values[0] = IntToStr(High(Tape.Values)));
  Total := Wide(0);
  Remainder := 0;
  for I := 1 to High(Tape.Values) do begin
    X := StrToInt64(Tape.Values[I]);
    Total := Total + UnsignedWide(X);
    Remainder := (Remainder + X) mod QWord(MultipleOf);
  end;
  Require(Remainder = 0);
  Result := Total.Decimal;
end;

function ReplayIntegers(const Blob, Lower, Upper: String; Needed: Integer): TRecordedList;
begin
  Result := ReplayIntegerList(Blob, Lower, Upper, Needed, Needed);
end;

function ReplayIntegerList(const Blob, Lower, Upper: String; Minimum, Maximum: Integer): TRecordedList;
var
  Data, Body: String;
  Posn, Taken, CountOut: Integer;
  VariableSize, WantElement, Done: Boolean;
  Extra: Double;

  procedure Marker(More: Boolean);
  begin
    Body := Body + #1 + Chr(Ord(More));
    Inc(CountOut);
    WantElement := More;
    Done := not More;
  end;

  procedure Capture(Index, Start, Size: Integer; Width: Byte);
  var
    Bytes, Value: String;
    N: Integer;
  begin
    Require(Size <= MaxInteger);
    Bytes := Copy(Data, Start, Size);
    if (Size = 0) or (Width in [5..9]) then Bytes := Bytes + #0;
    { Strip only redundant sign bytes. The zero after 128 is significant. }
    N := Length(Bytes);
    while (N > 1) and (((Bytes[N] = #0) and (Bytes[N-1] < #128)) or
                       ((Bytes[N] = #255) and (Bytes[N-1] >= #128))) do Dec(N);
    SetLength(Bytes, N);
    Value := Decimal(Bytes);
    Require((CompareInteger(Lower, Value) <= 0) and (CompareInteger(Value, Upper) <= 0));
    Result.Values[Index] := Value;
    Body := Body + #0#10 + Chr(N and 255) + Chr(N shr 8) + #0#0 + Bytes;
  end;

  function Take(Size: Int64): Integer;
  begin
    Require(Size <= Length(Data) - Posn + 1);
    Result := Posn;
    Inc(Posn, Size);
  end;

  function ReadByte: Byte;
  begin
    Result := Ord(Data[Take(1)]);
  end;

  function ReadCount: Int64;
  var Start, I: Integer;
  begin
    Start := Take(4);
    Result := 0;
    for I := 3 downto 0 do Result := Result * 256 + Ord(Data[Start+I]);
  end;

  procedure Choices(Depth: Integer);
  var
    Count, I, Size: Int64;
    Tag, Width: Byte;
    Start: Integer;
    Element: Boolean;
  begin
    Require(Depth <= 100);
    Count := ReadCount;
    for I := 1 to Count do begin
      Tag := ReadByte;
      Element := (Depth = 0) and not Done and WantElement;
      if Element then Require(Tag = 0)
      else if (Depth = 0) and not Done then begin
        { A required continuation consumes any single top-level record.
          For an ordinary marker the record must contain a Boolean. }
        if Taken < Minimum then Marker(True)
        else begin
          Require((Tag = 1) and (Posn <= Length(Data)));
          Marker(Data[Posn] <> #0);
        end;
      end;
      case Tag of
        0: begin
          Width := ReadByte;
          Require(Width <= 10);
          if Width = 10 then Size := ReadCount else Size := 1 shl (Width mod 5);
          Start := Take(Size);
          if Element then begin
            Capture(Taken, Start, Size, Width);
            Inc(Taken);
            Inc(CountOut);
            WantElement := not VariableSize;
            Done := Taken = Maximum;
            { At the limit, synthesize a stop even if no record remains. }
            if Done and VariableSize then Marker(False);
          end;
        end;
        1: Take(1);
        2: Take(8);
        3: Take(ReadCount);
        4: Take(4 * ReadCount);
        5: Choices(Depth + 1);
        else Require(False);
      end;
    end;
  end;

begin
  Require((Minimum >= 0) and (Minimum <= Maximum) and (Maximum <= 1025));
  Require(CompareInteger(Lower, Upper) <= 0);
  Data := Unpack(Blob);
  SetLength(Result.Values, Maximum);
  VariableSize := Minimum <> Maximum;
  Result.ContinueProbability := 0;
  if VariableSize then begin
    Extra := Min(Double(Max(Minimum, 5)), (Maximum - Minimum) / 2);
    Extra := 1.0 / (2.0 + Extra);
    Result.ContinueProbability := 1.0 - Extra;
  end;
  Done := Maximum = 0;
  WantElement := not VariableSize;
  Taken := 0;
  CountOut := 0;
  Body := #0#0#0#0;
  Posn := 1;
  Choices(0);
  Require(Done);
  SetLength(Result.Values, Taken);
  Body[1] := Chr(CountOut and 255);
  Body[2] := Chr(CountOut shr 8);
  Result.Blob := EncodeStringBase64(Envelope(Body));
end;

function ReplayInteger(const Blob, Lower, Upper: String): TRecordedInteger;
var Tape: TRecordedList;
begin
  Tape := ReplayIntegers(Blob, Lower, Upper, 1);
  Result.Value := Tape.Values[0];
  Result.Blob := Tape.Blob;
end;
end.
