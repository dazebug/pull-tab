# Run both in the build copy before stamping and in the verifier against the repository.
extension_version_name() (
    set -o pipefail
    cd "$1" || exit 1
    local version fingerprint
    if plutil -extract version_name json -o - manifest.json >/dev/null 2>&1; then
        echo "Unexpected version_name in the unstamped manifest" >&2
        exit 1
    fi
    version="$(plutil -extract version raw -o - manifest.json)" || exit 1
    fingerprint="$(
        find . -type f ! -name .DS_Store | LC_ALL=C sort |
        while IFS= read -r file; do
            shasum -a 256 "$file" || exit 1
        done | shasum -a 256
    )" || exit 1
    printf '%s (%s)\n' "$version" "${fingerprint:0:8}"
)

extension_manifest_with_version() {
    awk -v name="$2" '
        { print }
        /^  "version": "([0-9]+\.)*[0-9]+",$/ {
            printf "  \"version_name\": \"%s\",\n", name
            inserted++
        }
        END { if (inserted != 1) exit 1 }
    ' "$1"
}
