#!/usr/bin/env python3
"""轻量 Dart 括号配平检查（处理字符串/插值/注释/raw 字符串）。"""
import os
import sys

PAIRS = {"(": ")", "[": "]", "{": "}"}
OPEN = set(PAIRS)
CLOSE = set(PAIRS.values())


def scan(text, path):
    stack = []
    errors = []
    i = 0
    n = len(text)

    def line_of(pos):
        return text.count("\n", 0, pos) + 1

    while i < n:
        c = text[i]

        # 注释
        if text.startswith("//", i):
            j = text.find("\n", i)
            i = n if j < 0 else j + 1
            continue
        if text.startswith("/*", i):
            depth = 1
            i += 2
            while i < n and depth:
                if text.startswith("/*", i):
                    depth += 1
                    i += 2
                elif text.startswith("*/", i):
                    depth -= 1
                    i += 2
                else:
                    i += 1
            continue

        # 字符串
        if c in "'\"":
            raw = i > 0 and text[i - 1] == "r" and (i < 2 or not (text[i - 2].isalnum() or text[i - 2] == "_"))
            triple = text.startswith(c * 3, i)
            i += 3 if triple else 1
            while i < n:
                if not raw and text[i] == "\\":
                    i += 2
                    continue
                if triple:
                    if text.startswith(c * 3, i):
                        i += 3
                        break
                else:
                    if text[i] == c:
                        i += 1
                        break
                if not raw and text[i] == "$" and i + 1 < n and text[i + 1] == "{":
                    # 插值表达式：当作代码递归扫描
                    i += 2
                    depth = 1
                    start = i
                    while i < n and depth:
                        if text[i] == "{":
                            depth += 1
                        elif text[i] == "}":
                            depth -= 1
                        i += 1
                    inner = text[start : i - 1]
                    sub = scan("(" + inner + ")", path)
                    errors.extend(sub)
                    continue
                i += 1
            continue

        if c in OPEN:
            stack.append((c, i))
            i += 1
            continue
        if c in CLOSE:
            if not stack:
                errors.append(f"{path}:{line_of(i)} 多余的 {c!r}")
            else:
                o, pos = stack.pop()
                if PAIRS[o] != c:
                    errors.append(f"{path}:{line_of(pos)} {o!r} 与 {path}:{line_of(i)} {c!r} 不匹配")
            i += 1
            continue
        i += 1

    for o, pos in stack:
        errors.append(f"{path}:{line_of(pos)} 未闭合的 {o!r}")
    return errors


def main(root):
    bad = []
    for dp, _, fns in os.walk(root):
        if "/." in dp or "/build" in dp:
            continue
        for f in fns:
            if f.endswith(".dart"):
                p = os.path.join(dp, f)
                bad += scan(open(p, encoding="utf-8").read(), p)
    if bad:
        print("\n".join(bad))
        sys.exit(1)
    print("括号配平：OK")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else ".")
