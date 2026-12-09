#!/usr/bin/env python3
"""在 CI 中准备 project.yml。

sherpa-onnx 框架和语音模型不随仓库分发（见 .gitignore），
CI 会从 Release 资产下载到本地。若下载失败，则删除 project.yml 中
`# ---- SHERPA_BEGIN ----` 到 `# ---- SHERPA_END ----` 之间的全部内容，
让 App 以「系统语音」模式继续构建，避免整条流水线因缺少可选依赖而失败。
"""
import os
import sys

PROJECT = "project.yml"
SHERPA_FW = os.path.join("Frameworks", "sherpa-onnx.xcframework")
ORT_FW = os.path.join("Frameworks", "onnxruntime.xcframework")
BEGIN = "# ---- SHERPA_BEGIN ----"
END = "# ---- SHERPA_END ----"


def strip_sherpa_block(text: str) -> str:
    start = text.find(BEGIN)
    finish = text.find(END)
    if start < 0 or finish < 0 or finish < start:
        print("WARN: SHERPA markers not found; project.yml left unchanged")
        return text
    # 保留 END 之后的内容
    return text[:start] + text[finish + len(END):]


def main() -> int:
    if not os.path.exists(PROJECT):
        print("ERROR: project.yml not found")
        return 1

    with open(PROJECT, encoding="utf-8") as f:
        text = f.read()

    have_fw = os.path.isdir(SHERPA_FW) and os.path.isdir(ORT_FW)
    if have_fw:
        print("sherpa frameworks present: keep sherpa settings")
        for path in (SHERPA_FW, ORT_FW):
            lib = os.path.join(path, "ios-arm64")
            if os.path.isdir(lib):
                print(f"  {path}/ios-arm64 -> {sorted(os.listdir(lib))}")
    else:
        print("sherpa frameworks missing: stripping sherpa settings (system voice only)")
        text = strip_sherpa_block(text)
        with open(PROJECT, "w", encoding="utf-8") as f:
            f.write(text)

    for path, label in (
        ("Frameworks", "frameworks"),
        (os.path.join("WeixingReader", "Resources", "TTSModels"), "models"),
    ):
        if os.path.isdir(path):
            entries = [e for e in os.listdir(path) if not e.startswith(".")]
            print(f"{label}: {len(entries)} entries -> {', '.join(sorted(entries))}")
        else:
            print(f"{label}: missing")

    return 0


if __name__ == "__main__":
    sys.exit(main())