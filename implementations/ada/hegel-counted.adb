with Ada.Containers.Indefinite_Ordered_Sets;

package body Hegel.Counted is
   use type Seed_Type;
   package History is new Ada.Containers.Indefinite_Ordered_Sets (Readings);

   procedure Generate
     (Seed : Seed_Type; Budget : Positive; Maximum : Size; Sized : Boolean;
      Visit : not null access procedure (Values : Readings; Accepted : Boolean);
      Result : out Status; Multiple_Of : Positive := 1;
      Even_Only : Boolean := False; Suppress_Filter : Boolean := False)
   is
      R : Runner := Start (Seed, Budget);
      TC : Test_Case;
      Seen : History.Set;
      Donor, Trial : Readings (1 .. Maximum + 1);
      Remaining, Valid, Invalid : Natural := 0;
      Prefix : Natural;
      N, Cap : Size;
      Accepted : Boolean;

      procedure Propose is
         --  Each integer has a generator span and a primitive span.
         Group : constant Natural := Index_Of (R.S, 2);
         pragma Unreferenced (Group);
         Width : constant Positive := Donor (1) + 1;
         I : constant Positive := Index_Of (R.S, Width) + 1;
         J : Positive := Index_Of (R.S, Width - 1) + 1;
      begin
         if J >= I then J := J + 1; end if;
         if Sized and Width > 2 and (I = 1 or J = 1) then
            return;  --  The count and the readings have different domains.
         end if;
         Trial (1 .. Width) := Donor (1 .. Width);
         if Word (R.S) >= 2**63 then
            Trial (Positive'Max (I, J)) := Trial (Positive'Min (I, J));
         else
            Trial (Positive'Min (I, J)) := Trial (Positive'Max (I, J));
         end if;
         --  Compare the entire proposal before adapting to the new count.
         if not Seen.Contains (Trial (1 .. Width)) then Prefix := Width; end if;
      end Propose;
   begin
      Result := Complete;
      while Valid < Budget loop
         Prefix := 0;
         while Remaining > 0 and Prefix = 0 loop
            Remaining := Remaining - 1;
            Propose;
         end loop;
         TC := Next_Case (R);
         if Prefix = 0 then
            Trial (1) := Size (Draw_Integer (TC, 0, Number (Maximum)));
         end if;
         N := Trial (1);
         Cap := (if Sized and N > 0 then Maximum / N else Maximum);
         for I in 2 .. N + 1 loop
            if I > Prefix then
               Trial (I) := Size (Draw_Integer (TC, 0, Number (Cap)));
            elsif Trial (I) > Cap then
               Trial (I) := 1;  --  First neighbour of zero.
            end if;
         end loop;
         Seen.Include (Trial (1 .. N + 1));
         Accepted := N mod Multiple_Of = 0 and (not Even_Only or N mod 2 = 0);
         declare
            Values : constant Readings (1 .. N) := Trial (2 .. N + 1);
         begin
            Visit (Values, Accepted);
         end;
         if Accepted then
            Valid := Valid + 1;
            if Prefix = 0 and Valid >= 10 and N > 0 then
               Donor (1 .. N + 1) := Trial (1 .. N + 1);
               Remaining := 5;
            end if;
         else
            Invalid := Invalid + 1;
            if Invalid >= 50 and Valid < 10 and not Suppress_Filter then
               Result := Too_Many_Filters;
               return;
            elsif Invalid > 458 + 100 * Valid then
               if Valid = 0 then Result := Unsatisfiable; end if;
               return;
            end if;
         end if;
      end loop;
   end Generate;
end Hegel.Counted;
