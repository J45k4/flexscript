"""ELF64 code ranges for the native size and instruction encoding tests."""
import struct


def native_code(elf):
    """Return the file-backed executable LOAD, excluding alignment padding."""
    assert elf[:7] == b"\x7fELF\x02\x01\x01"
    kind, machine, version, entry, phoff = struct.unpack_from("<HHIQQ", elf, 16)
    assert kind in (2, 3) and machine == 62 and version == 1
    stride, count = struct.unpack_from("<HH", elf, 54)
    assert stride == 56 and 64 <= phoff <= len(elf) - count * stride
    headers = struct.iter_unpack("<IIQQQQQQ", elf[phoff:phoff + count * stride])
    executable, = (ph for ph in headers if ph[0] == 1 and ph[1] & 1)
    _, flags, offset, address, _, size, memory, _ = executable
    end = offset + size
    assert end <= len(elf) and size <= memory and address <= entry < address + size
    if kind == 2:
        # Older standalone compilers used one RWX segment with inline data.
        # Its entry immediately follows the ELF and program headers.
        assert count == 1 and flags == 7
        offset += entry - address
    else:
        assert flags == 5 and address == offset
    return elf[offset:end]
