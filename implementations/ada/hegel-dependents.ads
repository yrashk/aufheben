package Hegel.Dependents is
   type Triple is array (1 .. 3) of Number;
   procedure Generate
     (R : in out Runner; Lo, Hi : Number; Budget : Positive;
      Visit : not null access procedure (Values : Triple));
end Hegel.Dependents;
