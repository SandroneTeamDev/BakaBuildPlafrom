"""MiSansVF 字体子集化：只保留用到的字形，供 daumier 这类 ramdisk 有大小
上限的机型用。

用法：
    python3 subset_font.py <字符文件> <源字体> <输出字体>

字符文件是 UTF-8 文本，其中每个字符都会保留。

注意：MiSansVF 的 numberOfHMetrics 等于字形总数，每个字形都有自己的
advance width；重排字形时必须逐个写出 (advance, lsb) 对，否则字宽会
全部错掉，屏幕上所有字挤在一起。
"""
import struct
import sys


def parse_tables(data):
    num = struct.unpack('>H', data[4:6])[0]
    tables = {}
    for i in range(num):
        off = 12 + i * 16
        tag = data[off:off + 4].decode('latin1')
        _, offset, length = struct.unpack('>III', data[off + 4:off + 16])
        tables[tag] = (offset, length)
    return tables


def get(data, tables, tag):
    off, length = tables[tag]
    return data[off:off + length]


def parse_cmap12(cmap):
    num = struct.unpack('>H', cmap[2:4])[0]
    for i in range(num):
        _, _, offset = struct.unpack('>HHI', cmap[4 + i * 8:12 + i * 8])
        if struct.unpack('>H', cmap[offset:offset + 2])[0] == 12:
            n_groups = struct.unpack('>I', cmap[offset + 12:offset + 16])[0]
            mapping = {}
            pos = offset + 16
            for _ in range(n_groups):
                start, end, start_gid = struct.unpack('>III', cmap[pos:pos + 12])
                for cp in range(start, end + 1):
                    mapping[cp] = start_gid + (cp - start)
                pos += 12
            return mapping
    return {}


def parse_cmap4(cmap):
    num = struct.unpack('>H', cmap[2:4])[0]
    for i in range(num):
        _, _, offset = struct.unpack('>HHI', cmap[4 + i * 8:12 + i * 8])
        if struct.unpack('>H', cmap[offset:offset + 2])[0] == 4:
            seg_x2 = struct.unpack('>H', cmap[offset + 6:offset + 8])[0]
            seg = seg_x2 // 2
            ends = struct.unpack(f'>{seg}H', cmap[offset + 14:offset + 14 + seg_x2])
            starts = struct.unpack(f'>{seg}H', cmap[offset + 16 + seg_x2:offset + 16 + seg_x2 * 2])
            deltas = struct.unpack(f'>{seg}h', cmap[offset + 16 + seg_x2 * 2:offset + 16 + seg_x2 * 3])
            ro_pos = offset + 16 + seg_x2 * 3
            ros = struct.unpack(f'>{seg}H', cmap[ro_pos:ro_pos + seg_x2])
            mapping = {}
            for k in range(seg):
                if starts[k] == 0xFFFF:
                    continue
                for cp in range(starts[k], ends[k] + 1):
                    if ros[k] == 0:
                        gid = (cp + deltas[k]) & 0xFFFF
                    else:
                        at = ro_pos + k * 2 + ros[k] + (cp - starts[k]) * 2
                        if at + 2 > len(cmap):
                            continue
                        gid = struct.unpack('>H', cmap[at:at + 2])[0]
                        if gid:
                            gid = (gid + deltas[k]) & 0xFFFF
                    if gid:
                        mapping[cp] = gid
            return mapping
    return {}


def build_cmap12(mapping):
    items = sorted(mapping.items())
    groups = []
    i = 0
    while i < len(items):
        cp, gid = items[i]
        s_cp, s_gid = cp, gid
        j = i + 1
        while j < len(items) and items[j][0] == items[j - 1][0] + 1 and items[j][1] == items[j - 1][1] + 1:
            j += 1
        groups.append((s_cp, items[j - 1][0], s_gid))
        i = j
    body = b''.join(struct.pack('>III', *g) for g in groups)
    return struct.pack('>HHIII', 12, 0, 16 + len(body), 0, len(groups)) + body


def main(src, dst, chars):
    data = open(src, 'rb').read()
    tables = parse_tables(data)
    cmap = get(data, tables, 'cmap')

    mapping = parse_cmap4(cmap)
    mapping.update(parse_cmap12(cmap))

    keep = {0}
    missing = []
    for ch in chars:
        cp = ord(ch)
        if cp in mapping:
            keep.add(mapping[cp])
        else:
            missing.append(ch)
    if missing:
        print(f'字体里没有的字符: {"".join(missing[:30])}')

    maxp = get(data, tables, 'maxp')
    num_glyphs = struct.unpack('>H', maxp[4:6])[0]
    head = get(data, tables, 'head')
    idx_fmt = struct.unpack('>h', head[50:52])[0]
    loca = get(data, tables, 'loca')
    if idx_fmt == 1:
        offs = struct.unpack(f'>{num_glyphs + 1}I', loca[:4 * (num_glyphs + 1)])
    else:
        offs = [o * 2 for o in struct.unpack(f'>{num_glyphs + 1}H', loca[:2 * (num_glyphs + 1)])]
    glyf = get(data, tables, 'glyf')

    # 关键：逐字形读 (advance, lsb)。原字体 numberOfHMetrics == numGlyphs，
    # 每个字形都有自己的记录。
    hhea = get(data, tables, 'hhea')
    num_hm = struct.unpack('>H', hhea[34:36])[0]
    hmtx = get(data, tables, 'hmtx')
    metrics = []
    for g in range(num_glyphs):
        if g < num_hm:
            adv, lsb = struct.unpack('>Hh', hmtx[g * 4:(g + 1) * 4])
        else:
            adv = metrics[-1][0]
            lo = num_hm * 4 + (g - num_hm) * 2
            lsb = struct.unpack('>h', hmtx[lo:lo + 2])[0] if lo + 2 <= len(hmtx) else 0
        metrics.append((adv, lsb))

    order = [0] + sorted(g for g in keep if g != 0)
    new_gid = {old: new for new, old in enumerate(order)}

    new_glyf = b''
    new_loca = []
    new_hmtx = b''
    for old in order:
        new_loca.append(len(new_glyf))
        new_glyf += glyf[offs[old]:offs[old + 1]]
        adv, lsb = metrics[old]
        new_hmtx += struct.pack('>Hh', adv, lsb)
    new_loca.append(len(new_glyf))

    new_map = {cp: new_gid[g] for cp, g in mapping.items() if g in new_gid}
    cmap12 = build_cmap12(new_map)
    new_cmap = struct.pack('>HH', 0, 1) + struct.pack('>HHI', 3, 10, 12) + cmap12

    new_head = bytearray(head)
    struct.pack_into('>h', new_head, 50, 1)
    struct.pack_into('>I', new_head, 8, 0)

    new_hhea = bytearray(hhea)
    struct.pack_into('>H', new_hhea, 34, len(order))

    new_maxp = bytearray(maxp)
    struct.pack_into('>H', new_maxp, 4, len(order))

    out = {
        'head': bytes(new_head),
        'hhea': bytes(new_hhea),
        'maxp': bytes(new_maxp),
        'hmtx': new_hmtx,
        'cmap': new_cmap,
        'glyf': new_glyf,
        'loca': struct.pack(f'>{len(new_loca)}I', *new_loca),
    }
    for tag in ['name', 'post', 'OS/2', 'cvt ', 'fpgm', 'prep', 'gasp']:
        if tag in tables:
            out[tag] = get(data, tables, tag)

    tags = sorted(out)
    n = len(tags)
    hdr = struct.pack('>IHHHH', 0x00010000, n, 0, 0, 0)
    offsets = {}
    cur = 12 + n * 16
    for tag in tags:
        offsets[tag] = cur
        cur += (len(out[tag]) + 3) & ~3
    dirs = b''
    for tag in tags:
        d = out[tag]
        pad = d + b'\x00' * ((4 - len(d) % 4) % 4)
        cs = sum(struct.unpack(f'>{len(pad) // 4}I', pad)) & 0xFFFFFFFF
        dirs += tag.encode('latin1')[:4] + struct.pack('>III', cs, offsets[tag], len(d))
    result = bytearray(hdr + dirs)
    for tag in tags:
        while len(result) < offsets[tag]:
            result.append(0)
        result += out[tag]
        while len(result) % 4:
            result.append(0)

    open(dst, 'wb').write(result)
    print(f'写出: {dst} ({len(result)} 字节, 原 {len(data)} 字节)')
    print(f'字形数: {len(order)}')
    for ch in ['回', '复', '设', '置', 'A', '1']:
        g = new_map.get(ord(ch))
        if g is not None:
            adv, lsb = struct.unpack('>Hh', new_hmtx[g * 4:(g + 1) * 4])
            print(f'  {ch}: gid={g}, advance={adv}, lsb={lsb}')


if __name__ == '__main__':
    chars = open(sys.argv[1], encoding='utf-8').read()
    main(sys.argv[2], sys.argv[3], chars)
