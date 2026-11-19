#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
xcrun swift-format format --in-place --recursive \
  Folio Packages/FolioCore/Sources Packages/FolioCore/Tests Packages/FolioCore/Package.swift
