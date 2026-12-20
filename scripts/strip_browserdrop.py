#!/usr/bin/env python3
# 去掉「从电脑传书」功能（依赖 SwiftBrowserDrop ≥ iOS 26），
# 好让整个 App 的部署目标能降到 18.0，装在 iOS 18~25 的设备上。
#
# 做四件事：
#   1. 删掉 TransferView / TransferViewModel / 对应单测三个文件
#   2. AppDelegate 里去掉 TransferViewModel.removeLeftovers()
#   3. MainView 里 .transferFromComputer 分支换成 EmptyView()
#   4. 从 project.pbxproj 与 Package.resolved 里摘掉 SwiftBrowserDrop 与 BrowserDrop 产物
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

FILES = [
    "BookPlayer/Import/TransferViewModel.swift",
    "BookPlayer/Import/TransferView.swift",
    "BookPlayerTests/TransferViewModelTests.swift",
]

PBX = os.path.join(ROOT, "BookPlayer.xcodeproj/project.pbxproj")
RESOLVED = os.path.join(ROOT, "BookPlayer.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved")


def drop_file(path):
    full = os.path.join(ROOT, path)
    if os.path.exists(full):
        os.remove(full)
        print("removed", path)


def edit_appdelegate():
    p = os.path.join(ROOT, "BookPlayer/AppDelegate.swift")
    src = open(p).read()
    out = re.sub(r"^[ \t]*TransferViewModel\.removeLeftovers\(\)[ \t]*\n", "", src, flags=re.M)
    out = re.sub(r"^[ \t]*// Drop uploads left by a Transfer session[^\n]*\n", "", out, flags=re.M)
    if out != src:
        open(p, "w").write(out)
        print("patched AppDelegate.swift")


def edit_mainview():
    p = os.path.join(ROOT, "BookPlayer/MainView.swift")
    src = open(p).read()
    pattern = re.compile(
        r"^([ \t]*)case \.transferFromComputer:\n"
        r"(?:.*\n)*?"
        r"\1  \}\n"
        r"\1  \.onAppear \{ listState\.coversOnScreen\.insert\(\.transferFromComputer\) \}\n",
        re.M,
    )
    repl = r"\1case .transferFromComputer:\n\1  EmptyView()\n"
    out, n = pattern.subn(repl, src, count=1)
    if n == 0:
        print("WARN: MainView 未匹配到 transferFromComputer 分支，请人工确认", file=sys.stderr)
    else:
        open(p, "w").write(out)
        print("patched MainView.swift")


def strip_pbxproj():
    src = open(PBX).read()

    def drop_block(lines, start_pred):
        start = next((i for i, l in enumerate(lines) if start_pred(l)), None)
        if start is None:
            print("WARN: 未找到待删区块起点", file=sys.stderr)
            return lines
        depth = 0
        end = start
        while end < len(lines):
            depth += lines[end].count("{") - lines[end].count("}")
            if depth <= 0 and end > start:
                break
            end += 1
        if end >= len(lines):
            print("WARN: 未找到待删区块终点", file=sys.stderr)
            return lines
        return lines[:start] + lines[end + 1:]

    lines = src.split("\n")
    lines = drop_block(lines, lambda l: 'XCRemoteSwiftPackageReference "SwiftBrowserDrop" */ = {' in l)
    lines = drop_block(lines, lambda l: "/* BrowserDrop */ = {" in l and "XCSwiftPackageProductDependency" not in l
                       and "isa" not in l)
    text = "\n".join(lines)

    keep = []
    for line in text.split("\n"):
        if any(k in line for k in [
            "TransferViewModel.swift",
            "TransferView.swift",
            "BrowserDrop",
            "36A9F4BEB087DA6E3CDF1738",
            "213243F8DE7EB7B54868D7C9",
            "AF63FF5DBE1D839809595975",
            "C16DCA3135D8033FF7B22131",
            "2392E1F755DEABAFE3962A17",
            "1D49775FED3EBB3AF0030613",
            "09AA37BB263AAADA48B7F3BA",
            "A48D1FB2F61ADBDC9C38A836",
            "6B6FF31D9EA606728B7744A4",
        ]):
            continue
        keep.append(line)
    out = "\n".join(keep)
    if out.count("{") != out.count("}"):
        print("ERROR: pbxproj 花括号不平衡，放弃写入", file=sys.stderr)
        sys.exit(1)
    open(PBX, "w").write(out)
    print("patched project.pbxproj")


def strip_resolved():
    if not os.path.exists(RESOLVED):
        return
    data = json.load(open(RESOLVED))
    pins = [p for p in data.get("pins", []) if p.get("identity") != "swiftbrowserdrop"]
    if len(pins) != len(data.get("pins", [])):
        data["pins"] = pins
        json.dump(data, open(RESOLVED, "w"), indent=2, sort_keys=True)
        open(RESOLVED, "a").write("\n")
        print("patched Package.resolved")


if __name__ == "__main__":
    for f in FILES:
        drop_file(f)
    edit_appdelegate()
    edit_mainview()
    strip_pbxproj()
    strip_resolved()
