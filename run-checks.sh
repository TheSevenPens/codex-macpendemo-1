#!/bin/zsh
set -e
cd "${0:A:h}"
if grep -nE "import (AppKit|Cocoa|SwiftUI|Metal)|NS(Window|View|Event|Screen|App)|CACurrentMediaTime|Date\.now" shared/*.swift; then
  echo "AR2 platform dependency in Core" >&2
  exit 1
fi
./mac test
./mac stage --selftest
./mac tester --selftest
./mac studio --selftest
./mac paint --selftest
./mac depth --selftest
./mac brushes --selftest
./mac selections --selftest
./mac tabs --selftest
