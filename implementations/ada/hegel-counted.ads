package Hegel.Counted is
   subtype Size is Natural range 0 .. 65;
   type Readings is array (Positive range <>) of Size;
   type Status is (Complete, Too_Many_Filters, Unsatisfiable, Failed);
   type Phase is (Generating, Unreported, Shrink, Final);
   type Predicate is (Count_Window, Total_Without_Shrinking, Total_To_Empty, Total_To_Unit);
   type Verdict is (Pass, Reject, Fail, Interrupted);

   --  Accepted counts in Fail_At..Fail_Through fail. A positive
   --  minimum after filtering requires Maximum in 1..10.
   --  Total_Without_Shrinking applies the filters and window to the sum
   --  of the readings. Supply a budget of 1..24 and maximum of 1..10.
   --  Total_To_Empty shrinks a failing sum with Fail_At = 0.
   --  Total_To_Unit requires an unfiltered failure starting with a positive reading at Fail_At = 1.
   --  Omit Fail_Through for an open upper bound on the total.
   --  An interrupted shrink attempt may have fewer Values than Count.
   procedure Run
     (Seed : Seed_Type; Budget : Positive; Maximum : Size; Sized : Boolean;
      Observe : not null access procedure
        (Count : Size; Values : Readings; Stage : Phase; Outcome : Verdict; Improved : Boolean);
      Result : out Status; Multiple_Of : Positive := 1;
      Even_Only : Boolean := False; Suppress_Filter : Boolean := False;
      Fail_Through : Integer := -1; Fail_At : Natural := 0;
      Rule : Predicate := Count_Window);

   --  One count per case. The callback sees the readings and whether
   --  the count passed the filter. Only accepted cases spend the budget.
   procedure Generate
     (Seed : Seed_Type; Budget : Positive; Maximum : Size; Sized : Boolean;
      Visit : not null access procedure (Values : Readings; Accepted : Boolean);
      Result : out Status; Multiple_Of : Positive := 1;
      Even_Only : Boolean := False; Suppress_Filter : Boolean := False);
end Hegel.Counted;
