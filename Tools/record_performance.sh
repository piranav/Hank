#!/bin/zsh
set -euo pipefail

project_root="${0:A:h:h}"
output_directory="${1:-${project_root}/Performance Traces}"
capture_plan="${project_root}/Tools/HankPerformance.xctraceplan.plist"
mkdir -p "${output_directory}"

template="$(plutil -extract template raw "${capture_plan}")"
time_limit="$(plutil -extract timeLimit raw "${capture_plan}")"

application_path="$(xcodebuild -project "${project_root}/Hank.xcodeproj" -scheme Hank -configuration Debug -showBuildSettings | awk '/TARGET_BUILD_DIR/{directory=$3} /WRAPPER_NAME/{name=$3} END{print directory "/" name}')"
if [[ ! -d "${application_path}" ]]; then
  print -u2 "Build Hank first, then run this script again."
  exit 1
fi

stamp="$(date +%Y%m%d-%H%M%S)"
xcrun xctrace record \
  --template "${template}" \
  --time-limit "${time_limit}" \
  --output "${output_directory}/Hank-${stamp}.trace" \
  --launch "${application_path}"
