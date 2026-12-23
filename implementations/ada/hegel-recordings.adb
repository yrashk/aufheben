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

   function Replay_Integer (Blob : String; Lower, Upper : Integer_Value)
     return Recording
   is
      Data : constant String := Payload (Blob);
      Pos : Positive := Data'First;
      Bytes : Unbounded_String;
      X : Integer_Value := 0;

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
         Require (Depth <= 100 and (Depth > 0 or Total > 0));
         for I in 1 .. Total loop
            Tag := Octet;
            if Depth = 0 and I = 1 then Require (Tag = 0); end if;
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
            if Depth = 0 and I = 1 then
               Require (Len <= 4096);
               Bytes := To_Unbounded_String (Data (First .. First + Len - 1));
               if Len = 0 or Width in 5 .. 9 then Append (Bytes, ASCII.NUL); end if;
            end if;
         end loop;
      end Choices;
   begin
      Choices (0);
      declare
         Raw : constant String := To_String (Bytes);
         N : Positive := Raw'Length;
         function Byte (I : Positive) return Natural is (Character'Pos (Raw (I)));
      begin
         --  Remove sign extension, retaining a sign byte when needed.
         while N > 1 and then
           ((Byte (N) = 0 and Byte (N-1) < 128) or
            (Byte (N) = 255 and Byte (N-1) >= 128))
         loop
            N := N - 1;
         end loop;
         if Byte (N) >= 128 then X := -1; end if;
         for I in reverse 1 .. N loop
            X := X * 256 + To_Big_Integer (Byte (I));
         end loop;
         Require (Lower <= X and X <= Upper);
         return (X, Encode (ASCII.NUL & ASCII.SOH & (1 .. 4 => ASCII.NUL)
                   & ASCII.LF & Character'Val (N mod 256) & Character'Val (N / 256)
                   & ASCII.NUL & ASCII.NUL & Raw (1 .. N)));
      end;
   end Replay_Integer;
end Hegel.Recordings;
