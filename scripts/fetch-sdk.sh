#!/usr/bin/env bash
# Download the syntax-workout-sdk release named by sdk/syntax-workout-sdk.rev.
#
# The tag is sdk-<40-hex-sha>. Assets are checked against sdk/SHA256SUMS, then
# unpacked to the paths the iOS and Android projects already use. A second run
# does no network I/O when the cached assets and every unpacked file still match
# the checksums recorded for this pin.
#
set -euo pipefail

read_pin() {
  local file=$1
  local pin
  if [[ ! -f "$file" ]]; then
    echo "missing pin file: $file" >&2
    exit 1
  fi
  pin=$(tr -d '[:space:]' < "$file")
  if [[ ! "$pin" =~ ^[0-9a-f]{40}$ ]]; then
    echo "pin file must contain one lowercase 40-character SHA: $file" >&2
    exit 1
  fi
  printf '%s' "$pin"
}

require_sums() {
  local sums=$1
  local pin=$2
  local recorded head name
  if [[ ! -f "$sums" ]]; then
    echo "missing sdk/SHA256SUMS" >&2
    exit 1
  fi
  recorded=$(grep -E -m 1 '^source_commit: ' "$sums" | awk '{print $2}')
  head=$(grep -E -m 1 '^head_sha: ' "$sums" | awk '{print $2}')
  if [[ "$recorded" != "$pin" || "$head" != "$pin" ]]; then
    echo "sdk/SHA256SUMS is not pinned revision $pin" >&2
    exit 1
  fi
  for name in SyntaxWorkoutFFI.xcframework.zip syntax_workout_uniffi.swift syntax-workout-android.zip; do
    if ! grep -E -q "^[0-9a-f]{64}  ${name}$" "$sums"; then
      echo "sdk/SHA256SUMS is missing ${name}" >&2
      exit 1
    fi
  done
}

hash_file() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | awk '{print $1}'
  else
    echo "sha256sum or shasum is required" >&2
    exit 1
  fi
}

cache_ready() {
  local hash name
  [[ -f "$cache/SHA256SUMS" ]] || return 1
  cmp -s "$cache/SHA256SUMS" "$sums" || return 1
  while read -r hash name; do
    [[ -n "$hash" ]] || continue
    [[ -f "$cache/$name" ]] || return 1
    [[ "$(hash_file "$cache/$name")" == "$hash" ]] || return 1
  done < <(grep -E '^[0-9a-f]{64}  ' "$sums")
}

swift_matches() {
  local expected actual
  expected=$(awk '$2 == "syntax_workout_uniffi.swift" { print $1 }' "$sums")
  [[ -n "$expected" && -f "$root/sdk/generated/syntax_workout_uniffi.swift" ]] || return 1
  actual=$(hash_file "$root/sdk/generated/syntax_workout_uniffi.swift")
  [[ "$actual" == "$expected" ]]
}

destinations_present() {
  [[ -f "$root/sdk/SyntaxWorkoutFFI.xcframework/ios-arm64/libsyntax_workout_uniffi.a" ]] \
    && [[ -f "$root/sdk/SyntaxWorkoutFFI.xcframework/ios-arm64-simulator/libsyntax_workout_uniffi.a" ]] \
    && [[ -f "$root/android/sdk/jniLibs/arm64-v8a/libsyntax_workout_uniffi.so" ]] \
    && [[ -f "$root/android/sdk/jniLibs/x86_64/libsyntax_workout_uniffi.so" ]] \
    && [[ -f "$root/android/sdk/kotlin/com/yuanjiasu/syntax/sdk/syntax_workout_uniffi.kt" ]]
}

unpacked_paths() {
  if [[ -d "$root/sdk/SyntaxWorkoutFFI.xcframework" ]]; then
    find "$root/sdk/SyntaxWorkoutFFI.xcframework" -type f | sort
  fi
  printf '%s\n' \
    "$root/android/sdk/jniLibs/arm64-v8a/libsyntax_workout_uniffi.so" \
    "$root/android/sdk/jniLibs/x86_64/libsyntax_workout_uniffi.so" \
    "$root/android/sdk/kotlin/com/yuanjiasu/syntax/sdk/syntax_workout_uniffi.kt" \
    "$root/sdk/generated/syntax_workout_uniffi.swift"
}

write_stamp() {
  local path rel
  {
    grep -E '^[0-9a-f]{64}  ' "$sums"
    echo "unpacked:"
    while IFS= read -r path; do
      [[ -n "$path" && -f "$path" ]] || return 1
      rel=${path#"$root"/}
      printf '%s  %s\n' "$(hash_file "$path")" "$rel"
    done < <(unpacked_paths)
  } > "$stamp"
}

stamp_matches() {
  local assets count hash rel actual
  [[ -f "$stamp" ]] || return 1
  assets=$(mktemp)
  grep -E '^[0-9a-f]{64}  ' "$sums" > "$assets"
  count=$(wc -l < "$assets" | tr -d ' ')
  if ! head -n "$count" "$stamp" | cmp -s - "$assets"; then
    rm -f "$assets"
    return 1
  fi
  rm -f "$assets"
  [[ $(grep -c 'ios-arm64/libsyntax_workout_uniffi\.a$' "$stamp") -eq 1 ]] || return 1
  [[ $(grep -c 'ios-arm64-simulator/libsyntax_workout_uniffi\.a$' "$stamp") -eq 1 ]] || return 1
  [[ $(grep -c 'jniLibs/.*/libsyntax_workout_uniffi\.so$' "$stamp") -eq 2 ]] || return 1
  while read -r hash rel; do
    [[ -n "$hash" ]] || continue
    [[ -f "$root/$rel" ]] || return 1
    actual=$(hash_file "$root/$rel")
    [[ "$actual" == "$hash" ]] || return 1
  done < <(awk '/^unpacked:$/{f=1; next} f && /^[0-9a-f]{64}  /{print}' "$stamp")
}

tree_ready() {
  destinations_present && swift_matches && stamp_matches
}

download_release() {
  local name
  for name in SHA256SUMS SyntaxWorkoutFFI.xcframework.zip syntax_workout_uniffi.swift syntax-workout-android.zip; do
    curl --fail --silent --show-error --location --retry 3 \
      -o "$cache/$name" "https://github.com/$repo/releases/download/$tag/$name"
  done
}

verify_cached_hashes() {
  local hash name actual
  while read -r hash name; do
    [[ -n "$hash" ]] || continue
    actual=$(hash_file "$cache/$name")
    if [[ "$actual" != "$hash" ]]; then
      echo "checksum mismatch for ${name}" >&2
      exit 1
    fi
  done < <(grep -E '^[0-9a-f]{64}  ' "$sums")
}

assert_zip_members() {
  python3 - "$1" "$2" <<'PY'
import sys
import zipfile

kind, path = sys.argv[1], sys.argv[2]
with zipfile.ZipFile(path) as archive:
    names = [info.filename for info in archive.infolist() if not info.is_dir()]

def unsafe(name):
    parts = name.split("/")
    return name.startswith("/") or "\\" in name or ".." in parts

if any(unsafe(name) for name in names):
    raise SystemExit("unsafe path in " + path)
if kind == "android":
    expect = {
        "jniLibs/arm64-v8a/libsyntax_workout_uniffi.so",
        "jniLibs/x86_64/libsyntax_workout_uniffi.so",
        "kotlin/com/yuanjiasu/syntax/sdk/syntax_workout_uniffi.kt",
    }
    if set(names) != expect:
        raise SystemExit("unexpected Android SDK archive members")
elif kind == "ios":
    plist = "SyntaxWorkoutFFI.xcframework/Info.plist"
    if plist not in names:
        raise SystemExit("XCFramework archive is missing Info.plist")
    for name in names:
        if name != "syntax_workout_uniffi.swift" and not name.startswith("SyntaxWorkoutFFI.xcframework/"):
            raise SystemExit("unexpected XCFramework archive member: " + name)
else:
    raise SystemExit("unknown archive kind")
PY
}

unpack_ios() {
  local stage=$1
  rm -rf "$root/sdk/SyntaxWorkoutFFI.xcframework"
  mv "$stage/SyntaxWorkoutFFI.xcframework" "$root/sdk/SyntaxWorkoutFFI.xcframework"
  mkdir -p "$root/sdk/generated"
  cp "$cache/syntax_workout_uniffi.swift" "$root/sdk/generated/syntax_workout_uniffi.swift"
}

unpack_android() {
  python3 -m zipfile -e "$cache/syntax-workout-android.zip" "$root/android/sdk"
}

install_tree() {
  local stage
  assert_zip_members ios "$cache/SyntaxWorkoutFFI.xcframework.zip"
  assert_zip_members android "$cache/syntax-workout-android.zip"
  # The Android runner has Python and does not have unzip.
  stage=$(mktemp -d)
  python3 -m zipfile -e "$cache/SyntaxWorkoutFFI.xcframework.zip" "$stage"
  unpack_ios "$stage"
  rm -rf "$stage"
  unpack_android
  if ! swift_matches; then
    echo "unpacked Swift does not match sdk/SHA256SUMS" >&2
    exit 1
  fi
  if ! destinations_present; then
    echo "SDK archive did not unpack to the iOS and Android paths" >&2
    exit 1
  fi
}

main() {
  local root pin sums cache stamp tag repo
  root=$(cd "$(dirname "$0")/.." && pwd)
  pin=$(read_pin "$root/sdk/syntax-workout-sdk.rev")
  sums="$root/sdk/SHA256SUMS"
  cache="$root/sdk/.release-cache"
  stamp="$root/sdk/.fetch-stamp"
  tag="sdk-${pin}"
  repo="sqminus/syntax-workout-sdk"
  require_sums "$sums" "$pin"
  mkdir -p "$cache"
  if cache_ready && tree_ready; then
    echo "pinned SDK ${pin} already matches sdk/SHA256SUMS"
    exit 0
  fi
  if ! cache_ready; then
    download_release
    if ! cmp -s "$cache/SHA256SUMS" "$sums"; then
      echo "sdk/SHA256SUMS does not match the ${tag} release of ${repo}" >&2
      exit 1
    fi
    verify_cached_hashes
  fi
  if ! tree_ready; then
    install_tree
  fi
  write_stamp
  echo "fetched SDK ${pin}"
}

main "$@"
