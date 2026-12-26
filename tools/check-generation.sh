#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -f "$work/check"; rmdir "$work"' EXIT
swiftc -O -module-cache-path "${TMPDIR:-/tmp}/SudokuSwiftModules" SudokuGame/Core/{Board,BruteSolver,Difficulty,HumanSolver,LogicSolver,PuzzleFactory,Techniques}.swift SudokuGame/State/{Models,HomeDifficultyStyle}.swift tools/GenerationAudit.swift -o "$work/check"
"$work/check" "$@"
