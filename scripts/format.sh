#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
xcrun swift-format format --in-place --recursive \
  SketchGuide Packages/SketchCore/Sources Packages/SketchCore/Tests Packages/SketchCore/Package.swift
