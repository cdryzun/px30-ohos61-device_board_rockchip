#!/usr/bin/env python3
import pathlib, re, sys

f = pathlib.Path(sys.argv[1])
t = f.read_text()
if "AP6212A fallback to hardware OTP MAC" in t:
    print("dhd_linux.c already patched")
    sys.exit(0)
pat = r"prhex\(\"MACPAD\", &hw_ether\[ETHER_ADDR_LEN\], sizeof\(hw_ether\)-ETHER_ADDR_LEN\);\s*ret = BCME_NOTUP;\s*goto done;"
rep = "/* AP6212A fallback to hardware OTP MAC */\n\t\t\t\tret = 0;"
n, cnt = re.subn(pat, rep, t, count=1)
assert cnt == 1, "dhd_linux.c MACPAD pattern not found"
f.write_text(n)
print("Patched dhd_linux.c cur_etheraddr OTP MAC fallback")
