#!/usr/bin/env bash
# Build logstats. BUILD_CLEAN=1 forces a from-scratch build.
set -euo pipefail
cd "$(dirname "$0")"

export GOCACHE="$PWD/.gocache"
export GOPATH="$PWD/.gopath"
export GO111MODULE=on
export CGO_ENABLED=0

if [ "${BUILD_CLEAN:-0}" = "1" ]; then
  rm -rf logstats .gocache .gopath
  rm -f go.sum
fi

mkdir -p .gocache .gopath
go build -trimpath -buildvcs=false -o logstats .
chmod +x logstats
