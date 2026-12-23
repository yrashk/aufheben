package Hegel.Products is
   type Site (Is_Flag : Boolean := True) is record
      case Is_Flag is
         when True => P : Long_Float;
         when False => Lo, Hi : Number;
      end case;
   end record;
   type Sites is array (Positive range <>) of Site;
   type Choices is array (Positive range <>) of Number;
   --  '?' denotes a flag (0 or 1), '#' a bounded integer, '@' a mapped integer.
   --  Visit gets raw choices. Apply each map in the callback.
   procedure Generate_Product
     (R : in out Runner; Layout : String; Spec : Sites; Budget : Positive;
      Visit : not null access procedure (Values : Choices));

   type Probabilities is array (Positive range <>) of Long_Float;
   type Flags is array (Positive range <>) of Boolean;
   --  Layout uses brackets for tuples, commas and one '?' per flag.
   --  Visit receives the leaves in left-to-right order.
   procedure Generate
     (R : in out Runner; Layout : String; P : Probabilities; Budget : Positive;
      Visit : not null access procedure (Values : Flags));
end Hegel.Products;
