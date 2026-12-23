package Hegel.Products is
   type Probabilities is array (Positive range <>) of Long_Float;
   type Flags is array (Positive range <>) of Boolean;
   --  Layout uses brackets for tuples, commas and one '?' per flag.
   --  Visit receives the leaves in left-to-right order.
   procedure Generate
     (R : in out Runner; Layout : String; P : Probabilities; Budget : Positive;
      Visit : not null access procedure (Values : Flags));
end Hegel.Products;
