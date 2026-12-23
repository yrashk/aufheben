package Hegel.Counted is
   subtype Size is Natural range 0 .. 65;
   type Readings is array (Positive range <>) of Size;
   type Status is (Complete, Too_Many_Filters, Unsatisfiable);

   --  One count per case. The callback sees the readings and whether
   --  the count passed the filter. Only accepted cases spend the budget.
   procedure Generate
     (Seed : Seed_Type; Budget : Positive; Maximum : Size; Sized : Boolean;
      Visit : not null access procedure (Values : Readings; Accepted : Boolean);
      Result : out Status; Multiple_Of : Positive := 1;
      Even_Only : Boolean := False; Suppress_Filter : Boolean := False);
end Hegel.Counted;
