#!/usr/bin/env python3
# Local bit-level audit: deescape + parse the 3 r71 streams exactly as the
# decoder does, to verify field placement before pushing to Kali.

def deescapen(nal_payload):
    out = bytearray()
    zeros = 0
    i = 0
    while i < len(nal_payload):
        b = nal_payload[i]
        if zeros >= 2 and b == 3:
            zeros = 0
            i += 1
            continue
        out.append(b)
        zeros = zeros + 1 if b == 0 else 0
        i += 1
    return bytes(out)

class BR:
    def __init__(self, data):
        self.d = data
        self.p = 0
    def u(self, n):
        v = 0
        for _ in range(n):
            v = (v << 1) | ((self.d[self.p >> 3] >> (7 - (self.p & 7))) & 1)
            self.p += 1
        return v
    def ue(self):
        z = 0
        while self.u(1) == 0:
            z += 1
        return (1 << z) - 1 + self.u(z) if z else 0

def audit(path):
    data = open(path, 'rb').read()
    # split NALs on 4-byte start codes
    nals = []
    i = 0
    while i < len(data) - 3:
        if data[i:i+4] == b'\x00\x00\x00\x01':
            j = i + 4
            k = j
            while k < len(data) - 3:
                if data[k:k+4] == b'\x00\x00\x00\x01':
                    break
                k += 1
            else:
                k = len(data)
            nals.append(data[j:min(k, len(data))])
            i = k
        else:
            i += 1
    for nal in nals:
        ntype = (nal[0] >> 1) & 0x3F
        rbsp = deescapen(nal[2:])
        print(f'NAL type={ntype} rbsp={rbsp.hex()} ({len(rbsp)}B)')
        if ntype == 1:
            r = BR(rbsp)
            print(' first_slice =', r.u(1))
            print(' pps_id      =', r.ue())
            print(' slice_type  =', r.ue())
            print(' poc_lsb     =', r.u(4))
            print(' st_flag     =', r.u(1))
            print(' num_neg     =', r.ue())
            print(' num_pos     =', r.ue())
            print(' lt_sps?     next 40 bits =', bin(int.from_bytes(
                ((r.p >> 3) << 3) and r.d[r.p >> 3:(r.p >> 3) + 6] or b'', 'big')).rjust(48, '0')[r.p & 7:r.p & 7 + 40])
            num_lt_sps = r.ue()
            print(' num_lt_sps  =', num_lt_sps, '(pos now', r.p, ')')
            pics = r.ue()
            print(' num_lt_pics =', hex(pics), f'({pics})', '(pos now', r.p, ')')
            print(' bits left   =', 8 * len(rbsp) - r.p, '-> next 16 bits:',
                  ''.join(str(r.u(1)) for _ in range(min(16, 8 * len(rbsp) - r.p))))
    print()

for name in ('wrap', 'large', 'maxlt'):
    print(f'===== {name} =====')
    audit(rf'D:\VCP\DSH\r71t_{name}.hevc')
