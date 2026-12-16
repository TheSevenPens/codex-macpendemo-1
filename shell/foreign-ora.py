"""Exercise the Swift reader with a ZIP and grayscale PNG made independently."""
from pathlib import Path
import struct
import subprocess
import tempfile
import zipfile
import zlib

root = Path(__file__).resolve().parents[1]
def chunk(tag, data):
    return (struct.pack(">I", len(data)) + tag + data
            + struct.pack(">I", zlib.crc32(tag + data)))

with tempfile.TemporaryDirectory() as directory:
    folder = Path(directory)
    png = (b"\x89PNG\r\n\x1a\n"
           + chunk(b"IHDR", struct.pack(">2I5B", 3, 1, 8, 0, 0, 0, 0))
           + chunk(b"IDAT", zlib.compress(bytes([0, 5, 60, 240])))
           + chunk(b"IEND", b""))
    xml = b"""<image w="5" h="2"><stack>
      <stack name="Pass" isolation="auto">
        <layer name="Grey" src="grey.png" x="-1" y="1"/>
      </stack><layer name="Bottom" src="grey.png" composite-op="svg:dst-out"/>
    </stack></image>"""
    with zipfile.ZipFile(folder/"foreign.ora", "w", zipfile.ZIP_DEFLATED) as archive:
        archive.writestr("mimetype", b"image/openraster", zipfile.ZIP_STORED)
        archive.writestr("stack.xml", xml)
        archive.writestr("grey.png", png)
    program = folder/"main.swift"
    program.write_text("""
import Core
import Documents
import Foundation
let (d,warnings)=try ORAReader.read(Data(contentsOf:URL(fileURLWithPath:"foreign.ora")))
precondition(d.layers.map{$0.name}==["Bottom","Grey","Pass"])
precondition(!d.layers[2].isolated && d.layers[1].parent==d.layers[2].id)
let p=d.planeAt(1)
precondition(p[5].x==p[5].y && p[5].y==p[5].z && p[5].w==255 && p[5].x<p[6].x && p[7].w==0)
precondition(warnings.count==2)
try ORAWriter().encode(d).write(to:URL(fileURLWithPath:"saved.ora"))
""")
    build = root/".build/debug"
    objects = [str(obj) for target in ("Core", "Artwork", "Documents")
               for obj in (build/(target+".build")).glob("*.swift.o")]
    subprocess.run(["swiftc", "-package-name", "codex_macpendemo_1",
                    "-I", build/"Modules", program, *objects, "-o", folder/"check"], check=True)
    subprocess.run([folder/"check"], cwd=folder, check=True)
    with zipfile.ZipFile(folder/"saved.ora") as archive:
        assert archive.testzip() is None
        assert archive.infolist()[0].filename == "mimetype"
        assert archive.infolist()[0].compress_type == zipfile.ZIP_STORED
    print("Foreign deflated ZIP, grayscale, negative offset, ordering, pass-through and warning checks passed")
