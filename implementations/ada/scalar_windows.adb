with Ada.Containers.Ordered_Maps;
with Ada.Numerics.Big_Numbers.Big_Integers;

package body Scalar_Windows is
   use Ada.Numerics.Big_Numbers.Big_Integers;
   subtype Big is Big_Integer;
   package Convert is new Signed_Conversions (Number);
   function As_Big (X : Number) return Valid_Big_Integer renames Convert.To_Big_Integer;
   package Cache is new Ada.Containers.Ordered_Maps (Number, Verdict);

   --  Follow the pass schedule of Aufheben's C scalar.inc. A signed
   --  128-bit draw may have a rank that needs an additional bit.
   function Rank (X : Big) return Big is
     (if X > 0 then 2 * X - 1 else -2 * X);

   function Width (X : Big) return Natural is
      N : Big := X;
      Bits : Natural := 0;
   begin
      while N > 0 loop
         N := N / 2;
         Bits := Bits + 1;
      end loop;
      return Bits;
   end Width;

   procedure Reduce
     (Lo, Hi, Initial : Number;
      Evaluate : not null access function (Raw : Number) return Verdict;
      Observe : not null access procedure (Raw : Number; Result : Verdict; Accepted : Boolean);
      Final : out Number)
   is
      Reflected : constant Boolean := Hi < 0;
      Coarse : constant Boolean := Lo = 0 and Initial <= 10;
      Anchor : constant Big := As_Big (Number'Max (Lo, Number'Min (Hi, 0)));
      Low : constant Big := (if Reflected then 0 else As_Big (Lo) - Anchor);
      High : constant Big := (if Reflected then Anchor - As_Big (Lo) else As_Big (Hi) - Anchor);
      Best : Big := (if Reflected then Anchor - As_Big (Initial) else As_Big (Initial) - Anchor);
      Seen : Cache.Map;
      Adopted : Natural := 0;
      type Mode is (Lower_Only, Inspect, Probe);
      type Search_Kind is (Mask_Bits, Shift, By_Two, By_One);

      function Candidate (V : Big; Action : Mode := Lower_Only) return Boolean is
         Better : constant Boolean := Rank (V) < Rank (Best);
         Raw : Number;
         Result : Verdict;
         Fresh, Accepted : Boolean;
      begin
         if V = Best then return True; end if;
         if V < Low or V > High or Adopted >= 500 or (not Better and Action = Lower_Only) then
            return False;
         end if;
         Raw := Convert.From_Big_Integer (if Reflected then Anchor - V else Anchor + V);
         Fresh := not Seen.Contains (Raw);
         if Fresh then
            Result := Evaluate (Raw);
            Seen.Insert (Raw, Result);
         else
            Result := Seen.Element (Raw);
         end if;
         --  An inspection can precede adoption without another callback.
         Accepted := Better and Action /= Inspect and Result = Fail;
         if Fresh then Observe (Raw, Result, Accepted and not (Coarse and V = 0)); end if;
         if Accepted then
            Best := V;
            Final := Raw;
            Adopted := Adopted + 1;
         end if;
         return Accepted;
      end Candidate;

      function Lower (N : Big) return Boolean is
        (Candidate (N) or else (N /= 0 and then Candidate (-N)));

      procedure Try_Lower (N : Big) is
         Taken : constant Boolean := Lower (N);
         pragma Unreferenced (Taken);
      begin
         null;
      end Try_Lower;

      procedure Try_Value (N : Big; Action : Mode := Lower_Only) is
         Taken : constant Boolean := Candidate (N, Action);
         pragma Unreferenced (Taken);
      begin
         null;
      end Try_Value;

      procedure Search (Kind : Search_Kind) is
         Base : constant Big := abs Best;
         Bits : constant Natural := (if Kind = Mask_Bits then Width (Base) else 0);
         K : Big := 1;
         A, B : Big;
         function Step (Count : Big) return Boolean is
         begin
            case Kind is
               when Mask_Bits =>
                  return Count < To_Big_Integer (Bits) and then
                    Lower (Base mod (To_Big_Integer (2) ** (Bits - To_Integer (Count))));
               when Shift =>
                  return Lower (if Count >= 128 then 0 else Base / (To_Big_Integer (2) ** To_Integer (Count)));
               when By_Two => return Base >= 2 * Count and then Lower (Base - 2 * Count);
               when By_One => return Base >= Count and then Lower (Base - Count);
            end case;
         end Step;
      begin
         while Step (K) loop
            K := (if K < 5 then K + 1 else K * 2);
         end loop;
         if K <= 5 then return; end if;
         A := K / 2;
         B := K;
         while B - A > 1 loop
            K := (A + B) / 2;
            if Step (K) then A := K; else B := K; end if;
         end loop;
      end Search;

      procedure Minimize is
         Divisors : constant array (1 .. 4) of Integer := [3, 5, 7, 10];
         Radices : constant array (1 .. 2) of Integer := [10, 2];
         X, N, Previous, Power, D : Big;
         Bits, Keep, Stride : Natural;
      begin
         Try_Lower (0);
         Try_Lower (1);
         Search (Mask_Bits);
         X := abs Best;
         if X > 255 then
            Try_Lower (X / (To_Big_Integer (2) ** (Width (X) - 8)));
            Try_Lower (X mod 256);
         end if;
         while Best /= 0 loop
            Previous := abs Best;
            Search (Shift);
            for Divisor of Divisors loop
               D := To_Big_Integer (Divisor);
               if abs Best >= D then Try_Lower (abs Best / D); end if;
            end loop;
            N := abs Best;
            for Factor in 2 .. 1_000 loop
               exit when To_Big_Integer (Factor * Factor) > N;
               D := To_Big_Integer (Factor);
               if N mod D = 0 then
                  if Factor > 7 then Try_Lower (abs Best / D); end if;
                  while N mod D = 0 loop N := N / D; end loop;
               end if;
            end loop;
            if N > 7 then Try_Lower (abs Best / N); end if;
            for Radix of Radices loop
               D := To_Big_Integer (Radix);
               N := abs Best;
               Power := D;
               while Power < N and then N mod Power = 0 loop
                  if N mod (Power * D) /= 0 then
                     Try_Lower (Power);
                     exit;
                  end if;
                  Power := Power * D;
               end loop;
            end loop;
            Search (By_Two);
            Search (By_One);
            exit when Previous = abs Best;
         end loop;
         X := abs Best;
         Bits := Width (X);
         Keep := 2;
         Stride := 1;
         while Bits > 8 and Keep < Bits loop
            N := X / (To_Big_Integer (2) ** (Bits - Keep));
            exit when Candidate (if Best < 0 then -N else N);
            if Keep in 8 | 16 | 32 | 64 then Stride := Keep / 2; end if;
            Keep := Keep + Stride;
         end loop;
      end Minimize;

      procedure Neighbor (X : Big; Change : Integer) is
         Paired : constant Big := (if -Low < High then -Low else High);
         Position : constant Big :=
           (if abs X <= Paired then Rank (X) else abs X + Paired) + To_Big_Integer (Change);
      begin
         if Position < 0 or Position > High - Low then return; end if;
         if Position <= 2 * Paired then
            Try_Value ((if Position mod 2 = 1 then (Position + 1) / 2 else -Position / 2), Probe);
         else
            Try_Value ((if High > -Low then Position - Paired else Paired - Position), Probe);
         end if;
      end Neighbor;

      type Pass_Id is (Zero, Swap, Individual, Bisect, Predecessor, Upper, Adjacent);
      procedure Run_Pass (Id : Pass_Id) is
         Old, A, B, Mid : Big;
      begin
         case Id is
            when Zero => Try_Value (0);
            when Swap => if Best < 0 then Try_Value (-Best); end if;
            when Individual =>
               loop
                  Old := Best;
                  Minimize;
                  exit when Best = Old;
               end loop;
            when Bisect | Predecessor =>
               loop
                  Old := Best;
                  A := 0;
                  B := (if Reflected then 0 else Old);
                  while B - A > 1 loop
                     Mid := (A + B) / 2;
                     if Candidate (Mid) then B := Mid; else A := Mid; end if;
                  end loop;
                  exit when Best = Old;
               end loop;
               if Id = Predecessor and Best /= 0 then
                  Try_Value ((if Best < 0 then Best + 1 else Best - 1), Inspect);
               end if;
            when Upper =>
               Neighbor (Best, 1);
               Try_Value ((if -Low >= High then Low else High), Probe);
            when Adjacent =>
               Old := Best;
               for I in 1 .. 5 loop
                  Neighbor (Old, I);
                  Neighbor (Old, -I);
               end loop;
         end case;
      end Run_Pass;

      type Schedule is array (1 .. 7) of Pass_Id;
      Order : Schedule := [Zero, Swap, Individual, Bisect, Predecessor, Upper, Adjacent];
      Improved, Idle : Schedule;
      N, M : Natural;
      Old : Big;
   begin
      Final := Initial;
      Seen.Insert (Initial, Fail);
      loop
         N := 0;
         M := 0;
         for Id of Order loop
            Old := Best;
            Run_Pass (Id);
            if Best = Old then
               M := M + 1;
               Idle (M) := Id;
            else
               N := N + 1;
               Improved (N) := Id;
            end if;
         end loop;
         exit when N = 0;
         Order (1 .. N) := Improved (1 .. N);
         Order (N + 1 .. 7) := Idle (1 .. M);
      end loop;
   end Reduce;
end Scalar_Windows;
