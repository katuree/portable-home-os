#!/bin/bash
# Start a vision-capable llama-server (Qwen3.6 + mmproj) on port 18090
DIR='D:/soft/LMstudio/models/lmstudio-community/Qwen3.6-35B-A3B-GGUF'
"G:/AI/llama-mtp/build/bin/Release/llama-server.exe" \
  --model "$DIR/Qwen3.6-35B-A3B-Q4_K_M.gguf" \
  --mmproj "$DIR/mmproj-Qwen3.6-35B-A3B-BF16.gguf" \
  --port 18090 \
  --n-gpu-layers 99 \
  --ctx-size 4096
