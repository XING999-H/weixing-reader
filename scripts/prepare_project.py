#!/usr/bin/env python3
"""在 CI 中准备 project.yml。

sherpa-onnx 框架和语音模型不随仓库分发（见 .gitignore），
CI 会从 Release 资产下载到本地。若下载失败，则移除 project.yml 里的
framework 依赖，让 App 继续以「系统语音」模式构建，避免整条流水线失败。
"""
import os
import re
import sys

PROJECT = "project.yml"
FRAMEWORK_DIR = os.path.join("Frameworks", "sherpa-onnx.xcframework")


def strip_framework_deps(text: str) -> str:
    # 删除 dependencies 段（从注释标记到 schemes: 之前）
    pattern = re.compile(
        r"\n    # 只在框架存在时才链接 sherpa.*?(?=\nschemes:)",
        re.S,
    )
    new_text, count = pattern.subn("\n", text)
    if count == 0:
        print("WARN: framework dependency block not found; leave project.yml untouched")
    return new_text


def main() -> int:
    if not os.path.exists(PROJECT):
        print("ERROR: project.yml not found")
        return 1

    with open(PROJECT, encoding="utf-8") as f:
        text = f.read()

    if os.path.isdir(FRAMEWORK_DIR):
        print("sherpa frameworks present: keep framework dependencies")
    else:
        print("sherpa frameworks missing: stripping framework dependencies")
        text = strip_framework_deps(text)
        with open(PROJECT, "w", encoding="utf-8") as f:
            f.write(text)

    # 报告 TTS 相关目录状态
    for path in ("Frameworks", os.path.join("WeixingReader", "Resources", "TTSModels")):
        if os.path.isdir(path):
            entries = os.listdir(path)
            print(f"{path}: {len(entries)} entries")
        else:
            print(f"{path}: missing")
    return 0


if __name__ == "__main__":
    sys.exit(main())