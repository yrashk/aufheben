package Hegel.Counted is
   subtype Size is Natural range 0 .. 65;
   type Readings is array (Positive range <>) of Size;
   type Status is (Complete, Too_Many_Filters, Unsatisfiable, Failed);
   type Phase is (Generating, Unreported, Shrink, Final);
   type Verdict is (Pass, Reject, Fail, Interrupted);

   --  A nonnegative Fail_Through fails on accepted counts in 0..Fail_Through.
   --  An interrupted shrink attempt may have fewer Values than Count.
   procedure Run
     (Seed : Seed_Type; Budget : Positive; Maximum : Size; Sized : Boolean;
      Observe : not null access procedure
        (Count : Size; Values : Readings; Stage : Phase; Outcome : Verdict; Improved : Boolean);
      Result : out Status; Multiple_Of : Positive := 1;
      Even_Only : Boolean := False; Suppress_Filter : Boolean := False;
      Fail_Through : Integer := -1);

   --  One count per case. The callback sees the readings and whether
   --  the count passed the filter. Only accepted cases spend the budget.
   procedure Generate
     (Seed : Seed_Type; Budget : Positive; Maximum : Size; Sized : Boolean;
      Visit : not null access procedure (Values : Readings; Accepted : Boolean);
      Result : out Status; Multiple_Of : Positive := 1;
      Even_Only : Boolean := False; Suppress_Filter : Boolean := False);
end Hegel.Counted;
