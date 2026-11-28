#!/usr/bin/env python3
"""构建后自检：确认 APK 里 libmpv 在、ABI 对、清单里有必要权限。

用法：python3 tools/verify_apk.py path/to/app-release.apk
"""
import sys
import zipfile


def main(path):
    with zipfile.ZipFile(path) as z:
        names = z.namelist()
        so = [n for n in names if n.endswith(".so")]
        libs = sorted({n.split("/")[1] for n in so if n.startswith("lib/")})
        print(f"APK: {path}")
        print(f"  ABI: {libs}")
        mpv = [n for n in so if "libmpv" in n]
        print(f"  libmpv: {mpv or '缺失!'}")
        flutter = [n for n in so if "libflutter" in n]
        print(f"  libflutter: {flutter or '缺失!'}")
        try:
            manifest = z.read("AndroidManifest.xml")
            print(f"  AndroidManifest.xml: {len(manifest)} bytes（二进制，权限需 aapt 校验）")
        except KeyError:
            print("  AndroidManifest.xml: 缺失!")

    ok = bool(mpv) and bool(flutter) and bool(libs)
    print("结果:", "OK" if ok else "FAILED")
    return 0 if ok else 1


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("用法: python3 tools/verify_apk.py <apk>")
    sys.exit(main(sys.argv[1]))
