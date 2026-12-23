--  One zlib block following miniz_oxide 0.8.9 and Aufheben's Python
--  short_deflate.py. See LICENSE.miniz and RFC 1951 sections 3.2-3.3.
separate (Hegel.Recordings)
function Short_Envelope (Data : String) return String is
   Max_Size : constant := 16_384;
   Raw : constant String := ASCII.NUL & Data;
   Use_Raw : exception;
   type Numbers is array (Natural range <>) of Natural;
   Lengths : constant Numbers :=
     [3,4,5,6,7,8,9,10,11,13,15,17,19,23,27,31,35,43,51,59,
      67,83,99,115,131,163,195,227,258];
   Distances : constant Numbers :=
     [1,2,3,4,5,7,9,13,17,25,33,49,65,97,129,193,257,385,513,769,1025,1537,2049,3073,
      4097,6145,8193,12289];
   Order : constant Numbers := [16,17,18,0,8,7,9,6,10,5,11,4,12,3,13,2,14,1,15];

   function Slot (Bases : Numbers; Value : Natural) return Natural is
   begin
      for I in reverse Bases'Range loop
         if Bases (I) <= Value then return I; end if;
      end loop;
      raise Program_Error;
   end Slot;

   --  Bytes in the input have zero-based offsets. Offset zero is also
   --  the sentinel at the end of each hash chain, so skip it on insert.
   function Byte (I : Natural) return Natural is (Character'Pos (Data (Data'First + I)));
   type Token is record
      Symbol, Len, Dist : Natural;
   end record;
   Items : array (0 .. Max_Size) of Token;
   Count : Natural := 0;

   procedure Parse is
      type Hash is mod 2**15;
      Heads : array (Hash) of Natural := [others => 0];
      Prev : Numbers (0 .. Max_Size - 1) := [others => 0];
      I, N, D, Next_N, Next_D : Natural := 0;
      Key : Hash;

      procedure Match (At_Pos, Initial : Natural; Len, Dist : out Natural) is
         Max_Len : constant Natural := Natural'Min (258, Data'Length - At_Pos);
         J : Natural := At_Pos;
         K : Natural;
      begin
         Len := Initial;
         Dist := 0;
         if Max_Len <= Initial then return; end if;
         --  Level six examines up to three candidates per probe. A
         --  matching suffix consumes the rest of that probe.
         for Probe in 1 .. (if Initial < 32 then 43 else 11) loop
            for Trial in 1 .. 3 loop
               J := Prev (J);
               if J = 0 then return; end if;
               if Byte (J + Len - 1) = Byte (At_Pos + Len - 1)
                 and then Byte (J + Len) = Byte (At_Pos + Len)
               then
                  K := 0;
                  while K < Max_Len and then Byte (J + K) = Byte (At_Pos + K) loop
                     K := K + 1;
                  end loop;
                  if K > Len then
                     Len := K;
                     Dist := At_Pos - J;
                     if Len = Max_Len then return; end if;
                  end if;
                  exit;
               end if;
            end loop;
         end loop;
      end Match;
   begin
      for J in 1 .. Data'Length - 3 loop
         Key := Hash (Byte (J)) * 1024 xor Hash (Byte (J + 1)) * 32 xor Hash (Byte (J + 2));
         Prev (J) := Heads (Key);
         Heads (Key) := J;
      end loop;
      while I < Data'Length loop
         Match (I, 2, N, D);
         --  miniz_oxide discards three-byte matches at distance >= 8 KiB.
         if N = 3 and D >= 8_192 then D := 0; end if;
         while D /= 0 and N < 128 loop
            Match (I + 1, N, Next_N, Next_D);
            exit when Next_D = 0;
            Items (Count) := (Byte (I), 0, 0);
            Count := Count + 1;
            I := I + 1;
            N := Next_N;
            D := Next_D;
         end loop;
         if D = 0 then
            Items (Count) := (Byte (I), 0, 0);
            I := I + 1;
         else
            Items (Count) := (257 + Slot (Lengths, N), N, D);
            I := I + N;
         end if;
         Count := Count + 1;
      end loop;
      Items (Count) := (256, 0, 0);
   end Parse;

   subtype Symbols is Numbers (0 .. 287);
   type Alphabet is record
      Width, Code : Symbols := [others => 0];
      Size : Natural := 0;
   end record;
   Lit, Dist, Tree : Alphabet;
   Lit_Freq, Dist_Freq, Tree_Freq : Symbols := [others => 0];

   --  Assign canonical Huffman codes in increasing width and symbol order.
   procedure Codes (Book : in out Alphabet; Max_Bits : Positive) is
      Code : Natural := 0;
   begin
      for Bits in 1 .. Max_Bits loop
         Code := Code * 2;
         for I in 0 .. Book.Size - 1 loop
            if Book.Width (I) = Bits then
               Book.Code (I) := Code;
               Code := Code + 1;
            end if;
         end loop;
      end loop;
   end Codes;

   procedure Build (Book : out Alphabet; Freq : Symbols; Minimum, Max_Bits : Positive) is
      Weight, Parent : Numbers (0 .. 575) := [others => 0];
      A, B, Next_Node, J, Bits : Natural;
      Bins : Numbers (1 .. Max_Bits) := [others => 0];
      Occupied : Natural := 0;
   begin
      Book := (others => <>);
      Book.Size := Minimum;
      for I in Freq'Range loop
         Weight (I) := Freq (I);
         if Freq (I) > 0 then Book.Size := Natural'Max (Book.Size, I + 1); end if;
      end loop;
      --  Stable ties matter. Earlier leaves precede later leaves, then
      --  internal nodes in creation order.
      Next_Node := Book.Size;
      loop
         A := Next_Node;
         B := Next_Node;
         for I in 0 .. Next_Node - 1 loop
            if Weight (I) /= 0 then
               if A = Next_Node or else Weight (I) < Weight (A) then
                  B := A;
                  A := I;
               elsif B = Next_Node or else Weight (I) < Weight (B) then
                  B := I;
               end if;
            end if;
         end loop;
         exit when B = Next_Node;
         Weight (Next_Node) := Weight (A) + Weight (B);
         Weight (A) := 0;
         Weight (B) := 0;
         Parent (A) := Next_Node;
         Parent (B) := Next_Node;
         Next_Node := Next_Node + 1;
      end loop;
      for I in 0 .. Book.Size - 1 loop
         if Freq (I) /= 0 then
            J := I;
            Bits := 0;
            while Parent (J) /= 0 loop
               J := Parent (J);
               Bits := Bits + 1;
            end loop;
            Bits := Natural'Min (Max_Bits, Natural'Max (1, Bits));
            Book.Width (I) := Bits;
            Bins (Bits) := Bins (Bits) + 1;
            Occupied := Occupied + 2**(Max_Bits - Bits);
         end if;
      end loop;
      --  At maximum depth each split preserves space. Dropping one
      --  deepest leaf per split restores the budget after clamping.
      if Occupied > 2**Max_Bits then
         while Occupied > 2**Max_Bits loop
            Bins (Max_Bits) := Bins (Max_Bits) - 1;
            J := Max_Bits - 1;
            while Bins (J) = 0 loop J := J - 1; end loop;
            Bins (J) := Bins (J) - 1;
            Bins (J + 1) := Bins (J + 1) + 2;
            Occupied := Occupied - 1;
         end loop;
         --  Give longer codes to rarer symbols, then lower indices.
         for W in reverse Bins'Range loop
            for Leaf in 1 .. Bins (W) loop
               A := Book.Size;
               for I in 0 .. Book.Size - 1 loop
                  if Freq (I) /= 0 and then Parent (I) /= 0 and then
                    (A = Book.Size or else Freq (I) < Freq (A))
                  then
                     A := I;
                  end if;
               end loop;
               Parent (A) := 0;
               Book.Width (A) := W;
            end loop;
         end loop;
      end if;
      Codes (Book, Max_Bits);
   end Build;

   Output : String (1 .. Max_Size);
   Last, Pending, Used : Natural := 0;
   procedure Put (Value : Natural) is
   begin
      --  Rust keeps the raw recording on ties, ignoring the envelope flag.
      if Last + 1 >= Data'Length then raise Use_Raw; end if;
      Last := Last + 1;
      Output (Last) := Character'Val (Value);
   end Put;

   procedure Emit (Value, Bits : Natural; High_First : Boolean := False) is
   begin
      for I in 1 .. Bits loop
         declare
            Shift : constant Natural := (if High_First then Bits - I else I - 1);
         begin
            Pending := Pending + (Value / 2**Shift mod 2) * 2**Used;
         end;
         Used := Used + 1;
         if Used = 8 then
            Put (Pending);
            Used := 0;
            Pending := 0;
         end if;
      end loop;
   end Emit;

   procedure Write (Book : Alphabet; Symbol : Natural) is
   begin
      Emit (Book.Code (Symbol), Book.Width (Symbol), High_First => True);
   end Write;

   procedure Dynamic_Header is
      Widths : constant Numbers := Lit.Width (0 .. Lit.Size - 1) & Dist.Width (0 .. Dist.Size - 1);
      type Width_Run is record
         Symbol, Value, Bits : Natural;
      end record;
      Runs : array (Widths'Range) of Width_Run;
      Total, W, N, K : Natural := 0;
      Pos : Natural := Widths'First;
      Size : Positive := 4;

      procedure Add (Symbol : Natural; Value, Bits : Natural := 0) is
      begin
         Tree_Freq (Symbol) := Tree_Freq (Symbol) + 1;
         Runs (Total) := (Symbol, Value, Bits);
         Total := Total + 1;
      end Add;
   begin
      while Pos <= Widths'Last loop
         W := Widths (Pos);
         N := 1;
         while Pos + N <= Widths'Last and then Widths (Pos + N) = W loop
            N := N + 1;
         end loop;
         Pos := Pos + N;
         if W /= 0 then
            Add (W);
            N := N - 1;
         end if;
         while N >= 3 loop
            if W /= 0 then
               K := Natural'Min (N, 6);
               Add (16, K - 3, 2);
            elsif N <= 10 then
               K := N;
               Add (17, K - 3, 3);
            else
               K := Natural'Min (N, 138);
               Add (18, K - 11, 7);
            end if;
            N := N - K;
         end loop;
         for I in 1 .. N loop Add (W); end loop;
      end loop;
      Build (Tree, Tree_Freq, 19, 7);
      for I in Order'Range loop
         if Tree.Width (Order (I)) > 0 then Size := Natural'Max (Size, I + 1); end if;
      end loop;
      Emit (5, 3);
      Emit (Lit.Size - 257, 5);
      Emit (Dist.Size - 1, 5);
      Emit (Size - 4, 4);
      for I in 0 .. Size - 1 loop Emit (Tree.Width (Order (I)), 3); end loop;
      for I in 0 .. Total - 1 loop
         Write (Tree, Runs (I).Symbol);
         Emit (Runs (I).Value, Runs (I).Bits);
      end loop;
   end Dynamic_Header;

   A : Natural := 1;
   B : Natural := 0;
   L, D : Natural;
begin
   if Data'Length not in 9 .. Max_Size then return Raw; end if;
   Parse;
   Put (16#78#);
   Put (16#9C#);
   if Data'Length < 48 then
      Emit (3, 3);
      Lit.Size := 288;
      Lit.Width := [0 .. 143 => 8, 144 .. 255 => 9, 256 .. 279 => 7, 280 .. 287 => 8];
      Dist.Size := 32;
      Dist.Width := [others => 5];
      Codes (Lit, 9);
      Codes (Dist, 5);
   else
      for Item of Items (0 .. Count) loop
         Lit_Freq (Item.Symbol) := Lit_Freq (Item.Symbol) + 1;
         if Item.Dist > 0 then
            D := Slot (Distances, Item.Dist);
            Dist_Freq (D) := Dist_Freq (D) + 1;
         end if;
      end loop;
      Build (Lit, Lit_Freq, 257, 15);
      Build (Dist, Dist_Freq, 1, 15);
      Dynamic_Header;
   end if;
   for Item of Items (0 .. Count) loop
      Write (Lit, Item.Symbol);
      if Item.Dist > 0 then
         L := Item.Symbol - 257;
         D := Slot (Distances, Item.Dist);
         Emit (Item.Len - Lengths (L), (if L = 28 then 0 else Integer'Max (0, L / 4 - 1)));
         Write (Dist, D);
         Emit (Item.Dist - Distances (D), Integer'Max (0, D / 2 - 1));
      end if;
   end loop;
   if Used > 0 then Put (Pending); end if;
   for C of Data loop
      A := (A + Character'Pos (C)) mod 65_521;
      B := (B + A) mod 65_521;
   end loop;
   Put (B / 256);
   Put (B mod 256);
   Put (A / 256);
   Put (A mod 256);
   return ASCII.SOH & Output (1 .. Last);
exception
   when Use_Raw => return Raw;
end Short_Envelope;
