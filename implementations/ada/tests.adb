with Scalar_Windows;
with Property_Tests;
with Hegel.Counted;
with Ada.Strings.Unbounded;
with Hegel.Recordings;
with Ada.Numerics.Big_Numbers.Big_Integers;
with Hegel.Products; use Hegel.Products;
with Hegel; use Hegel;
with Hegel.Dependents; use Hegel.Dependents;
with Ada.Text_IO; use Ada.Text_IO;
procedure Tests is
   R : Runner := Start (0, 12);
   TC : Test_Case;
   Values : constant array (1 .. 12) of Number :=
     [-1, -22, -63, -38, -36, -11, -66, -15, -39, -46, -8, -42];
   Count : Natural := 0;
   procedure Visit (T : Triple) is
   begin
      Count := Count + 1;
      pragma Assert (T (3) in Number'Min (T (1), T (2)) .. Number'Max (T (1), T (2)));
      if Count = 11 then pragma Assert (T = [0, 0, 0]); end if;
   end Visit;
   function Stable (C : in out Test_Case) return Boolean is
      First : constant Number := Draw_Integer (C, -2**63, 2**63 - 1);
      Last  : constant Number := Draw_Integer (C, 2**63 - 50, 2**63 + 50);
      Lo    : constant Number := Number'Min (First, Last);
      Hi    : constant Number := Number'Max (First, Last);
   begin
      return Draw_Integer (C, Lo, Hi) in Lo .. Hi;
   end Stable;
   function Only_False (C : in out Test_Case) return Boolean is (not Draw_Boolean (C));
   Result : Outcome;
   procedure Check_Replay is
      use Hegel.Recordings;
      use Ada.Numerics.Big_Numbers.Big_Integers;
      procedure Check_Blob (Value : Integer_Value; Input, Expected : String) is
         Result : constant Recording := Replay_Integer (Input, Value, Value);
      begin
         pragma Assert (Result.Value = Value);
         pragma Assert (Ada.Strings.Unbounded.To_String (Result.Blob) = Expected);
      end Check_Blob;
      procedure Invalid (Blob : String; Lower : Integer_Value := -200) is
      begin
         declare
            Unexpected : constant Recording := Replay_Integer (Blob, Lower, 200);
         begin
            raise Program_Error with To_String (Unexpected.Value);
         end;
      exception
         when Constraint_Error => null;
      end Invalid;
   begin
      pragma Assert (Replay_Integer ("AXicY2QAAi4mIFH/HwACZwGMWA==", -200, 200).Value = -129);
      pragma Assert (Replay_Integer ("AAEAAAAAChUAAAABAAAAAAAAAAAAAAAAAAAAAAAAAAE=",
                                     2**160, 2**161).Value = 2**160 + 1);
      --  A tie stays raw. One extra zero byte makes compression win.
      Check_Blob (2**48, "AXicY2QAAi52BhhgBAAA6AAU", "AAEAAAAACgcAAAAAAAAAAAAB");
      Check_Blob (2**56, "AAEAAAAACggAAAAAAAAAAAAAAQ==", "AXicY2QAAi4OBjhgBAABBwAV");
      --  The code table switches from fixed to dynamic at 48 body bytes.
      Check_Blob (2**288, "AAEAAAAACiUAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAB",
                  "AXicY2QAAi5VBuIAIwAH8AAy");
      Check_Blob (2**296, "AAEAAAAACiYAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQ==",
                  "AXicjcAxAQAAAAFBvwqif0QiODSOThQISwAz");
      --  A negative 1,024-byte recording with repeated markers 999 bytes apart.
      declare
         Saved : constant String := "AXic7dM5DQAACAPAEjZM45qRZyRIID0PJxgWCmQtXkT0z2ne3K/yOg==";
         Result : constant Decimal_Recording := Replay_Decimal (Saved, "-1" & (1 .. 2500 => '0'), "-1");
      begin
         pragma Assert (Ada.Strings.Unbounded.To_String (Result.Blob) = Saved);
      end;
      --  The 4,096-byte body repeats A..K at distance 4,050.
      declare
         Saved : constant String := "AXic7dc5EQAgEATBvZQETfyffyvEIIGUqmkXbbrc9lKIKZfa+phLAAAAAADgFw+jtwNctQcW";
         Result : constant Decimal_Recording := Replay_Decimal (Saved, "0", (1 .. 10_000 => '9'));
      begin
         pragma Assert (Ada.Strings.Unbounded.To_String (Result.Blob) = Saved);
      end;
      Invalid ("AXicY2QAAi4mIFH/HwACZwE=");
      Invalid ("AXicY2QAAi4mIFH/HwACZwGN");
      Invalid ("AXicY2QAAi4mIFH/HwACZwGM", -128);
   end Check_Replay;

   procedure Check_List is
      use Hegel.Recordings;
      use Ada.Strings.Unbounded;
      Saved : constant String := "AXicY2YAAi5GIMEOoTgZuJiAVAMDAAP6ALY=";
      --  F258. A 31-item recording requires a seven-bit header limit.
      Reduced : constant String :=
        "AXicNc4/CoJwFMBxbQnsANEQDY0tXSGi2a2lucGpI9QFwhsoTjo4eAVRjyAeQByd" &
        "VBTUH/7g+/MN78OD9++kyTB0mWLN2EjqAYs9hjoOH9p+lHmHzx7FFz3Vblfo7xhT" &
        "W4MrOhamLf4FPg5YbtESjJeU7whfLprq2mXC9bvExGzG8Y7HM96aBcLiIkw=";
      Flag : constant String := "AAMAAAAACgEAAAAHAAoBAAAACQEB";
      Readings : constant String := "AXicY2YAAi5GIMEEoRghlCIAAlUASQ==";
      Shared : constant List_Recording := Replay_Counted (Readings, 66, True);
      --  The first two values recur near the end of an 8,192-byte body.
      Mixed : constant String :=
        "AXic7dmhDQAhFAPQzwV102BhOkYHgmAAkM/0JRVdoClHxP/NiLytZdumafWPWdudJEmSJEmSJEmSJEleez7+Aal9Kc4=";
      Wide : constant String :=
        "AXic7drBCYAwFETBVQJC7lZnMVZoTd+ENJHDXJbZHt7RkvRzTFr6PPf3XEtV9RIRERERERERERERERERERERERHRvprV3w9D0iR4";
      Too_Long : constant String :=
        "AXic7cWxEQAgCASwh6Ni/4HVNbw0SU+S7UtNtt6SJEmSJEmSJEmS/ukAeS4wJA==";
      Pair : constant List_Recording := Replay_List (Saved, "0", "9", 2);
      Empty : constant List_Recording := Replay_List (Saved, "0", "9", 0);
      Stops : constant String := "AAUAAAABAAAKAQAAAP8BAAAKAQAAAAQBAA==";
      Full : constant String := "AAQAAAAACgEAAAD/AAoBAAAA/wEBAAoBAAAABA==";
      Two : constant String := "AAUAAAABAQAKAQAAAP8BAQAKAQAAAAQBAA==";
      procedure Invalid (Tape, Hi : String; N : List_Size; Limit : List_Size := 0) is
      begin
         declare
            Unexpected : constant List_Recording :=
              (if Limit = 0 then Replay_List (Tape, "0", Hi, N)
               else Replay_List (Tape, "-9", Hi, N, Limit));
         begin
            raise Program_Error with "accepted invalid list: " & To_String (Unexpected.Blob);
         end;
      exception
         when Constraint_Error => null;
      end Invalid;
   begin
      pragma Assert (Shared.Size = 3 and Shared.Values (1) = "2" and
                     Shared.Values (2) = "1" and Shared.Values (3) = "33");
      pragma Assert (Counted_Total (Replay_Counted
        ("AXicY2YAAi5GIMHEwMUCpP7//1+PYAEAOQcHJQ==", Natural'Last, False)) = 4_294_967_294);
      pragma Assert (Counted_Total (Shared) = 34);
      pragma Assert (Counted_Fails (Shared, 34, 34, Multiple_Of => 17, By_Total => True));
      pragma Assert (not Counted_Fails (Shared, 34, 34));
      pragma Assert (not Counted_Fails (Shared, 0, 33, By_Total => True));
      begin
         if Counted_Fails (Shared, 35, Multiple_Of => 3, By_Total => True) then null; end if;
         raise Program_Error with "accepted filtered total";
      exception
         when Constraint_Error => null;
      end;
      pragma Assert (Counted_Total (Replay_Counted ("AAEAAAAACgEAAAAA", 4, False)) = 0);
      pragma Assert (Replay_Counted (Readings, 65, False).Blob = Shared.Blob);
      begin
         raise Program_Error with "accepted excluded reading: " &
           To_String (Replay_Counted (Readings, 65, True).Blob);
      exception
         when Constraint_Error => null;
      end;
      declare
         Long_List : constant List_Recording := Replay_Counted (Mixed, 12_346, False);
      begin
         pragma Assert (Long_List.Size = 1_025 and Long_List.Values (1) = "1024");
         pragma Assert (Long_List.Values (2) = "12345" and Long_List.Values (1_025) = "12346");
         pragma Assert (Long_List.Blob = Mixed);
         pragma Assert (Replay_Counted (Wide, Natural'Last, False).Blob = Wide);
      end;
      begin
         raise Program_Error with "accepted 1025 readings: " &
           To_String (Replay_Counted (Too_Long, Natural'Last, False).Blob);
      exception
         when Constraint_Error => null;
      end;
      pragma Assert (Pair.Values (1) = "7" and Pair.Values (2) = "9");
      pragma Assert (Pair.Blob = "AAIAAAAACgEAAAAHAAoBAAAACQ==");
      pragma Assert (Replay_List (Flag, "0", "9", 2).Blob = Pair.Blob);
      pragma Assert (Empty.Blob = "AAAAAAA=");
      pragma Assert (Replay_List (Saved, "0", "128", 3).Blob = Saved);
      pragma Assert (Replay_List (Reduced, "-32768", "32767", 31).Blob = Reduced);
      Invalid (Flag, "128", 3);
      Invalid (Saved, "127", 3);
      Invalid (To_String (Pair.Blob), "128", 3);

      --  The same saved false marker is ordinary at one, forced at two.
      pragma Assert (Replay_List (Stops, "-9", "9", 0, 3).Blob = "AAEAAAABAA==");
      pragma Assert (Replay_List (Stops, "-9", "9", 1, 3).Blob = "AAMAAAABAQAKAQAAAP8BAA==");
      pragma Assert (Replay_List (Stops, "-9", "9", 2, 3).Blob = Two);
      --  The required first marker has integer kind. No forced final
      --  stop was recorded. The normalized result restores both flags.
      pragma Assert (Replay_List (Full, "-9", "9", 1, 2).Blob = Two);
      Invalid ("AAIAAAAACgEAAAD/AAoBAAAA/w==", "9", 1, 2);    -- missing decision
      Invalid ("AAMAAAAACgEAAAD/AAoBAAAA/wAKAQAAAAQ=", "9", 1, 2); -- wrong kind
      Invalid ("AAMAAAABAAAKAQAAAP8BAQ==", "9", 1, 2);        -- missing element
      Invalid (Full, "3", 1, 2);
   end Check_List;
   procedure Check_Empty_Minimum is
      use Hegel.Counted;
      Result : Status;
      Calls, Successes, Cut_Short, Retried, Extended : Natural := 0;
      procedure Observe
        (N : Hegel.Counted.Size; Values : Readings; Stage : Phase;
         Decision : Verdict; Improved : Boolean)
      is
      begin
         Calls := Calls + 1;
         if Stage = Generating then
            pragma Assert (N = 14 and Values'Length = N and Decision = Fail);
         elsif Stage = Unreported then
            Retried := Retried + 1;
         elsif Stage = Final then
            pragma Assert (N = 0 and Values'Length = 0 and Decision = Fail);
         elsif Decision = Interrupted then
            Cut_Short := Cut_Short + 1;
            if N = 17 then
               Extended := Extended + 1;
               pragma Assert (Values'Length = 16);
            else
               pragma Assert (Values'Length = 0);
            end if;
         end if;
         if Improved then
            Successes := Successes + 1;
            pragma Assert (Stage = Shrink and (N = 14 or N = 0));
            pragma Assert (for all X of Values => X = 0);
         end if;
      end Observe;
   begin
      Hegel.Counted.Run (0, 1, 17, True, Observe'Access, Result, Fail_Through => 17);
      pragma Assert (Result = Failed and Calls = 69 and Retried = 5);
      pragma Assert (Cut_Short = 50 and Extended = 2 and Successes = 2);
      pragma Assert (Ada.Strings.Unbounded.To_String (Hegel.Recordings.Save_Small (0)) =
                     "AAEAAAAACgEAAAAA");
   end Check_Empty_Minimum;

   procedure Check_One_Minimum is
      use Hegel.Counted;
      Result : Status;
      Calls, Successes, Cut_Short : Natural;
      procedure Observe
        (N : Hegel.Counted.Size; Values : Readings; Stage : Phase;
         Decision : Verdict; Improved : Boolean)
      is
      begin
         Calls := Calls + 1;
         if Stage = Final then
            pragma Assert (N = 1 and Values = [0] and Decision = Fail);
         elsif Decision = Interrupted then
            Cut_Short := Cut_Short + 1;
            pragma Assert (N > 1 and Values'Length = 1);
         elsif N = 0 then
            pragma Assert (Decision = Pass);
         end if;
         if Improved then
            Successes := Successes + 1;
            pragma Assert (Stage = Shrink and N = 1);
         end if;
      end Observe;
      Saved : constant String := Ada.Strings.Unbounded.To_String (Hegel.Recordings.Save_Small ([1, 0]));
   begin
      for Sized in Boolean loop
         Calls := 0;
         Successes := 0;
         Cut_Short := 0;
         Hegel.Counted.Run (0, 1, 4, Sized, Observe'Access, Result, Fail_Through => 4, Fail_At => 1);
         pragma Assert (Result = Failed and Successes = 1);
         pragma Assert (Calls = (if Sized then 105 else 29));
         pragma Assert (Cut_Short = (if Sized then 90 else 12));
      end loop;
      pragma Assert (Saved = "AAIAAAAACgEAAAABAAoBAAAAAA==");
      pragma Assert (Hegel.Recordings.Replay_Counted (Saved, 4, True).Size = 2);
   end Check_One_Minimum;

   procedure Check_Filtered_Minimum is
      use Hegel.Counted;
      Result : Status;
      Calls, Rejected, Cut_Short : Natural := 0;
      Saved : constant String := Ada.Strings.Unbounded.To_String (Hegel.Recordings.Save_Small ([2, 0, 0]));
      procedure Observe
        (N : Hegel.Counted.Size; Values : Readings; Stage : Phase;
         Decision : Verdict; Improved : Boolean)
      is
      begin
         Calls := Calls + 1;
         if Stage = Final then
            pragma Assert (N = 2 and Values = [0, 0] and Decision = Fail);
         elsif Decision = Interrupted then
            Cut_Short := Cut_Short + 1;
            pragma Assert (N > 2 and Values'Length = 2);
         elsif Decision = Reject then
            Rejected := Rejected + 1;
         end if;
         if Improved then pragma Assert (Stage = Shrink and N = 2); end if;
      end Observe;
   begin
      Hegel.Counted.Run (0, 12, 4, True, Observe'Access, Result,
                         Multiple_Of => 2, Fail_At => 1, Fail_Through => 2);
      pragma Assert (Result = Failed and Calls = 151 and Rejected = 13 and Cut_Short = 120);
      pragma Assert (Saved = "AXicY2YAAi5GIMEEoaA8BgACLAAn");
      pragma Assert (Hegel.Recordings.Replay_Counted (Saved, 4, True).Size = 3);

      --  No multiple of three is in the failure window.
      Calls := 0;
      Rejected := 0;
      Hegel.Counted.Run (0, 12, 4, True, Observe'Access, Result,
                         Multiple_Of => 3, Fail_At => 1, Fail_Through => 2);
      pragma Assert (Result = Complete and Calls = 29 and Rejected = 17);
   end Check_Filtered_Minimum;

   procedure Check_Exact_Ten is
      use Hegel.Counted;
      Result : Status;
      Calls, Improvements, Cut_Short : Natural := 0;
      Saved : constant String := Ada.Strings.Unbounded.To_String
        (Hegel.Recordings.Save_Small ([10, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]));
      procedure Observe
        (N : Hegel.Counted.Size; Values : Readings; Stage : Phase;
         Decision : Verdict; Improved : Boolean)
      is
      begin
         Calls := Calls + 1;
         if Stage = Final then
            pragma Assert (N = 10 and Values = [1 .. 10 => 0] and Decision = Fail);
         elsif Decision = Interrupted then
            Cut_Short := Cut_Short + 1;
            pragma Assert (N = 9 and Values'Length < N);
         elsif Improved then
            Improvements := Improvements + 1;
            pragma Assert (N = 10 and Decision = Fail);
            if Improvements = 1 then
               --  Both readings of ten disappear, while the count stays ten.
               pragma Assert (Values = [0, 6, 1, 2, 9, 9, 3, 8, 0, 8]);
            end if;
         end if;
      end Observe;
   begin
      Hegel.Counted.Run (0, 20, 10, False, Observe'Access, Result,
                         Multiple_Of => 2, Fail_At => 10, Fail_Through => 10);
      pragma Assert (Result = Failed and Calls = 196 and Improvements = 7 and Cut_Short = 7);
      pragma Assert (Saved = "AXicpcUxEQAADMJAuhb/foFDAhnyhPvLCkYEGegAjw==");
      pragma Assert (Hegel.Recordings.Replay_Counted (Saved, 10, False).Size = 11);
   end Check_Exact_Ten;

   procedure Check_Generated_Total is
      use Hegel.Counted;
      Result : Status;
      Calls : Natural := 0;
      Shared, Reducing, Unit_Sum : Boolean := False;
      procedure Observe
        (N : Hegel.Counted.Size; Values : Readings; Stage : Phase;
         Decision : Verdict; Improved : Boolean)
      is
      begin
         Calls := Calls + 1;
         if Unit_Sum then
            if Stage = Final then pragma Assert (Values = [1] and Decision = Fail); end if;
            return;
         end if;
         if Reducing then
            if Stage = Final then pragma Assert (N = 0 and Decision = Fail); end if;
            if Stage = Generating then pragma Assert (Values = [7, 3, 3]); end if;
            return;
         end if;
         pragma Assert (N = 3 and not Improved);
         if Shared then
            pragma Assert (Stage = Generating and Decision = Pass);
         else
            pragma Assert (Values = [7, 3, 3] and Decision = Fail);
            pragma Assert (Stage = (case Calls is when 1 => Generating, when 2 .. 5 => Unreported,
                                    when others => Final));
         end if;
      end Observe;
   begin
      Hegel.Counted.Run (275, 1, 10, Shared, Observe'Access, Result, Multiple_Of => 13,
                         Fail_At => 13, Rule => Total_Without_Shrinking);
      pragma Assert (Result = Failed and Calls = 6);
      Calls := 0;
      Shared := True;
      Hegel.Counted.Run (275, 1, 10, Shared, Observe'Access, Result,
                         Fail_At => 13, Rule => Total_Without_Shrinking);
      pragma Assert (Result = Complete and Calls = 1);
      Reducing := True;
      Hegel.Counted.Run (275, 1, 10, False, Observe'Access, Result, Multiple_Of => 13,
                         Fail_At => 0, Rule => Total_To_Empty);
      pragma Assert (Result = Failed and Calls > 7);
      Unit_Sum := True;
      Hegel.Counted.Run (38, 1, 10, False, Observe'Access, Result, Fail_At => 1, Rule => Total_To_Unit);
      pragma Assert (Result = Failed);
      Hegel.Counted.Run (275, 1, 10, False, Observe'Access, Result, Fail_At => 1, Rule => Total_To_Unit);
      pragma Assert (Result = Failed);
   end Check_Generated_Total;

   procedure Check_Counted is
      use Hegel.Counted;
      Result : Status;
      Calls, Passed_Count : Natural := 0;
      procedure Longer (Values : Readings; Accepted : Boolean) is
      begin
         Calls := Calls + 1;
         pragma Assert (Accepted);
         if Calls = 10 then pragma Assert (Values = [4]); end if;
         if Calls = 11 then pragma Assert (Values = [1, 0, 1, 0]); end if;
      end Longer;
      procedure Shorter (Values : Readings; Accepted : Boolean) is
      begin
         Calls := Calls + 1;
         pragma Assert (Accepted);
         if Calls = 10 then pragma Assert (Values = [2, 1]); end if;
         if Calls = 11 then pragma Assert (Values = [2]); end if;
      end Shorter;
      procedure Filtered (Values : Readings; Accepted : Boolean) is
      begin
         Calls := Calls + 1;
         pragma Assert (Accepted = (Values'Length mod 2 = 0));
         if Accepted then Passed_Count := Passed_Count + 1; end if;
      end Filtered;
   begin
      Hegel.Counted.Generate (12, 11, 6, True, Longer'Access, Result);
      pragma Assert (Calls = 11 and Result = Complete);
      Calls := 0;
      Hegel.Counted.Generate (16, 11, 6, False, Shorter'Access, Result);
      pragma Assert (Calls = 11 and Result = Complete);
      Calls := 0;
      Hegel.Counted.Generate (42, 4, 6, True, Filtered'Access, Result, Multiple_Of => 2);
      pragma Assert (Calls = 10 and Passed_Count = 4 and Result = Complete);
   end Check_Counted;
begin
   Property_Tests;
   Check_Counted;
   Check_Empty_Minimum;
   Check_One_Minimum;
   Check_Filtered_Minimum;
   Check_Exact_Ten;
   Check_Generated_Total;
   Check_Replay;
   Check_List;
   for V of Values loop
      TC := Next_Case (R);
      pragma Assert (Draw_Integer (TC, -100, -1) = V);
   end loop;
   --  Forced endpoints consume no words. The adjacent interior choices
   --  enclose the decision cut for this seed's first random word.
   R := Start (1464091, 1);
   TC := Next_Case (R);
   declare
      Other : Test_Case := TC;
      Below : constant Long_Float := 0.17378238329117288;
      Above : constant Long_Float := Long_Float'Adjacent (Below, 1.0);
   begin
      pragma Assert (not Draw_Boolean (TC, 0.0));
      pragma Assert (Draw_Boolean (TC, 1.0));
      pragma Assert (not Draw_Boolean (TC, Below));
      pragma Assert (Draw_Boolean (Other, Above));
      pragma Assert (Draw_Integer (TC, -100, 100) = Draw_Integer (Other, -100, 100));
   end;
   --  Adding a subnormal probability consumes a word even though its
   --  threshold is zero. Seed 3 makes that extra step observable.
   R := Start (3, 1);
   TC := Next_Case (R);
   declare
      Tiny : constant Long_Float := Long_Float'Adjacent (0.0, 1.0);
      Plain : Test_Case := TC;
   begin
      pragma Assert (not Draw_Boolean (Plain));
      pragma Assert (not Draw_Boolean (TC, Tiny));
      pragma Assert (Draw_Boolean (TC, 1.0));
      pragma Assert (not Draw_Boolean (TC, 0.0));
      pragma Assert (Draw_Boolean (TC) and Draw_Boolean (Plain));
   end;
   R := Start (0, 1);
   TC := Next_Case (R);
   pragma Assert (Draw_Integer (TC, 1, 1) = 1);
   pragma Assert (Draw_Integer (TC, -100, -1) = -22);
   R := Start (15755400392279383411, 11);
   Generate (R, 0, 1, 11, Visit'Access);
   pragma Assert (Count = 11);
   declare
      Calls, Valid : Natural := 0;
      Status : Termination;
      Divisor : Number := 2;
      function Filter (T : Triple) return Boolean is
      begin
         Calls := Calls + 1;
         if T (3) rem Divisor /= 0 then return False; end if;
         Valid := Valid + 1;
         return True;
      end Filter;
   begin
      R := Start (7, 1);
      Generate (R, -1, 0, 1, Filter'Access, Status);
      pragma Assert (Status = Complete and Calls = 2 and Valid = 1);
      Divisor := 3;
      Calls := 0;
      Valid := 0;
      R := Start (0, 11);
      Generate (R, 1, 2, 11, Filter'Access, Status);
      pragma Assert (Status = Too_Many_Filters and Calls = 50 and Valid = 0);
      Calls := 0;
      R := Start (0, 11);
      Generate (R, 1, 2, 11, Filter'Access, Status, Suppress_Filter => True);
      pragma Assert (Status = Unsatisfiable and Calls = 459 and Valid = 0);
      Divisor := 10_000;
      Calls := 0;
      R := Start (0, 11);
      Generate (R, 1, 10_000, 11, Filter'Access, Status, Suppress_Filter => True);
      pragma Assert (Status = Complete and Calls = 560 and Valid = 1);
   end;
   --  Copying a whole pair tests the first probability for compatibility
   --  and restores the destination's forced second flag during execution.
   declare
      Calls : Natural := 0;
      Expected : constant array (10 .. 16) of String (1 .. 4) :=
        ["0001", "0001", "0001", "0001", "0011", "1001", "1011"];
      procedure Record_Flags (T : Flags) is
      begin
         Calls := Calls+1;
         pragma Assert (not T (2) and T (4));
         if Calls >= 10 then
            for K in T'Range loop
               pragma Assert (T (K) = (Expected (Calls) (K) = '1'));
            end loop;
         end if;
      end Record_Flags;
   begin
      R := Start (0, 16);
      Generate (R, "[[?,?],[?,?]]", [0.5, 0.0, 0.5, 1.0], 16, Record_Flags'Access);
      pragma Assert (Calls = 16);
   end;
   declare
      Calls : Natural := 0;
      procedure Mixed (T : Choices) is
      begin
         Calls := Calls+1;
         pragma Assert (T (2) in 33 .. 36 and T (5) in -68 .. -65);
         if Calls = 10 then pragma Assert (T = [0, 35, 1, 1, -67, 0]); end if;
         if Calls = 11 then pragma Assert (T = [0, 35, 1, 0, -66, 1]); end if;
      end Mixed;
   begin
      R := Start (1467011, 11);
      Generate_Product
        (R, "[[?,[#,?]],[?,[#,?]]]",
         [(True, 0.5), (False, 33, 36), (True, 0.5),
          (True, 0.5), (False, -68, -65), (True, 0.5)],
         11, Mixed'Access);
      pragma Assert (Calls = 11);
   end;
   declare
      Calls : Natural := 0;
      procedure Mapped (T : Choices) is
      begin
         Calls := Calls + 1;
         if Calls = 10 then pragma Assert (T = [7, 3, -5, -8]); end if;
         if Calls = 11 then pragma Assert (T = [7, 3, 3, -8]); end if;
         if Calls = 12 then pragma Assert (T = [7, 3, -5, -5]); end if;
      end Mapped;
   begin
      R := Start (42, 12);
      Generate_Product (R, "[@,#,@,@]", [1 .. 4 => (False, -8, 8)], 12, Mapped'Access);
      pragma Assert (Calls = 12);
   end;
   --  Cross the signed 64-bit boundary, exercise the inverse CDF,
   --  then a uniform draw with more than 64 bits of interval width.
   R := Start (42, 4);
   for I in 1 .. 2 loop TC := Next_Case (R); end loop;
   pragma Assert (Draw_Integer (TC, -2**63-100, -2**63+100) = -2**63-15);
   R := Start (42, 4);
   for I in 1 .. 2 loop TC := Next_Case (R); end loop;
   pragma Assert (Draw_Integer (TC, 2**80-2**64, 2**80-1) =
                    1_208_911_870_970_047_850_610_688);
   R := Start (42, 4);
   for I in 1 .. 2 loop TC := Next_Case (R); end loop;
   pragma Assert (Draw_Integer (TC, Number'First, Number'First+2**73) =
                    -170_141_183_460_469_227_707_849_181_501_738_376_579);
   --  The system expm1 can shift this inverse-CDF draw by one.
   R := Start (16633418754874828798, 64);
   for I in 1 .. 39 loop
      TC := Next_Case (R);
   end loop;
   pragma Assert (Draw_Integer (TC, -2**57, -2**51) = -3186543074237674);
   Check (123, 512, Stable'Access, Result);
   pragma Assert (Result = Passed);
   Check (0, 4, Only_False'Access, Result);
   pragma Assert (Result = Falsified);
   declare
      use Scalar_Windows;
      Expected : constant array (1 .. 3) of Number := [15, 7, 5];
      Index : Natural := 0;
      Final : Number;
      function Evaluate (Raw : Number) return Verdict is (if Raw >= 5 then Fail else Pass);
      procedure Observe (Raw : Number; Result : Verdict; Accepted : Boolean) is
      begin
         pragma Assert (Result = Evaluate (Raw));
         if Accepted then
            Index := Index + 1;
            pragma Assert (Raw = Expected (Index));
         end if;
      end Observe;
   begin
      Reduce (-50, 70, 47, Evaluate'Access, Observe'Access, Final);
      pragma Assert (Index = Expected'Last and Final = 5);
      pragma Assert (Ada.Strings.Unbounded.To_String
        (Hegel.Recordings.Save_Integer (Final)) = "AAEAAAAACgEAAAAF");
   end;
   Put_Line ("Ada stream, dependent copy, range property and negative control passed");
end Tests;
