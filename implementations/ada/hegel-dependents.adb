with Ada.Containers.Vectors;
package body Hegel.Dependents is
   use type Seed_Type;
   package History is new Ada.Containers.Vectors (Positive, Triple);

   procedure Generate
     (R : in out Runner; Lo, Hi : Number; Budget : Positive;
      Visit : not null access procedure (Values : Triple))
   is
      function Accept_All (T : Triple) return Boolean is
      begin
         Visit (T);
         return True;
      end Accept_All;
      Status : Termination;
   begin
      Generate (R, Lo, Hi, Budget, Accept_All'Access, Status);
   end Generate;

   procedure Generate
     (R : in out Runner; Lo, Hi : Number; Budget : Positive;
      Visit : not null access function (Values : Triple) return Boolean;
      Status : out Termination; Suppress_Filter : Boolean := False)
   is
      Seen : History.Vector;
      Valid, Invalid : Natural := 0;
      Accepted : Boolean;
      function Done return Boolean is
        (Status /= Complete or else Valid >= Budget or else Invalid > 458 + 100 * Valid);
      Values : Triple;
      TC : Test_Case;

      procedure Emit (T : Triple) is
      begin
         Seen.Append (T);
         Accepted := Visit (T);
         if Accepted then
            Valid := Valid + 1;
         else
            Invalid := Invalid + 1;
            if Invalid >= 50 and Valid < 10 and not Suppress_Filter then
               Status := Too_Many_Filters;
            elsif Valid = 0 and Invalid > 458 then
               Status := Unsatisfiable;
            end if;
         end if;
      end Emit;

      --  Each integer has two nested spans with identical contents.
      --  Copy only between spans with the same constraints. The dependent
      --  draw is projected back into range if the endpoints change.
      procedure Mutate is
         Group : constant Natural := Index_Of (R.S, 2);
         pragma Unreferenced (Group);
         I : constant Positive := Index_Of (R.S, 3) + 1;
         J : Positive := Index_Of (R.S, 2) + 1;
         Trial : Triple := Values;
         X, A, B : Number;
      begin
         if J >= I then J := J+1; end if;
         if (I = 3 or J = 3) and then
           (Number'Min (Values (1), Values (2)) /= Lo or
            Number'Max (Values (1), Values (2)) /= Hi)
         then
            return;
         end if;
         X := Values ((if Word (R.S) >= 2**63 then Integer'Min (I, J) else Integer'Max (I, J)));
         Trial (I) := X;
         Trial (J) := X;
         if not Seen.Contains (Trial) then
            TC := Next_Case (R);
            A := Number'Min (Trial (1), Trial (2));
            B := Number'Max (Trial (1), Trial (2));
            if Trial (3) not in A .. B then
               Trial (3) := Number'Min (B, Number'Max (A, 0));
               if Hi > 2**63-1 and A /= B then Trial (3) := Trial (3) + 1; end if;
            end if;
            Emit (Trial);
         end if;
      end Mutate;
   begin
      Status := Complete;
      while not Done loop
         TC := Next_Case (R);
         Values (1) := Draw_Integer (TC, Lo, Hi);
         Values (2) := Draw_Integer (TC, Lo, Hi);
         Values (3) := Draw_Integer (TC, Number'Min (Values (1), Values (2)),
                                    Number'Max (Values (1), Values (2)));
         Emit (Values);
         --  Rejections enter the cache but cannot donate a copy.
         if Accepted and Valid >= 10 then
            for I in 1 .. 5 loop
               exit when Done;
               Mutate;
            end loop;
         end if;
      end loop;
   end Generate;
end Hegel.Dependents;
