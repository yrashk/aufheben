with Interfaces.C;
with System;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;

package body Hegel.Recordings is
   use Ada.Numerics.Big_Numbers.Big_Integers;
   use type Interfaces.C.int;
   subtype Size is Interfaces.C.unsigned_long;
   function Uncompress (Dest : System.Address; Length : access Size;
                        Source : System.Address; Count : Size)
     return Interfaces.C.int with Import, Convention => C, External_Name => "uncompress";
   pragma Linker_Options ("-lz");
   Limit : constant := 2**20;
   Alphabet : constant String :=
     "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

   procedure Require (Ok : Boolean) is
   begin
      if not Ok then raise Constraint_Error; end if;
   end Require;

   function Short_Envelope (Data : String) return String is separate;

   function Encode (Data : String) return Unbounded_String is
      Bits, N : Natural := 0;
      Text : Unbounded_String;
   begin
      for C of Data loop
         Bits := Bits * 256 + Character'Pos (C);
         N := N + 8;
         while N >= 6 loop
            N := N - 6;
            Append (Text, Alphabet (1 + Bits / 2**N));
            Bits := Bits mod 2**N;
         end loop;
      end loop;
      if N > 0 then Append (Text, Alphabet (1 + Bits * 2**(6-N))); end if;
      while Length (Text) mod 4 /= 0 loop Append (Text, '='); end loop;
      return Text;
   end Encode;

   function Save_Small (Values : Small_Choices) return Unbounded_String is
      Tape : Unbounded_String := To_Unbounded_String ((1 .. 4 => ASCII.NUL));
      One : constant String := ASCII.SOH & ASCII.NUL & ASCII.NUL & ASCII.NUL;
   begin
      Require (Values'Length <= 255);
      Replace_Element (Tape, 1, Character'Val (Values'Length));
      for Value of Values loop
         Append (Tape, ASCII.NUL & ASCII.LF & One & Character'Val (Value));
      end loop;
      return Encode (Short_Envelope (To_String (Tape)));
   end Save_Small;

   function Save_Small (Value : Small_Natural) return Unbounded_String is
     (Save_Small ([Value]));

   function Decode (Text : String) return String is
      Data : Unbounded_String;
      Bits, N, Pad : Natural := 0;
   begin
      Require (Text'Length in 4 .. 2 * Limit and Text'Length mod 4 = 0);
      for C of Text loop
         if C = '=' then
            Pad := Pad + 1;
         else
            Require (Pad = 0);
            Bits := Bits * 64 + (case C is
               when 'A' .. 'Z' => Character'Pos (C) - 65,
               when 'a' .. 'z' => Character'Pos (C) - 97 + 26,
               when '0' .. '9' => Character'Pos (C) - 48 + 52,
               when '+' => 62, when '/' => 63, when others => raise Constraint_Error);
            N := N + 6;
            if N >= 8 then
               N := N - 8;
               Append (Data, Character'Val (Bits / 2**N));
               Bits := Bits mod 2**N;
            end if;
         end if;
      end loop;
      Require (Pad <= 2 and Bits = 0 and N = Pad * 2);
      return To_String (Data);
   end Decode;

   function Payload (Text : String) return String is
      Data : constant String := Decode (Text);
   begin
      Require (Data'Length > 1);
      if Data (1) = ASCII.NUL then
         Require (Data'Length <= Limit + 1);
         return Data (2 .. Data'Last);
      end if;
      Require (Data (1) = ASCII.SOH);
      declare
         Buffer : String (1 .. Limit);
         N : aliased Size := Limit;
      begin
         Require (Uncompress (Buffer'Address, N'Access, Data (2)'Address,
                              Size (Data'Length - 1)) = 0);
         return Buffer (1 .. Natural (N));
      end;
   end Payload;

   function Less (A, B : String) return Boolean is
      procedure Check (S : String) is
         I : constant Positive := S'First + Boolean'Pos (S (S'First) = '-');
      begin
         Require (I <= S'Last and then (S (I) /= '0' or S = "0"));
         for C of S (I .. S'Last) loop Require (C in '0' .. '9'); end loop;
      end Check;
      Negative : constant Boolean := A (A'First) = '-';
   begin
      Check (A);
      Check (B);
      if Negative /= (B (B'First) = '-') then return Negative; end if;
      if A'Length = B'Length then return (if Negative then A > B else A < B); end if;
      return (if Negative then A'Length > B'Length else A'Length < B'Length);
   end Less;

   --  GNAT 14 limits Big_Integer to 201 limbs. Convert the wire value
   --  directly to decimal groups so a longer recording is still usable.
   function Decimal (Raw : String) return String is
      Base : constant := 1_000_000_000;
      Parts : array (1 .. Raw'Length + 1) of Long_Long_Integer := [others => 0];
      N : Positive := 1;
      Negative : constant Boolean := Character'Pos (Raw (Raw'Last)) >= 128;
      Carry : Long_Long_Integer;
      Result : Unbounded_String;
   begin
      for I in reverse Raw'Range loop
         Carry := Character'Pos (Raw (I));
         if Negative then
            Carry := 255 - Carry + Boolean'Pos (I = Raw'First);
         end if;
         for J in 1 .. N loop
            Carry := Carry + Parts (J) * 256;
            Parts (J) := Carry mod Base;
            Carry := Carry / Base;
         end loop;
         if Carry > 0 then
            N := N + 1;
            Parts (N) := Carry;
         end if;
      end loop;
      if Negative then Append (Result, '-'); end if;
      for J in reverse 1 .. N loop
         declare
            Text : constant String := Parts (J)'Image;
         begin
            if J < N then Append (Result, String'(1 .. 10 - Text'Length => '0')); end if;
            Append (Result, Text (2 .. Text'Last));
         end;
      end loop;
      return To_String (Result);
   end Decimal;

   function Replay_List (Blob, Lower, Upper : String; Size : List_Size) return List_Recording is
     (Replay_List (Blob, Lower, Upper, Size, Size));

   --  Validate every declared choice, including unused suffixes. Callers
   --  decide which top-level slots belong to their property.
   procedure Walk
     (Blob : String; Visit : not null access procedure (Tag, Width : Natural; Bytes : String))
   is
      Data : constant String := Payload (Blob);
      Pos : Positive := Data'First;
      function Take (Count : Natural) return Positive is
         First : constant Positive := Pos;
      begin
         Require (Count <= Data'Last - Pos + 1);
         Pos := Pos + Count;
         return First;
      end Take;

      function Octet return Natural is (Character'Pos (Data (Take (1))));
      function Count return Natural is
         First : constant Positive := Take (4);
         Value : Natural := 0;
      begin
         for I in reverse First .. First + 3 loop
            Value := Value * 256 + Character'Pos (Data (I));
         end loop;
         return Value;
      end Count;

      procedure Choices (Depth : Natural) is
         Total : constant Natural := Count;
         Tag, Width, First, Len : Natural;
      begin
         Require (Depth <= 100);
         for I in 1 .. Total loop
            Tag := Octet;
            Width := 0;
            case Tag is
               when 0 =>
                  Width := Octet;
                  Require (Width <= 10);
                  Len := (if Width = 10 then Count else 2**(Width mod 5));
               when 1 => Len := 1;
               when 2 => Len := 8;
               when 3 => Len := Count;
               when 4 => Len := 4 * Count;
               when 5 => Choices (Depth + 1); Len := 0;
               when others => raise Constraint_Error;
            end case;
            First := Take (Len);
            if Depth = 0 then Visit (Tag, Width, Data (First .. First + Len - 1)); end if;
         end loop;
      end Choices;
   begin
      Choices (0);
   end Walk;

   function Signed_Bytes (Width : Natural; Bytes : String) return String is
     (if Bytes'Length = 0 or Width in 5 .. 9 then Bytes & ASCII.NUL else Bytes);

   --  V1 uses signed, minimally extended little-endian integer bytes.
   function Save (Tape : Draws.Vector) return Unbounded_String is
      type Bits is mod 2**128;
      Data : Unbounded_String;
      procedure Put_Count (N : Natural) is
         Rest : Natural := N;
      begin
         for I in 1 .. 4 loop
            Append (Data, Character'Val (Rest mod 256));
            Rest := Rest / 256;
         end loop;
      end Put_Count;
   begin
      Put_Count (Tape.Last_Index);
      for Item of Tape loop
         if Item.Kind = Boolean_Draw then
            Append (Data, ASCII.SOH & Character'Val (Item.Value));
         else
            declare
               X : Bits := Bits'Mod (Item.Value);
               Raw : String (1 .. 16);
               N : Positive := 16;
            begin
               for C of Raw loop
                  C := Character'Val (X mod 256);
                  X := X / 256;
               end loop;
               while N > 1 and then
                 ((Raw (N) = ASCII.NUL and Character'Pos (Raw (N-1)) < 128) or
                  (Raw (N) = Character'Last and Character'Pos (Raw (N-1)) >= 128))
               loop
                  N := N - 1;
               end loop;
               Append (Data, ASCII.NUL & ASCII.LF);
               Put_Count (N);
               Append (Data, Raw (1 .. N));
            end;
         end if;
         if Length (Data) > Limit then raise Constraint_Error with "recording too large"; end if;
      end loop;
      return Encode (Short_Envelope (To_String (Data)));
   end Save;

   function Save_Integer (Raw : Number) return Unbounded_String is
      Tape : Draws.Vector;
   begin
      Tape.Append (Draw_Record'(Integer_Draw, Raw, Raw, Raw));
      return Save (Tape);
   end Save_Integer;

   function Evaluate
     (Tape : in out Draws.Vector;
      Property : not null access function (TC : in out Test_Case) return Boolean)
      return Outcome
   is
      TC : Test_Case;
      Ok : Boolean;
   begin
      TC.Mode := Reproducing;
      TC.Tape := Tape;
      Ok := Property (TC);
      --  A shorter branch may leave some of the old choices unused.
      TC.Tape.Set_Length (Ada.Containers.Count_Type (TC.Cursor));
      Tape.Move (TC.Tape);
      return (if Ok then Passed else Falsified);
   end Evaluate;

   procedure Replay
     (Blob : String;
      Property : not null access function (TC : in out Test_Case) return Boolean;
      Result : out Run_Result)
   is
      Tape : Draws.Vector;
      procedure Visit (Tag, Width : Natural; Bytes : String) is
      begin
         case Tag is
            when 0 =>
               Require (Bytes'Length <= 4096);
               Tape.Append (Draw_Record'(Integer_Draw, Number'Value
                 (Decimal (Signed_Bytes (Width, Bytes))), 0, 0));
            when 1 =>
               Require (Bytes (Bytes'First) in ASCII.NUL | ASCII.SOH);
               Tape.Append (Draw_Record'(Boolean_Draw, Character'Pos (Bytes (Bytes'First)), 0, 1));
            when others => raise Invalid_Recording;
         end case;
      end Visit;
   begin
      Result := (others => <>);
      begin
         Walk (Blob, Visit'Access);
      exception
         when Constraint_Error => raise Invalid_Recording;
      end;
      Result.Status := Evaluate (Tape, Property);
      Result.Cases := 1;
      Result.Blob := Save (Tape);
   end Replay;

   procedure Check
     (Seed : Seed_Type; Budget : Positive;
      Property : not null access function (TC : in out Test_Case) return Boolean;
      Result : out Run_Result; Shrink : Boolean := True)
   is
      R : Runner := Start (Seed, Budget);
      Best : Draws.Vector;
      Changed : Boolean;

      procedure Confirm is
         Count : constant Natural := Best.Last_Index;
      begin
         Result.Probes := Result.Probes + 1;
         if Evaluate (Best, Property) /= Falsified or else Best.Last_Index /= Count then
            raise Unstable_Property;
         end if;
      exception
         when Invalid_Recording => raise Unstable_Property;
      end Confirm;

      function Try_Value (I : Positive; X : Number) return Boolean is
         Trial : Draws.Vector := Best;
      begin
         Trial (I).Value := X;
         Result.Probes := Result.Probes + 1;
         if Evaluate (Trial, Property) = Passed then return False; end if;
         Best.Move (Trial);
         Changed := True;
         return True;
      exception
         --  A dependent draw can exclude the old suffix after a change.
         when Invalid_Recording => return False;
      end Try_Value;

      procedure Reduce (I : Positive) is
         Item : constant Draw_Record := Best.Element (I);
         Near : Number := Number'Max (Item.Lo, Number'Min (0, Item.Hi));
         Far : Number := Item.Value;
         Mid : Number;
      begin
         if Near = Far or else Try_Value (I, Near) then return; end if;
         loop
            --  Near and Far are on the same side of zero. Avoid overflow
            --  at either endpoint of the signed 128-bit range.
            Mid := Near + (Far - Near) / 2;
            exit when Mid = Near;
            if Try_Value (I, Mid) then Far := Mid; else Near := Mid; end if;
         end loop;
      end Reduce;
   begin
      Result := (others => <>);
      for I in 1 .. Budget loop
         declare
            TC : Test_Case := Next_Case (R);
         begin
            TC.Mode := Recording_Draws;
            Result.Cases := I;
            if not Property (TC) then
               Result.Status := Falsified;
               Best.Move (TC.Tape);
               Result.Initial_Blob := Save (Best);
               if Shrink then
                  Confirm;
                  loop
                     Changed := False;
                     for J in 1 .. Best.Last_Index loop
                        exit when J > Best.Last_Index;
                        Reduce (J);
                     end loop;
                     exit when not Changed;
                  end loop;
                  Confirm;
               end if;
               Result.Blob := Save (Best);
               return;
            end if;
         end;
      end loop;
   end Check;

   function Read_Prefix
     (Blob, Lower, Upper : String; Minimum, Maximum : Prefix_Size;
      Counted, Sized : Boolean)
     return List_Recording is
      Values : Decimal_Values (1 .. Maximum);
      Used : Prefix_Size := 0;
      Needed : Prefix_Size := Maximum;
      Bound : Unbounded_String := To_Unbounded_String (Upper);
      Variable : constant Boolean := Minimum /= Maximum;
      Decision : Boolean := Variable;
      Stopped : Boolean := False;
      Tape : Unbounded_String := To_Unbounded_String ((1 .. 4 => ASCII.NUL));
      Records : Natural;

      procedure Keep (I : Positive; Bytes : String) is
         N : Positive := Bytes'Length;
         function Byte (Offset : Positive) return Natural is
           (Character'Pos (Bytes (Bytes'First + Offset - 1)));
      begin
         while N > 1 and then
           ((Byte (N) = 0 and Byte (N-1) < 128) or
            (Byte (N) = 255 and Byte (N-1) >= 128))
         loop
            N := N - 1;
         end loop;
         declare
            Raw : constant String := Bytes (Bytes'First .. Bytes'First + N - 1);
            X   : constant String := Decimal (Raw);
         begin
            Require (not Less (X, Lower) and not Less (To_String (Bound), X));
            if Counted and I = 1 then
               --  Consume the actual count plus its header.
               Needed := 1 + Prefix_Size'Value (X);
               if Sized and Needed > 1 then
                  declare
                     Cap : constant Natural := Natural'Value (Upper) / (Needed - 1);
                     Text : constant String := Cap'Image;
                  begin
                     Bound := To_Unbounded_String (Text (2 .. Text'Last));
                  end;
               end if;
            end if;
            Values (I) := To_Unbounded_String (X);
            Append (Tape, ASCII.NUL & ASCII.LF & Character'Val (N mod 256)
                    & Character'Val (N / 256) & ASCII.NUL & ASCII.NUL & Raw);
         end;
      end Keep;

      procedure Visit (Tag, Width : Natural; Bytes : String) is
      begin
         if Stopped or Used >= Needed then return; end if;
         if Decision then
            --  A required continuation consumes any well-formed slot.
            if Used >= Minimum then
               Require (Tag = 1);
               Stopped := Bytes (Bytes'First) = ASCII.NUL;
            end if;
            if not Stopped then
               Append (Tape, ASCII.SOH & ASCII.SOH);
               Decision := False;
            end if;
         else
            Require (Tag = 0 and Bytes'Length <= 4096);
            Used := Used + 1;
            Keep (Used, Signed_Bytes (Width, Bytes));
            Decision := Variable;
         end if;
      end Visit;
   begin
      Require (Minimum <= Maximum and not Less (Upper, Lower));
      Walk (Blob, Visit'Access);
      Require (Stopped or Used = Needed);
      Records := Used;
      if Variable then
         --  A forced stop at Maximum need not exist in the input.
         Append (Tape, ASCII.SOH & ASCII.NUL);
         Records := 2 * Used + 1;
      end if;
      Replace_Element (Tape, 1, Character'Val (Records mod 256));
      Replace_Element (Tape, 2, Character'Val (Records / 256));
      return (Size => Used, Values => Values (1 .. Used),
              Blob => Encode (Short_Envelope (To_String (Tape))));
   end Read_Prefix;

   function Replay_List (Blob, Lower, Upper : String; Minimum, Maximum : List_Size)
     return List_Recording is
     (Read_Prefix (Blob, Lower, Upper, Minimum, Maximum, False, False));

   function Replay_Counted (Blob : String; Maximum : Natural; Sized : Boolean)
     return List_Recording is
      Text : constant String := Maximum'Image;
   begin
      return Read_Prefix (Blob, "0", Text (2 .. Text'Last),
                          Prefix_Size'Last, Prefix_Size'Last, True, Sized);
   end Replay_Counted;

   function Counted_Total (Choices : List_Recording) return Number is
      Total : Number := 0;
   begin
      Require (Choices.Size > 0 and then Natural'Value (To_String (Choices.Values (1))) = Choices.Size - 1);
      for I in 2 .. Choices.Size loop
         Total := Total + Number'Value (To_String (Choices.Values (I)));
      end loop;
      return Total;
   end Counted_Total;

   function Counted_Fails
     (Choices : List_Recording; Fail_At : Number; Fail_Through : Number := Number'Last;
      Multiple_Of : Number := 1; Even_Only : Boolean := False; By_Total : Boolean := False)
      return Boolean is
      X : constant Number := (if By_Total then Counted_Total (Choices) else Number (Choices.Size - 1));
   begin
      Require (Choices.Size > 0 and then Multiple_Of > 0 and then X mod Multiple_Of = 0
               and then (not Even_Only or X mod 2 = 0));
      return X in Fail_At .. Fail_Through;
   end Counted_Fails;

   function Replay_Decimal (Blob, Lower, Upper : String) return Decimal_Recording is
      List : constant List_Recording := Replay_List (Blob, Lower, Upper, 1);
   begin
      return (List.Values (1), List.Blob);
   end Replay_Decimal;

   function Replay_Integer (Blob : String; Lower, Upper : Integer_Value)
     return Recording
   is
      function Text (X : Integer_Value) return String is
         S : constant String := To_String (X);
      begin
         return (if S (1) = ' ' then S (2 .. S'Last) else S);
      end Text;
      Result : constant Decimal_Recording := Replay_Decimal (Blob, Text (Lower), Text (Upper));
   begin
      return (From_String (To_String (Result.Value)), Result.Blob);
   end Replay_Integer;
end Hegel.Recordings;
