#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/SudokuGeneration.XXXXXX")
# Print before compilation so failed runs are also easy to inspect. Keep stdout for metrics.
printf 'Retaining generation audit artifacts: %s\n' "$work" >&2
swiftc -O -module-cache-path "$work/ModuleCache" SudokuGame/Core/{Board,BruteSolver,Difficulty,HumanSolver,LogicSolver,PuzzleFactory,Techniques}.swift SudokuGame/State/Models.swift tools/GenerationAudit.swift -o "$work/check"
"$work/check" "$@"
