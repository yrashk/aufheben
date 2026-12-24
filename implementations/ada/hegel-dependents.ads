package Hegel.Dependents is
   type Triple is array (1 .. 3) of Number;
   procedure Generate
     (R : in out Runner; Lo, Hi : Number; Budget : Positive;
      Visit : not null access procedure (Values : Triple));
   --  The function overload counts only True returns toward Budget.
   --  Complete includes exhausting the invalid budget after a valid case.
   type Termination is (Complete, Too_Many_Filters, Unsatisfiable);
   procedure Generate
     (R : in out Runner; Lo, Hi : Number; Budget : Positive;
      Visit : not null access function (Values : Triple) return Boolean;
      Status : out Termination; Suppress_Filter : Boolean := False);
end Hegel.Dependents;
