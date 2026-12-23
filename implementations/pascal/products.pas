unit Products;
{$mode objfpc}{$H+}{$modeswitch nestedprocvars}
interface

uses Hegel;
type
  TSite = record
    IsFlag: Boolean;
    Probability: Double;
    Lo, Hi: Int64;
  end;
  TChoices = array of Int64;
  TProductVisit = procedure(const Values: TChoices) is nested;
  TFlags = array of Boolean;
  TVisit = procedure(const Values: TFlags) is nested;

{ '?' denotes a flag (0 or 1), '#' a bounded integer, '@' a mapped integer.
  Emit gets raw choices. Apply each map in the callback. }
procedure GenerateProduct(var R: TRunner; const Layout: String; const Spec: array of TSite;
                          Budget: Integer; Emit: TProductVisit);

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

function Compile(const Layout: String; const Fields: array of TSite): TGroups;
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
    if Layout[Cursor] in ['?', '#', '@'] then begin
      if (Slot >= Length(Fields)) or (Fields[Slot].IsFlag <> (Layout[Cursor] = '?')) then
        raise ERangeError.Create('tuple site');
      if Fields[Slot].IsFlag then begin
        Add('boolean',Slot,1);
        Add('raw.bool',Slot,1);
      end else begin
        if Layout[Cursor] = '@' then Add('affine',Slot,1);
        Add('integer',Slot,1);
        Add('raw.int',Slot,1);
      end;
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
        '?', '#', '@': Inc(Width);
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
  if (Cursor <> Length(Layout)+1) or (Slot <> Length(Fields)) then raise ERangeError.Create('size');
  for K := 0 to High(Labels) do
    if Length(Labels[K].Spans) > 1 then begin
      SetLength(Result,Length(Result)+1);
      Result[High(Result)] := Labels[K];
    end;
end;

procedure GenerateProduct(var R: TRunner; const Layout: String; const Spec: array of TSite;
                          Budget: Integer; Emit: TProductVisit);
var
  Groups: TGroups;
  Seen: array of TChoices;
  Source: TChoices;
  TC: TCase;
  N, K: Integer;

  procedure Visit(const Values: TChoices);
  begin
    Seen[N] := Copy(Values);
    Inc(N);
    Emit(Values);
  end;

  procedure Propose;
  var
    G, I, J, T, A, B, L: Integer;
    Trial: TChoices;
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
    if L = 0 then Exit;
    if Spec[A].IsFlag then begin
      if Spec[A].Probability <> Spec[B].Probability then Exit;
    end else if (Spec[A].Lo <> Spec[B].Lo) or (Spec[A].Hi <> Spec[B].Hi) then Exit;
    if not R.CopyLeft then begin T := A; A := B; B := T; end;
    Trial := Copy(Source);
    for T := 0 to L-1 do Trial[B+T] := Source[A+T];
    { Compare the raw proposal first. On executing it, copied slots
      must obey the destination constraints. }
    for T := 0 to N-1 do
      if CompareMem(@Trial[0],@Seen[T][0],Length(Trial)*SizeOf(Int64)) then Exit;
    TC := R.NextCase;
    for T := 0 to High(Spec) do
      with Spec[T] do
        if IsFlag then begin
          if (Probability = 0.0) or (Probability = 1.0) then
            Trial[T] := Ord(Probability = 1.0);
        end else if (Trial[T] < Lo) or (Trial[T] > Hi) then begin
          { First non-simple choice around the clamped shrink target. }
          Trial[T] := 0;
          if Trial[T] < Lo then Trial[T] := Lo;
          if Trial[T] > Hi then Trial[T] := Hi;
          if Trial[T] < Hi then Inc(Trial[T])
          else if Trial[T] > Lo then Dec(Trial[T]);
        end;
    Visit(Trial);
  end;

begin
  if Budget <= 0 then raise ERangeError.Create('invalid budget');
  Groups := Compile(Layout,Spec);
  SetLength(Source,Length(Spec));
  SetLength(Seen,Budget);
  N := 0;
  while N < Budget do begin
    TC := R.NextCase;
    for K := 0 to High(Spec) do
      if Spec[K].IsFlag then Source[K] := Ord(TC.DrawBoolean(Spec[K].Probability))
      else Source[K] := TC.DrawInteger(Spec[K].Lo,Spec[K].Hi);
    Visit(Source);
    if Length(Spec) = 0 then Break;
    if (N >= 10) and (Length(Groups) > 0) then
      for K := 1 to 5 do begin
        if N >= Budget then Break;
        Propose;
      end;
  end;
end;

procedure Generate(var R: TRunner; const Layout: String; const P: array of Double;
                   Budget: Integer; Emit: TVisit);
var
  Fields: array of TSite;
  K: Integer;
  procedure Project(const Values: TChoices);
  var
    Flags: TFlags;
    I: Integer;
  begin
    SetLength(Flags,Length(Values));
    for I := 0 to High(Values) do Flags[I] := Values[I] = 1;
    Emit(Flags);
  end;
begin
  SetLength(Fields,Length(P));
  for K := 0 to High(P) do begin
    Fields[K].IsFlag := True;
    Fields[K].Probability := P[K];
  end;
  GenerateProduct(R,Layout,Fields,Budget,@Project);
end;

end.
