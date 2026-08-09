#!/bin/zsh
set -euo pipefail

project_root="${0:A:h:h}"
version="0.4.1-beta.1"
identity="Hank Beta"
output_directory="${1:-${project_root}/Release Artifacts}"
app_name="Hank.app"
dmg_name="Hank-${version}-arm64.dmg"
zip_name="Hank-${version}-arm64.zip"

available_identities="$(security find-identity -v -p codesigning)"
if [[ "${available_identities}" != *"\"${identity}\""* ]]; then
  print -u2 "Missing valid '${identity}' code-signing identity. See Documentation/BETA.md."
  exit 2
fi

mkdir -p "${output_directory}"
for artifact in "${output_directory}/${dmg_name}" "${output_directory}/${zip_name}"; do
  if [[ -e "${artifact}" ]]; then
    print -u2 "Refusing to overwrite existing artifact: ${artifact}"
    exit 3
  fi
done

temporary_directory="$(mktemp -d "${TMPDIR:-/tmp}/hank-beta.XXXXXX")"
trap 'rm -rf -- "${temporary_directory}"' EXIT

"${project_root}/Tools/regenerate_project.sh"
xcodebuild \
  -project "${project_root}/Hank.xcodeproj" \
  -target Hank \
  -configuration Release \
  -clonedSourcePackagesDirPath "${temporary_directory}/SourcePackages" \
  CODE_SIGN_STYLE=Manual \
  CODE_SIGN_IDENTITY="${identity}" \
  CLANG_ENABLE_CODE_COVERAGE=NO \
  GCC_GENERATE_TEST_COVERAGE_FILES=NO \
  GCC_INSTRUMENT_PROGRAM_FLOW_ARCS=NO \
  ARCHS=arm64 \
  ONLY_ACTIVE_ARCH=YES \
  EXCLUDED_ARCHS=x86_64 \
  SYMROOT="${temporary_directory}/Build" \
  OBJROOT="${temporary_directory}/Intermediates" \
  build

product="${temporary_directory}/Build/Release/${app_name}"
codesign --verify --deep --strict --verbose=2 "${product}"
release_entitlements="$(codesign --display --entitlements - "${product}" 2>/dev/null)"
if [[ "${release_entitlements}" == *"com.apple.security.get-task-allow"* ]]; then
  print -u2 "Release build unexpectedly contains the debug get-task-allow entitlement."
  exit 5
fi
if [[ "$(lipo -archs "${product}/Contents/MacOS/Hank")" != "arm64" ]]; then
  print -u2 "Release executable is not arm64-only."
  exit 4
fi
release_symbols="$(nm -gU "${product}/Contents/MacOS/Hank")"
if [[ "${release_symbols}" == *"__llvm_profile_runtime"* ]]; then
  print -u2 "Release executable unexpectedly contains LLVM coverage instrumentation."
  exit 6
fi

staging="${temporary_directory}/DMG"
mkdir -p "${staging}"
ditto "${product}" "${staging}/${app_name}"
ln -s /Applications "${staging}/Applications"
hdiutil create \
  -volname "Hank ${version}" \
  -srcfolder "${staging}" \
  -format UDZO \
  "${output_directory}/${dmg_name}"
ditto -c -k --sequesterRsrc --keepParent "${product}" "${output_directory}/${zip_name}"

(
  cd "${output_directory}"
  shasum -a 256 "${dmg_name}" "${zip_name}" > SHA256SUMS.txt
  {
    print "Hank ${version} signature and entitlement report"
    print "Generated: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
    print
    codesign --display --verbose=4 "${product}" 2>&1
    print
    codesign --display --entitlements - "${product}" 2>&1
    print
    print "Verification:"
    codesign --verify --deep --strict --verbose=4 "${product}" 2>&1
  } > SIGNATURE_REPORT.txt
)

print "Created beta artifacts in ${output_directory}"
