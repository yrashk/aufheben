with Ada.Containers.Indefinite_Ordered_Sets;

package body Hegel.Counted is
   use type Seed_Type;
   package History is new Ada.Containers.Indefinite_Ordered_Sets (Readings);

   procedure Run
     (Seed : Seed_Type; Budget : Positive; Maximum : Size; Sized : Boolean;
      Observe : not null access procedure
        (Count : Size; Values : Readings; Stage : Phase; Outcome : Verdict; Improved : Boolean);
      Result : out Status; Multiple_Of : Positive := 1;
      Even_Only : Boolean := False; Suppress_Filter : Boolean := False;
      Fail_Through : Integer := -1; Fail_At : Natural := 0)
   is
      R : Runner := Start (Seed, Budget);
      TC : Test_Case;
      Seen : History.Set;
      Donor, Trial : Readings (1 .. Maximum + 1);
      Remaining, Valid, Invalid : Natural := 0;
      Prefix : Natural;
      N, Cap : Size;
      Decision : Verdict;

      function Judge (Count : Size) return Verdict is
        (if Count mod Multiple_Of /= 0 or (Even_Only and Count mod 2 /= 0) then Reject
         elsif Count in Fail_At .. Fail_Through then Fail else Pass);

      procedure Reduce (Initial : Readings) is
         Best, Probe : Readings := Initial;
         Empty : constant Readings := [];
         Frequencies : array (Size) of Natural := [others => 0];

         procedure Attempt (Count : Size; Values : Readings; Improved : Boolean := False) is
         begin
            Observe (Count, Values, Shrink,
                     (if Values'Length < Count then Interrupted else Judge (Count)), Improved);
         end Attempt;

         procedure Extend (Count : Positive; Kept : Readings := []; Extra : Positive := 16) is
            --  Even a complete prefix consumes a child when extension is enabled.
            Child : Test_Case := Next_Case (R);
            Limit : constant Number := Number (if Sized then Maximum / Count else Maximum);
            Values : Readings (1 .. Positive'Min (Kept'Length + Extra, Count));
         begin
            Values (1 .. Kept'Length) := Kept;
            for I in Kept'Length + 1 .. Values'Last loop
               Values (I) := Size (Draw_Integer (Child, 0, Limit));
            end loop;
            Attempt (Count, Values);
         end Extend;

         procedure Reduce_One is
            First : constant Size := Initial (1);
            Tried : array (Size) of Boolean := [others => False];

            procedure Element (X : Size; With_Child : Boolean) is
            begin
               if Tried (X) then return; end if;
               Tried (X) := True;
               if With_Child then Extend (1, [X]); else Attempt (1, [X]); end if;
            end Element;
         begin
            Attempt (0, Empty);
            if N > 1 then Attempt (1, [First], True); end if;
            if First > 0 then Attempt (1, [0]); end if;
            Tried (First) := True;
            for Sweep in 1 .. (if First = 0 then 1 else 2) loop
               if Maximum >= 2 then Extend (2, [0]); end if;
               if Maximum > 2 then Extend (Maximum, [0]); end if;
               Element (1, True);
               Element (Maximum, True);
               for Repeat in 1 .. 6 loop
                  for K in 2 .. Natural'Min (6, Maximum) loop
                     if K /= 2 and K /= Maximum and (K /= N or First /= 0) then
                        Attempt (K, [0]);
                     end if;
                     if Sized then
                        --  The changed bound triggers five one-reading repairs.
                        for Retry in 1 .. 5 loop Extend (K, Extra => 1); end loop;
                     end if;
                  end loop;
                  for X in 1 .. Natural'Min (5, Maximum) loop Element (X, False); end loop;
               end loop;
            end loop;
            Observe (1, [0], Final, Fail, False);
         end Reduce_One;
      begin
         for Repeat in 1 .. 5 loop
            Observe (N, Initial, Unreported, Fail, False);
         end loop;
         if Fail_At = 1 then
            Reduce_One;
            return;
         end if;
         if N in 1 .. 10 then
            Attempt (0, Empty);
         elsif N > 10 then
            for I in Initial'Range loop
               Frequencies (Initial (I)) := Frequencies (Initial (I)) + 1;
               if Initial (I) in 1 .. 10 then
                  Probe (I) := 0;
                  Attempt (N, Probe);
                  Probe (I) := Initial (I);
               end if;
            end loop;
            --  The count itself comes first in the duplicate scan.
            if Frequencies (N) = 0 then
               for X of Initial loop
                  if X > 0 and Frequencies (X) > 1 then
                     for V of Best loop
                        if V = X then V := 0; end if;
                     end loop;
                     Attempt (N, Best, True);
                     Frequencies (X) := 0;
                  end if;
               end loop;
            end if;
            Attempt (0, Empty, True);
         end if;
         for Sweep in 1 .. (if N > 10 then 2 else 1) loop
            if Maximum > 0 then Extend (1); end if;
            if Maximum > 1 then Extend (Maximum); end if;
            for Repeat in 1 .. 6 loop
               for K in 2 .. Natural'Min (Maximum, 6) - 1 loop
                  if K /= N then Attempt (K, Empty); end if;
               end loop;
            end loop;
         end loop;
         Observe (0, Empty, Final, Fail, False);
      end Reduce;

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
      if Fail_At > 1 or else (Fail_At = 1 and then
        (Maximum not in 1 .. 10 or Fail_Through < 1 or Multiple_Of /= 1 or Even_Only))
      then
         raise Constraint_Error;
      end if;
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
         Decision := Judge (N);
         declare
            Values : constant Readings (1 .. N) := Trial (2 .. N + 1);
         begin
            Observe (N, Values, Generating, Decision, False);
            if Decision = Fail then
               Reduce (Values);
               Result := Failed;
               return;
            end if;
         end;
         if Decision = Pass then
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
   end Run;

   procedure Generate
     (Seed : Seed_Type; Budget : Positive; Maximum : Size; Sized : Boolean;
      Visit : not null access procedure (Values : Readings; Accepted : Boolean);
      Result : out Status; Multiple_Of : Positive := 1;
      Even_Only : Boolean := False; Suppress_Filter : Boolean := False)
   is
      procedure Observe
        (Count : Size; Values : Readings; Stage : Phase; Outcome : Verdict; Improved : Boolean)
      is
         pragma Unreferenced (Count, Stage, Improved);
      begin
         Visit (Values, Outcome = Pass);
      end Observe;
   begin
      Run (Seed, Budget, Maximum, Sized, Observe'Access, Result, Multiple_Of, Even_Only, Suppress_Filter);
   end Generate;
end Hegel.Counted;
