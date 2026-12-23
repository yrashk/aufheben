unit IntegerTapes;
{$mode objfpc}{$H+}
interface

uses SysUtils;

type
  ERecording = class(Exception);
  TRecordedInteger = record
    Value, Blob: String;
  end;

function ReplayInteger(const Blob, Lower, Upper: String): TRecordedInteger;
function CompareInteger(const A, B: String): Integer;

implementation

uses Classes, Base64, ZStream, ShortDeflate;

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

function ReplayInteger(const Blob, Lower, Upper: String): TRecordedInteger;
var
  Data, Bytes, Header: String;
  Posn, N: Integer;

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
  begin
    Require(Depth <= 100);
    Count := ReadCount;
    if Depth = 0 then Require(Count > 0);
    for I := 1 to Count do begin
      Tag := ReadByte;
      if (Depth = 0) and (I = 1) then Require(Tag = 0);
      case Tag of
        0: begin
          Width := ReadByte;
          Require(Width <= 10);
          if Width = 10 then Size := ReadCount else Size := 1 shl (Width mod 5);
          Start := Take(Size);
          if (Depth = 0) and (I = 1) then begin
            Require(Size <= MaxInteger);
            Bytes := Copy(Data, Start, Size);
            if (Size = 0) or (Width in [5..9]) then Bytes := Bytes + #0;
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
  Data := Unpack(Blob);
  Posn := 1;
  Choices(0);
  { Only the consumed choice survives. Remove redundant sign extension. }
  N := Length(Bytes);
  while (N > 1) and (((Bytes[N] = #0) and (Bytes[N-1] < #128)) or
                     ((Bytes[N] = #255) and (Bytes[N-1] >= #128))) do Dec(N);
  SetLength(Bytes, N);
  Result.Value := Decimal(Bytes);
  Require((CompareInteger(Lower, Result.Value) <= 0) and
          (CompareInteger(Result.Value, Upper) <= 0));
  Header := #1#0#0#0#0#10 + Chr(N and 255) + Chr(N shr 8) + #0#0;
  Result.Blob := EncodeStringBase64(Envelope(Header + Bytes));
end;
end.
