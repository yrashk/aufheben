with Ada.Numerics.Long_Elementary_Functions;
with Ada.Containers.Ordered_Sets;
package body Hegel is
   use Interfaces, Ada.Numerics.Long_Elementary_Functions;
   subtype U is Seed_Type;
   subtype F is Long_Float;
   type Wide is mod 2 ** 128;
   function Log2 (X : F) return F with Import, Convention => C, External_Name => "log2";
   --  SunPro reduction for the positive inverse-CDF tail. See LICENSE.expm1.
   function Expm1 (V : F) return F is
      Coefficients : constant array (1 .. 6) of F :=
        [-2.0109921818362437E-7, 4.008217827329362E-6, -7.936507578674879E-5,
         0.0015873015872548146, -0.03333333333333313, 1.0];
      K : constant Integer := Integer (F'Unbiased_Rounding (V * 1.4426950408889634));
      Hi : constant F := V - F (K) * 0.6931471803691238;
      Lo : constant F := F (K) * 1.9082149292705877E-10;
      X : constant F := Hi - Lo;
      C : constant F := Hi - X - Lo;
      H : constant F := 0.5 * X * X;
      Scale : constant F := 2.0 ** K;
      Poly : F := 0.0;
      T, E : F;
   begin
      for A of Coefficients loop
         Poly := A + H * Poly;
      end loop;
      T := 3.0 - Poly * 0.5 * X;
      E := X * (H * ((Poly - T) / (6.0 - X * T)) - C) - C - H;
      if K > 56 then return (X - E + 1.0) * Scale - 1.0; end if;
      if K < 20 then return (X - E + (1.0 - 1.0 / Scale)) * Scale; end if;
      return (X - (E + 1.0 / Scale) + 1.0) * Scale;
   end Expm1;

   function Start (Seed : U; Budget : Positive) return Runner is
      X : U := Seed;
      Z : U;
      R : Runner;
   begin
      for V of R.S loop
         X := X + 16#9e3779b97f4a7c15#;
         Z := (X xor Shift_Right (X, 30)) * 16#bf58476d1ce4e5b9#;
         Z := (Z xor Shift_Right (Z, 27)) * 16#94d049bb133111eb#;
         V := Z xor Shift_Right (Z, 31);
      end loop;
      R.Simple := Budget > 1;
      return R;
   end Start;

   function Word (S : in out State) return U is
      Result : constant U := S (1) + Rotate_Left (S (1) + S (4), 23);
      C : constant U := S (3) xor S (1);
      D : constant U := S (4) xor S (2);
   begin
      S := [S (1) xor D, S (2) xor C, C xor Shift_Left (S (2), 17), Rotate_Left (D, 45)];
      return Result;
   end Word;

   function Unit (S : in out State) return F is
     (F (Shift_Right (Word (S), 11)) / 2.0 ** 53);

   function Index_Of (S : in out State; N : Positive) return Natural is
      Product : constant U := U (N) * Shift_Right (Word (S), 32);
      Low : constant U := Product mod 2**32;
      Result : Natural := Natural (Shift_Right (Product, 32));
   begin
      if Low > 2**32 - U (N) then
         Result := Result + Natural (Shift_Right
           (Low + Shift_Right (U (N) * Shift_Right (Word (S), 32), 32), 32));
      end if;
      return Result;
   end Index_Of;

   function Gamma (S : in out State; A : F) return F is
      D : constant F := A - 1.0 / 3.0;
      C, X, T, V, P : F;
   begin
      if A < 1.0 then
         X := Gamma (S, A + 1.0);
         return X * Unit (S) ** (1.0 / A);
      end if;
      C := 1.0 / Sqrt (9.0 * D);
      loop
         --  Keep entropy consumption in statement order.
         X := Sqrt (-2.0 * Log (1.0 - Unit (S)));
         X := X * Cos (2.0 * Ada.Numerics.Pi * Unit (S));
         T := 1.0 + C * X;
         if T > 0.0 then
            V := T * T * T;
            P := Unit (S);
            if P < 1.0 - 0.0331 * X * X * X * X or else
              Log (P) < 0.5 * X * X + D * (1.0 - V + Log (V))
            then
               return D * V;
            end if;
         end if;
      end loop;
   end Gamma;

   function Next_Case (R : in out Runner) return Test_Case is
      TC : Test_Case := ([others => 0], R.Simple, [0.08, 0.8, 0.12, 2.2], others => <>);
      Sum : F := 0.0;
      Ignored : F;
   begin
      R.Simple := False;
      if not TC.Simple then
         for V of TC.S loop
            V := Word (R.S);
         end loop;
         for W of TC.Weights loop
            W := Gamma (TC.S, W);
            Sum := Sum + W;
         end loop;
         for W of TC.Weights loop
            W := W / Sum;
         end loop;
         --  Floating-point parameters consume words even in integer cases.
         for I in 1 .. 17 loop
            Ignored := Gamma (TC.S, (case I is
               when 10 .. 14 => 0.125, when 17 => 4.0, when others => 0.25));
         end loop;
      end if;
      return TC;
   end Next_Case;

   --  During replay use the current constraints, which may depend on an
   --  earlier draw that the shrinker has just changed.
   function Recorded (TC : in out Test_Case; Kind : Draw_Kind; Lo, Hi : Number)
     return Number is
   begin
      if TC.Cursor >= TC.Tape.Last_Index then raise Invalid_Recording; end if;
      TC.Cursor := TC.Cursor + 1;
      declare
         Item : constant Draw_Record := TC.Tape.Element (TC.Cursor);
      begin
         if Item.Kind /= Kind or Item.Value not in Lo .. Hi then
            raise Invalid_Recording;
         end if;
         TC.Tape.Replace_Element (TC.Cursor, (Kind, Item.Value, Lo, Hi));
         return Item.Value;
      end;
   end Recorded;

   function Sample_Boolean (TC : in out Test_Case; P : Long_Float := 0.5) return Boolean is
   begin
      if P not in 0.0 .. 1.0 then raise Constraint_Error; end if;
      if P = 1.0 then return True; end if;
      if P = 0.0 or TC.Simple then return False; end if;
      --  Truncate before converting. An Ada float-to-integer conversion
      --  alone rounds, which would move the cut for tiny probabilities.
      return Word (TC.S) < U (F'Truncation (P * 2.0 ** 64));
   end Sample_Boolean;

   function Draw_Boolean (TC : in out Test_Case; P : Long_Float := 0.5) return Boolean is
      Lo : constant Number := Boolean'Pos (P = 1.0);
      Hi : constant Number := Boolean'Pos (P /= 0.0);
      B : Boolean;
   begin
      if P not in 0.0 .. 1.0 then raise Constraint_Error; end if;
      if TC.Mode = Reproducing then
         if Lo = Hi then
            --  A forced choice reserves a position without asking the
            --  old tape for a value. Keep the ordinary suffix aligned.
            TC.Cursor := TC.Cursor + 1;
            if TC.Cursor > TC.Tape.Last_Index then
               TC.Tape.Append (Draw_Record'(Boolean_Draw, Lo, Lo, Hi));
            else
               TC.Tape.Replace_Element (TC.Cursor, (Boolean_Draw, Lo, Lo, Hi));
            end if;
            return Lo = 1;
         end if;
         return Recorded (TC, Boolean_Draw, Lo, Hi) = 1;
      end if;
      B := Sample_Boolean (TC, P);
      if TC.Mode = Recording_Draws then
         TC.Tape.Append (Draw_Record'(Boolean_Draw, Boolean'Pos (B), Lo, Hi));
      end if;
      return B;
   end Draw_Boolean;

   package Pools is new Ada.Containers.Ordered_Sets (Number);
   Special, Diffuse : Pools.Set;

   procedure Build_Pools is
      procedure Add (X : Number) is
      begin
         for V in X - 1 .. X + 1 loop
            Diffuse.Include (V);
            Diffuse.Include (-V);
         end loop;
      end Add;
      Fact : Number := 1;
   begin
      for V in -8 .. 8 loop
         Special.Include (Number (V));
      end loop;
      for I in 4 .. 63 loop
         if I <= 13 then
            Special.Include (-2**I);
            Special.Include (1 - 2**I);
            Special.Include (2**I - 1);
            Special.Include (2**I);
         elsif I in 15 | 31 | 63 then
            Special.Include (-2**I);
            Special.Include (2**I - 1);
         end if;
         if I in 16 .. 62 then
            Add (2**I);
         end if;
      end loop;
      Add (510510);
      Add (6469693230);
      Add (304250263527210);
      for I in 1 .. 20 loop
         Fact := Fact * Number (I);
         if I >= 9 then
            Add (Fact);
         end if;
         if I in 5 .. 19 then
            Add (10**I);
         end if;
      end loop;
      Add (2**63);
      Add (2**64);
      Add (2**65);
      Add (32_589_158_477_190_044_730);
   end Build_Pools;

   function Outer (X : F) return F is
      Z : constant F := Log2 (1.0 + abs X) / 13.0;
   begin
      return 0.5 + F'Copy_Sign (0.5, X) * (Z / Sqrt (2.0 + Z*Z));
   end Outer;
   Left : constant F := Outer (-256.0);
   Right : constant F := Outer (256.0);
   Density : constant F := 0.35355339059327423 *
     (1.0 + (Log2 (257.0) / 13.0)**2 / 2.0)**(-1.5) / (13.0 * 257.0 * Log (2.0));
   Alpha : constant F := 1.0 / (512.0 * Density + (1.0 - (Right - Left)));
   Beta : constant F := Alpha * Density * 512.0;
   Edge : constant F := Alpha * Left;
   function CDF (X : F) return F is
     (if X < -256.0 then Alpha * Outer (X)
      elsif X <= 256.0 then Edge + Beta * ((X + 256.0) / 512.0)
      else Edge + Beta + Alpha * (Outer (X) - Right));

   function Inverse (X : F) return F is
      P, Y : F;
   begin
      if X > Edge and X < Edge + Beta then
         return -256.0 + 512.0 * ((X - Edge) / Beta);
      end if;
      P := (if X > Edge then Right + (X - Edge - Beta) / Alpha else X / Alpha);
      Y := 13.0 * ((2.0 * P - 1.0) / Sqrt (2.0 * P * (1.0 - P)));
      return F'Copy_Sign (Expm1 (abs Y * Log (2.0)), Y);
   end Inverse;

   --  Split the two 128-bit factors into 64-bit limbs. Draw the low
   --  word first, retaining the remainder for the rare carry correction.
   function Uniform (S : in out State; N : Wide) return Wide is
      Base : constant Wide := 2**64;
      function Product (Remainder : out Wide) return Wide is
         A : constant Wide := Wide (Word (S));
         B : constant Wide := Wide (Word (S));
         C : constant Wide := N mod Base;
         D : constant Wide := N / Base;
         Low : constant Wide := A*C;
         Left : constant Wide := A*D + Low/Base;
         Right : constant Wide := B*C + Left mod Base;
      begin
         Remainder := (Low mod Base) + Right*Base;
         return B*D + Left/Base + Right/Base;
      end Product;
      Remain : Wide;
      Top : Wide := Product (Remain);
      Old : constant Wide := Remain;
   begin
      if Old > -N and then Product (Remain) > not Old then
         Top := Top + 1;
      end if;
      return Top;
   end Uniform;

   function Sample_Integer (TC : in out Test_Case; Lo, Hi : Number) return Number is
      Pool : Pools.Set;
      A, B, X, Cut : F;
      Width : constant Wide := Wide'Mod (Hi) - Wide'Mod (Lo);
      procedure Collect (Source : Pools.Set) is
         C : Pools.Cursor := Source.Ceiling (Lo);
      begin
         while Pools.Has_Element (C) and then Pools.Element (C) <= Hi loop
            Pool.Include (Pools.Element (C));
            Pools.Next (C);
         end loop;
      end Collect;
      function Pick return Number is
         C : Pools.Cursor := Pool.First;
      begin
         for I in 1 .. Index_Of (TC.S, Positive (Pool.Length)) loop
            Pools.Next (C);
         end loop;
         return Pools.Element (C);
      end Pick;
   begin
      if Lo > Hi then
         raise Constraint_Error;
      end if;
      if TC.Simple or Lo = Hi then
         return Number'Min (Hi, Number'Max (Lo, 0));
      end if;
      X := Unit (TC.S);
      if Width < 256 then
         Pool.Include (Lo);
         Pool.Include (Hi);
         Collect (Special);
         Collect (Diffuse);
         if X < F'Min (0.5, 0.01 * F (Pool.Length)) then
            return Pick;
         end if;
      else
         Cut := TC.Weights (1);
         if X < Cut then
            case Index_Of (TC.S, 4) is
               when 0 => return Lo;
               when 1 => return Hi;
               when 2 => return Lo+1;
               when others => return Hi-1;
            end case;
         end if;
         for I in 2 .. 3 loop
            Cut := Cut + TC.Weights (I);
            if X < Cut then
               if I = 2 then Collect (Special); else Collect (Diffuse); end if;
               if not Pool.Is_Empty then return Pick; end if;
            end if;
         end loop;
      end if;
      A := CDF (F (Lo) - 0.5);
      B := CDF (F (Hi) + 0.5);
      if B - A < 1.0E-13 then
         return Lo + Number (Uniform (TC.S, Width+1));
      end if;
      X := Inverse (A + Unit (TC.S) * (B - A));
      if X >= 2.0**127 then return Hi;
      elsif X <= -(2.0**127) then return Lo;
      end if;
      return Number'Min (Hi, Number'Max (Lo, Number (X)));
   end Sample_Integer;

   function Draw_Integer (TC : in out Test_Case; Lo, Hi : Number) return Number is
      X : Number;
   begin
      if Lo > Hi then raise Constraint_Error; end if;
      if TC.Mode = Reproducing then return Recorded (TC, Integer_Draw, Lo, Hi); end if;
      X := Sample_Integer (TC, Lo, Hi);
      if TC.Mode = Recording_Draws then
         TC.Tape.Append (Draw_Record'(Integer_Draw, X, Lo, Hi));
      end if;
      return X;
   end Draw_Integer;

   procedure Check
     (Seed : Seed_Type; Budget : Positive;
      Property : not null access function (TC : in out Test_Case) return Boolean;
      Result : out Outcome)
   is
      R : Runner := Start (Seed, Budget);
      TC : Test_Case;
   begin
      for I in 1 .. Budget loop
         TC := Next_Case (R);
         if not Property (TC) then
            Result := Falsified;
            return;
         end if;
      end loop;
      Result := Passed;
   end Check;
begin
   Build_Pools;
end Hegel;
