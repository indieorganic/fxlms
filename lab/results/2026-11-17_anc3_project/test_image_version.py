"""Use a regular mmap file to verify rejection before any register writes."""
from pathlib import Path
import struct
import subprocess
import tempfile

with tempfile.TemporaryDirectory() as directory:
    regs = Path(directory) / 'registers'
    for version in (0, 0x52454631, 0x46584533, 0x414e4333):
        data = bytearray(4096)
        struct.pack_into('<I', data, 0x40, version)
        regs.write_bytes(data)
        result = subprocess.run(['/tmp/kr260_anc3_tool', 'status', '-r', str(regs)],
                                capture_output=True, text=True)
        assert result.returncode == (0 if version == 0x414e4333 else 2), result
        assert regs.read_bytes() == data
        if version != 0x414e4333:
            assert 'No register writes performed' in result.stderr
print('ANC3_IMAGE_VERSION_PASS')
