unit Products;
{$mode objfpc}{$H+}{$modeswitch nestedprocvars}
interface

uses Hegel;
type
  TFlags = array of Boolean;
  TVisit = procedure(const Values: TFlags) is nested;

{ Layout uses brackets for tuples, commas and '?' for Boolean leaves.
  Emit receives the leaves in left-to-right order. }
procedure Generate(var R: TRunner; const Layout: String; const P: array of Double;
                   Budget: Integer; Emit: TVisit);

implementation
uses SysUtils;
type
  TSpan = record
    Start, Width: Integer;
  end;
  TGroup = record
    Name: String;
    Spans: array of TSpan;
  end;
  TGroups = array of TGroup;

function Compile(const Layout: String; Size: Integer): TGroups;
var
  Labels: TGroups;
  Cursor, Slot, K: Integer;

  procedure Add(const Name: String; First, Count: Integer);
  var
    I,J: Integer;
  begin
    I := 0;
    while (I < Length(Labels)) and (Labels[I].Name <> Name) do Inc(I);
    if I = Length(Labels) then begin
      SetLength(Labels,I+1);
      Labels[I].Name := Name;
    end;
    J := Length(Labels[I].Spans);
    SetLength(Labels[I].Spans,J+1);
    Labels[I].Spans[J].Start := First;
    Labels[I].Spans[J].Width := Count;
  end;

  procedure ReadPart(Depth: Integer);
  var
    Width, Level, Last: Integer;
  begin
    if (Depth > 32) or (Cursor > Length(Layout)) then raise ERangeError.Create('product shape');
    if Layout[Cursor] = '?' then begin
      Add('boolean',Slot,1);
      Add('raw.bool',Slot,1);
      Inc(Slot);
      Inc(Cursor);
      Exit;
    end;
    if Layout[Cursor] <> '[' then raise ERangeError.Create('expected tuple');
    Level := 0;
    Width := 0;
    Last := Cursor;
    repeat
      if Last > Length(Layout) then raise ERangeError.Create('unclosed tuple');
      case Layout[Last] of
        '[': Inc(Level);
        ']': Dec(Level);
        '?': Inc(Width);
      end;
      Inc(Last);
    until Level = 0;
    { Parent labels are registered before their children. }
    Add(Copy(Layout,Cursor,Last-Cursor),Slot,Width);
    Inc(Cursor);
    while Cursor < Last-1 do begin
      ReadPart(Depth+1);
      if Cursor = Last-1 then Break;
      if Layout[Cursor] <> ',' then raise ERangeError.Create('separator');
      Inc(Cursor);
    end;
    Cursor := Last;
  end;

begin
  Result := nil;
  Labels := nil;
  Cursor := 1;
  Slot := 0;
  ReadPart(0);
  if (Cursor <> Length(Layout)+1) or (Slot <> Size) then raise ERangeError.Create('size');
  for K := 0 to High(Labels) do
    if Length(Labels[K].Spans) > 1 then begin
      SetLength(Result,Length(Result)+1);
      Result[High(Result)] := Labels[K];
    end;
end;

procedure Generate(var R: TRunner; const Layout: String; const P: array of Double;
                   Budget: Integer; Emit: TVisit);
var
  Groups: TGroups;
  Seen: array of TFlags;
  Source: TFlags;
  TC: TCase;
  N, K: Integer;

  procedure Visit(const Values: TFlags);
  begin
    Seen[N] := Copy(Values);
    Inc(N);
    Emit(Values);
  end;

  procedure Propose;
  var
    G, I, J, T, A, B, L: Integer;
    Trial: TFlags;
  begin
    G := R.IndexOf(Length(Groups));
    L := Length(Groups[G].Spans);
    I := R.IndexOf(L);
    J := R.IndexOf(L-1);
    if J >= I then Inc(J);
    if I > J then begin T := I; I := J; J := T; end;
    A := Groups[G].Spans[I].Start;
    B := Groups[G].Spans[J].Start;
    L := Groups[G].Spans[I].Width;
    if (L = 0) or (P[A] <> P[B]) then Exit;
    if not R.CopyLeft then begin T := A; A := B; B := T; end;
    Trial := Copy(Source);
    for T := 0 to L-1 do Trial[B+T] := Source[A+T];
    { Compare the raw proposal first. On executing it, forced slots inside
      a copied block must obey their destination probabilities. }
    for T := 0 to N-1 do
      if CompareMem(@Trial[0],@Seen[T][0],Length(Trial)*SizeOf(Boolean)) then Exit;
    TC := R.NextCase;
    for T := 0 to High(P) do
      if (P[T] = 0.0) or (P[T] = 1.0) then Trial[T] := P[T] = 1.0;
    Visit(Trial);
  end;

begin
  if Budget <= 0 then raise ERangeError.Create('invalid budget');
  Groups := Compile(Layout,Length(P));
  SetLength(Source,Length(P));
  SetLength(Seen,Budget);
  N := 0;
  while N < Budget do begin
    TC := R.NextCase;
    for K := 0 to High(P) do Source[K] := TC.DrawBoolean(P[K]);
    Visit(Source);
    if Length(P) = 0 then Break;
    if (N >= 10) and (Length(Groups) > 0) then
      for K := 1 to 5 do begin
        if N >= Budget then Break;
        Propose;
      end;
  end;
end;

end.
