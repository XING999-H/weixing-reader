此目录用于存放离线 TTS 语音模型（仓耳/piper 中文语音）。

模型文件体积较大且部分为个人授权，**不纳入版本库**。
CI 构建时通过 GitHub Secrets 注入：
  - 把模型目录打包成 tar.gz
  - base64 编码后存入仓库 Secret：TTS_MODELS_TARGZ_B64
  - workflow 中解码解压到本目录

本地构建方式：把模型文件直接放入本目录各子目录：
  TTSModels/xiao_ya/zh_CN-xiao_ya-medium.onnx  (+ lexicon.txt, tokens.txt, *.fst)
  TTSModels/chaowen/zh_CN-chaowen-medium.onnx  (+ lexicon.txt, tokens.txt, *.fst)