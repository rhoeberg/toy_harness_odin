#!/usr/bin/env bash
# Usage: ./build.sh [run|release]
set -euo pipefail
cd "$(dirname "$0")"

mkdir -p bin
OUT=bin/toy-harness

case "${1:-}" in
	release) odin build src -out:"$OUT" -o:speed ;;
	run)     odin run src -out:"$OUT" -debug ;;
	*)       odin build src -out:"$OUT" -debug ;;
esac
