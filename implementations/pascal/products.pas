unit Products;
{$mode objfpc}{$H+}{$modeswitch nestedprocvars}
interface

uses Hegel, WideInts;
type
  TSite = record
    IsFlag: Boolean;
    Probability: Double;
    Lo, Hi: Int64;
  end;
  TChoices = array of Int64;
  TProductVisit = procedure(const Values: TChoices) is nested;
  TWideSite = record
    IsFlag: Boolean;
    Probability: Double;
    Lo, Hi: TWide;
  end;
  TWideChoices = array of TWide;
  TWideProductVisit = procedure(const Values: TWideChoices) is nested;
  TFlags = array of Boolean;
  TVisit = procedure(const Values: TFlags) is nested;

{ '?' denotes a flag (0 or 1), '#' a bounded integer, '@' a mapped integer.
  Emit gets raw choices. Apply each map in the callback. }
procedure GenerateProduct(var R: TRunner; const Layout: String; const Spec: array of TSite;
                          Budget: Integer; Emit: TProductVisit);

procedure GenerateWideProduct(var R: TRunner; const Layout: String; const Spec: array of TWideSite;
                          Budget: Integer; Emit: TWideProductVisit);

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

function Compile(const Layout: String; const Fields: array of TWideSite): TGroups;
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

procedure GenerateWideProduct(var R: TRunner; const Layout: String; const Spec: array of TWideSite;
                          Budget: Integer; Emit: TWideProductVisit);
var
  Groups: TGroups;
  Seen: array of TWideChoices;
  Source: TWideChoices;
  TC: TCase;
  N, K: Integer;

  procedure Visit(const Values: TWideChoices);
  begin
    Seen[N] := Copy(Values);
    Inc(N);
    Emit(Values);
  end;

  procedure Propose;
  var
    G, I, J, T, A, B, L: Integer;
    Trial: TWideChoices;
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
    end else if (not (Spec[A].Lo = Spec[B].Lo)) or (not (Spec[A].Hi = Spec[B].Hi)) then Exit;
    if not R.CopyLeft then begin T := A; A := B; B := T; end;
    Trial := Copy(Source);
    for T := 0 to L-1 do Trial[B+T] := Source[A+T];
    { Compare the raw proposal first. On executing it, copied slots
      must obey the destination constraints. }
    for T := 0 to N-1 do
      if CompareMem(@Trial[0],@Seen[T][0],Length(Trial)*SizeOf(TWide)) then Exit;
    TC := R.NextCase;
    for T := 0 to High(Spec) do
      with Spec[T] do
        if IsFlag then begin
          if (Probability = 0.0) or (Probability = 1.0) then
            Trial[T] := Wide(Ord(Probability = 1.0));
        end else if (Trial[T] < Lo) or (Hi < Trial[T]) then begin
          { First non-simple choice around the clamped shrink target. }
          Trial[T] := Wide(0);
          if Trial[T] < Lo then Trial[T] := Lo;
          if Hi < Trial[T] then Trial[T] := Hi;
          if Trial[T] < Hi then Trial[T] := Trial[T]+Wide(1)
          else if Lo < Trial[T] then Trial[T] := Trial[T]-Wide(1);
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
      if Spec[K].IsFlag then Source[K] := Wide(Ord(TC.DrawBoolean(Spec[K].Probability)))
      else Source[K] := TC.DrawWide(Spec[K].Lo,Spec[K].Hi);
    Visit(Source);
    if Length(Spec) = 0 then Break;
    if (N >= 10) and (Length(Groups) > 0) then
      for K := 1 to 5 do begin
        if N >= Budget then Break;
        Propose;
      end;
  end;
end;

procedure GenerateProduct(var R: TRunner; const Layout: String; const Spec: array of TSite;
                          Budget: Integer; Emit: TProductVisit);
var
  Fields: array of TWideSite;
  K: Integer;
  procedure Narrow(const Values: TWideChoices);
  var I: Integer;
      Raw: TChoices;
  begin
    SetLength(Raw,Length(Values));
    for I := 0 to High(Raw) do Raw[I] := Int64(Values[I].Lo);
    Emit(Raw);
  end;
begin
  SetLength(Fields,Length(Spec));
  for K := 0 to High(Spec) do begin
    Fields[K].IsFlag := Spec[K].IsFlag;
    if Spec[K].IsFlag then Fields[K].Probability := Spec[K].Probability
    else begin
      Fields[K].Lo := Wide(Spec[K].Lo);
      Fields[K].Hi := Wide(Spec[K].Hi);
    end;
  end;
  GenerateWideProduct(R,Layout,Fields,Budget,@Narrow);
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
