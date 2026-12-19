"""Run the captured native bit writer in this process, with no game or network access."""

import ctypes
import json
import struct
from pathlib import Path


def main():
    artifact = Path(__file__).resolve().parents[2] / "artifacts/rep-bit-writer-4680.json"
    instructions = json.loads(artifact.read_text())["functions"][0]["instructions"]
    start = int(instructions[0]["address"], 16)
    code = bytearray(0xBB)
    for instruction in instructions:
        offset = int(instruction["address"], 16) - start
        values = bytes.fromhex(instruction["bytes"])
        code[offset:offset + len(values)] = values
    kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    kernel.VirtualAlloc.argtypes = [ctypes.c_void_p, ctypes.c_size_t, ctypes.c_ulong, ctypes.c_ulong]
    kernel.VirtualAlloc.restype = ctypes.c_void_p
    kernel.VirtualFree.argtypes = [ctypes.c_void_p, ctypes.c_size_t, ctypes.c_ulong]
    address = kernel.VirtualAlloc(None, len(code), 0x3000, 0x40)
    if not address:
        raise ctypes.WinError(ctypes.get_last_error())
    try:
        ctypes.memmove(address, bytes(code), len(code))
        write = ctypes.WINFUNCTYPE(None, ctypes.c_void_p, ctypes.c_uint32,
                                  ctypes.c_uint32, ctypes.c_uint32)(address)
        for method_width in (33, 32):
            buffer = ctypes.create_string_buffer(128)
            stream = ctypes.create_string_buffer(64)
            struct.pack_into("<Q", stream, 0x10, ctypes.addressof(buffer) + len(buffer))
            struct.pack_into("<Q", stream, 0x20, ctypes.addressof(buffer))
            position = 0
            for value, width in ((7, 9), (1, method_width), (4, 32), (100, 32)):
                write(ctypes.addressof(stream), position, value, width)
                position += width
            cursor = struct.unpack_from("<Q", stream, 0x20)[0]
            pending = struct.unpack_from("<I", stream, 0x18)[0]
            ctypes.memmove(cursor, pending.to_bytes(4, "big"), 4)
            bits = "".join(f"{byte:08b}" for byte in buffer.raw)
            decoded = tuple(int(bits[offset:offset + 32], 2) for offset in (9, 41, 73))
            if method_width == 33:
                assert decoded[0] == 0, decoded
                print(f"Old width 33 decodes as method {decoded[0]} (clear)")
            else:
                assert decoded == (1, 4, 100), decoded
                print("Fixed width 32 decodes as method 1, category 4, amount 100")
    finally:
        kernel.VirtualFree(address, 0, 0x8000)


if __name__ == "__main__":
    main()
