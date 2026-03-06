#!/bin/bash
set -e

echo "Building STTLocal..."
swift build -c release

echo "Stopping STTLocal..."
pkill -f "STTLocal.app" 2>/dev/null || true
sleep 1

echo "Deploying..."
cp /Users/fabhiantomaoludyo/development/stt-local/.build/release/STTLocal \
  "$HOME/Applications/STTLocal.app/Contents/MacOS/STTLocal"

echo "Launching STTLocal..."
open "$HOME/Applications/STTLocal.app"
