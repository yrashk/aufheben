with Hegel; use Hegel;

package Scalar_Windows is
   type Verdict is (Pass, Reject, Fail);
   procedure Reduce
     (Lo, Hi, Initial : Number;
      Evaluate : not null access function (Raw : Number) return Verdict;
      Observe : not null access procedure (Raw : Number; Result : Verdict; Accepted : Boolean);
      Final : out Number);
end Scalar_Windows;
