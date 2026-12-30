# Target descriptions for GNATprove

`host_int16.atp` describes the 64-bit host (aarch64, LP64), except that
`Int_Size` is 16 and `Long_Size` is 32. These are the smallest sizes Ada
allows for `Integer` and `Long_Integer` (RM 3.5.4(21)), and on AVR they are
the real ones.

`host_test.gpr` and `tasking_test.gpr` pass it to GNATprove only
(`-gnateT=`, when `GPR_TOOL` is `gnatprove`). The host build itself keeps the
host's sizes. So the portable code these crates instantiate is proved against
a 16-bit `Integer` on every host proof run: code that relies on a wider
`Integer` (as `BME280` did with `Integer (P_Pa)`, up to 110 000) shows up as
an unproved range or overflow check, without an AVR build.

The rest of the file was written by the host compiler:

```sh
gcc -c -gnatet=host.atp x.ads    # any unit
```

then `Int_Size` and `Long_Size` were edited by hand.
