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
      Fail_Through : Integer := -1; Fail_At : Natural := 0;
      Rule : Predicate := Count_Window)
   is
      R : Runner := Start (Seed, Budget);
      TC : Test_Case;
      Seen : History.Set;
      Donor, Trial : Readings (1 .. Maximum + 1);
      Remaining, Valid, Invalid : Natural := 0;
      Prefix : Natural;
      N, Cap : Size;
      Decision : Verdict;
      Minimum : Size := 0;

      By_Total : constant Boolean := Rule /= Count_Window;
      Upper : constant Integer :=
        (if By_Total and Fail_Through = -1 then Maximum * Maximum else Fail_Through);

      function Judge (X : Natural) return Verdict is
        (if X mod Multiple_Of /= 0 or (Even_Only and X mod 2 /= 0) then Reject
         elsif X in Fail_At .. Upper then Fail else Pass);

      function Subject (Values : Readings) return Natural is
         Total : Natural := 0;
      begin
         if not By_Total then return Values'Length; end if;
         for X of Values loop Total := Total + X; end loop;
         return Total;
      end Subject;

      procedure Reduce (Initial : Readings) is
         Best, Probe : Readings := Initial;
         Empty : constant Readings := [];
         Known : History.Set;
         Remember : constant Boolean := Minimum >= 3;
         Singles : array (Size) of Boolean := [others => False];
         Frequencies : array (Size) of Natural := [others => 0];

         procedure Attempt (Count : Size; Values : Readings; Improved : Boolean := False) is
         begin
            if Remember then Known.Include (Count & Values); end if;
            if Count = 1 and Values'Length = 1 then Singles (Values (1)) := True; end if;
            Observe (Count, Values, Shrink,
                     (if Values'Length < Count then Interrupted else Judge (Subject (Values))), Improved);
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

         procedure Reduce_Nonempty is
            Bound : constant Size := (if Sized then Maximum / Minimum else Maximum);
            Start_X : constant Size := (if Rule = Total_To_Unit then 2 else 1);
            Base : constant Readings (1 .. Minimum) := [others => Start_X - 1];
            Changed : constant Boolean := Initial (1 .. Minimum) /= Base;
            Tried : array (1 .. Minimum, Size) of Boolean := [others => [others => False]];

            --  Deterministic probes skip previously seen tapes. Random
            --  extensions still run even if they reproduce a known tape.
            procedure Try_New (Count : Size; Values : Readings; Improved : Boolean := False) is
            begin
               if not Known.Contains (Count & Values) then
                  Attempt (Count, Values, Improved);
               end if;
            end Try_New;

            procedure Reduce_Many is
               Current : Readings := Initial (1 .. Minimum);
               Values : Readings (1 .. Minimum);
               High_Bit : Positive := 1;
               K : Size;
               Bumps : constant Readings := [2, 4, 3, 7, 8, Bound];

               procedure Lower_Count (Length : Positive) is
               begin
                  Values := Current;
                  for X of Values loop
                     if X = Minimum then X := Length; end if;
                  end loop;
                  Try_New (Length, Values (1 .. Length));
               end Lower_Count;
            begin
               for I in Current'Range loop
                  Values := Current;
                  Values (I) := 0;
                  Try_New (Minimum, Values);
               end loop;

               --  Visit equal choices in order of first occurrence. The
               --  count itself is the first choice and can share a value.
               loop
                  Frequencies := [others => 0];
                  for X of Current loop Frequencies (X) := Frequencies (X) + 1; end loop;
                  if Frequencies (Minimum) > 0 then
                     Lower_Count (Minimum / 2);
                     Lower_Count (Minimum - 2);
                     Lower_Count (Minimum - 1);
                  end if;
                  declare
                     Before : constant Readings := Current;
                     Order : constant Readings := Minimum & Current;
                  begin
                     for X of Order loop
                        if X /= 0 and Frequencies (X) >= 2 then
                           for V of Current loop
                              if V = X then V := 0; end if;
                           end loop;
                           Frequencies (X) := 0;
                           Try_New (Minimum, Current, True);
                        end if;
                     end loop;
                     exit when Before = Current;
                  end;
               end loop;
               for I in Current'Range loop
                  Current (I) := 0;
                  Try_New (Minimum, Current, True);
               end loop;

               --  A matching longer tape predicts an interrupted read.
               for I in Integer'Max (1, Minimum - 8) .. Minimum - 1 loop
                  declare
                     Prefix : constant Readings := (Minimum - 1) & Base (1 .. I);
                  begin
                     if not (for some Tape of Known =>
                               Tape'Length >= Prefix'Length and then Tape (1 .. Prefix'Length) = Prefix)
                     then
                        Try_New (Minimum - 1, Base (1 .. I));
                     end if;
                  end;
               end loop;
               while High_Bit * 2 <= Minimum loop High_Bit := High_Bit * 2; end loop;
               declare
                  Lengths : constant Readings :=
                    [1, Minimum - High_Bit, Minimum / 2, Minimum / 3, Minimum / 5,
                     Minimum / 7, Minimum / 10, Minimum - 2, Minimum - 1];
               begin
                  for Length of Lengths loop
                     if Length > 0 then Try_New (Length, Base (1 .. Length)); end if;
                  end loop;
               end;
               --  First delete a suffix, then transfer the removed count
               --  into one of the surviving positions.
               for I in 0 .. Natural'Min (8, Minimum) - 1 loop
                  K := Minimum / 2;
                  while K < Minimum loop
                     Values := Base;
                     if I = 0 then
                        Try_New (K, Values (1 .. K));
                     elsif I <= K and Minimum - K <= Bound then
                        Values (I) := Minimum - K;
                        Try_New (K, Values (1 .. K));
                     end if;
                     K := Natural'Max (K + 1, (Minimum + K) / 2);
                  end loop;
               end loop;
               for I in 1 .. Natural'Min (Minimum, 4) - 1 loop
                  for X of Bumps loop
                     if X <= Bound then
                        Values := Base;
                        Values (I) := X;
                        Try_New (Minimum - 1, Values (1 .. Minimum - 1));
                     end if;
                  end loop;
               end loop;
            end Reduce_Many;

            procedure Shorter (X : Size) is
            begin
               if X <= Bound and not Singles (X) then Attempt (1, [X]); end if;
            end Shorter;

            procedure Element (I : Positive; X : Size; With_Child : Boolean) is
               Values : Readings := Base;
            begin
               Values (I) := X;
               if Minimum >= 3 then
                  if Known.Contains (Minimum & Values) then return; end if;
               elsif Tried (I, X) then return;
               end if;
               Tried (I, X) := True;
               if With_Child then Extend (Minimum, Values); else Attempt (Minimum, Values); end if;
            end Element;

            First : constant Size := Initial (1);
         begin
            Attempt (0, Empty);
            if Remember then Known.Include (N & Initial); end if;
            for Length in 1 .. Minimum - 1 loop
               Attempt (Length, Initial (1 .. Length));
               for Retry in 1 .. 3 loop Extend (Length); end loop;
            end loop;
            if N > Minimum then Attempt (Minimum, Initial (1 .. Minimum), True); end if;
            if Minimum >= 3 then
               Reduce_Many;
            elsif Minimum = 1 then
               if First > 0 then Attempt (1, [0]); end if;
               if Rule = Total_To_Unit and First > 1 then
                  if First /= N then
                     for Retry in 1 .. 2 loop Attempt (First, Empty); end loop;
                  end if;
                  Attempt (1, [1], True);
               end if;
            else
               declare
                  Second : constant Size := Initial (2);
                  Candidates : constant Readings := [0, 1, 2, 4, 3, 7, 8, Bound];
               begin
                  if First /= 0 then Attempt (2, [0, Second]); end if;
                  if Second /= 0 then Attempt (2, [First, 0]); end if;
                  if First = 2 then Shorter (1); end if;
                  if First /= 0 and Second /= 0 then Attempt (2, Base, True); end if;
                  for X of Candidates loop Shorter (X); end loop;
               end;
            end if;

            --  These single-position alternatives were just visited.
            for I in 1 .. Minimum loop Tried (I, Initial (I)) := True; end loop;
            for Sweep in 1 .. (if Changed then 2 else 1) loop
               if Maximum > Minimum then Extend (Minimum + 1, Base); end if;
               if Maximum > Minimum + 1 then Extend (Maximum, Base); end if;
               for I in 1 .. Minimum loop
                  if Start_X <= Bound then Element (I, Start_X, True); end if;
                  Element (I, Bound, True);
               end loop;
               for Repeat in 1 .. 6 loop
                  for Delta_Size in 1 .. 5 loop
                     declare
                        K : constant Positive := Minimum + Delta_Size;
                        Short : constant Integer := Minimum - Delta_Size;
                     begin
                        if K <= Maximum then
                           if K /= Minimum + 1 and K /= Maximum and (K /= N or Changed) then
                              Attempt (K, Base);
                           end if;
                           if Sized and Maximum / K /= Bound then
                              for Retry in 1 .. 5 loop Extend (K, Extra => Minimum); end loop;
                           end if;
                        end if;
                        if Minimum >= 3 and Short > 0 then Try_New (Short, Base (1 .. Short)); end if;
                     end;
                  end loop;
                  for I in 1 .. Minimum loop
                     for X in Start_X .. Natural'Min (Start_X + 4, Bound) loop Element (I, X, False); end loop;
                  end loop;
               end loop;
            end loop;
            Observe (Minimum, Base, Final, Fail, False);
         end Reduce_Nonempty;
      begin
         for Repeat in 1 .. 5 loop
            Observe (N, Initial, Unreported, Fail, False);
         end loop;
         if Minimum > 0 then
            Reduce_Nonempty;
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
      if Rule = Total_To_Empty then
         if Fail_At /= 0 then raise Constraint_Error; end if;
      elsif Rule = Total_To_Unit then
         if Fail_At /= 1 or Maximum not in 1 .. 10 or Even_Only or Multiple_Of /= 1 then
            raise Constraint_Error;
         end if;
         Minimum := 1;
      elsif By_Total then
         if Maximum not in 1 .. 10 or Budget > 24 then raise Constraint_Error; end if;
      else
         --  A failure window can be empty after filtering. In that case
         --  only the ordinary generation and health checks apply.
         for K in 0 .. Maximum loop
            if Judge (K) = Fail then
               Minimum := K;
               if K > 0 and Maximum > 10 then raise Constraint_Error; end if;
               exit;
            end if;
         end loop;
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
         declare
            Values : constant Readings (1 .. N) := Trial (2 .. N + 1);
         begin
            Decision := Judge (Subject (Values));
            if Rule = Total_To_Unit and then Decision = Fail and then Values (1) = 0 then
               raise Constraint_Error;
            end if;
            Observe (N, Values, Generating, Decision, False);
            if Decision = Fail then
               if Rule = Total_Without_Shrinking then
                  for Repeat in 1 .. 4 loop
                     Observe (N, Values, Unreported, Fail, False);
                  end loop;
                  Observe (N, Values, Final, Fail, False);
               else
                  Reduce (Values);
               end if;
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
