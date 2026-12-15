#!/bin/zsh
set -e
cd "${0:A:h}"
./mac test
./mac stage --selftest
