# shellcheck shell=bash
warn() {
  echo "::warning::$*"
}

event_value() {
  node -p "const e = JSON.parse(require('fs').readFileSync(process.env.GITHUB_EVENT_PATH, 'utf8')); String(($1) ?? '')"
}

fence_for() {
  local longest n
  longest=$(grep -o '`\+' "$1" | awk '{ if (length($0) > m) m = length($0) } END { print m + 0 }')
  n=$((longest + 1))
  [ "$n" -lt 3 ] && n=3
  printf '%*s' "$n" '' | tr ' ' '`'
}

# Cuts at a line boundary and closes a code fence left open by the cut.
# LC_ALL=C counts bytes, which never undercounts characters.
truncate_markdown() {
  LC_ALL=C awk -v limit="$2" '
    {
      n += length($0) + 1
      if (n > limit) { cut = 1; exit }
      if (match($0, /^`+/) && RLENGTH >= 3) {
        if (fence == "") fence = substr($0, 1, RLENGTH)
        else if (RLENGTH >= length(fence) && $0 ~ /^`+$/) fence = ""
      }
      print
    }
    END { if (fence != "") print fence; exit cut }
  ' "$1"
}
