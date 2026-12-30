with Checks; use Checks;

procedure Float_Value_Test is
begin
   Check (Float'Value ("1.5") = 1.5, "1.5");
   Check (Float'Value ("-2.5E3") = -2_500.0, "-2.5E3");
   Check (Float'Value ("3.4028234E38") = Float'Last, "Last");
   Check (Float'Value ("16777217.000001") = 16_777_218.0, "2 ** 24 + 1");
   Check (Float'Value ("1.0000000596047") = 1.0 + Float'Model_Epsilon,
          "1 + Epsilon / 2");
   Check (Long_Float'Value ("0.5") = 0.5, "Long_Float 0.5");
   Check (Long_Float'Value ("-3.14") = -3.14, "Long_Float -3.14");
   Check (Long_Float'Value ("3.0E15") = 3.0E15, "Long_Float 3.0E15");
   Check (Long_Float'Value ("1.7E-30") = 1.7E-30, "Long_Float 1.7E-30");
   Finish;
end Float_Value_Test;
