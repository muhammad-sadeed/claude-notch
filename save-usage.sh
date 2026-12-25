#!/bin/bash
# Claude Code statusLine hook: saves rate_limits from stdin for ClaudeNotch.
exec >/dev/null 2>&1
PATH="$PATH:/usr/bin:/bin:/opt/homebrew/bin:/usr/local/bin"
out="${CLAUDE_NOTCH_USAGE_FILE:-$HOME/Library/Application Support/ClaudeNotch/usage.json}"

input=$(cat)
old=$(jq -c . "$out") || old=null

# An idle session can report stale numbers, so merge each window instead of overwriting.
new=$(jq -c --argjson old "${old:-null}" '
  def win: if type == "object" and (.used_percentage | type) == "number"
    then {used_percentage, resets_at: ((.resets_at | numbers) // null)} else null end;
  def merge($o; $n):
    if $n == null then $o elif $o == null then $n
    else (($n.resets_at // 0) - ($o.resets_at // 0)) as $later
    | if $later > 60 or ($later >= -60 and $n.used_percentage > $o.used_percentage) then $n else $o end
    end;
  (.rate_limits | objects) as $r
  | ($r.five_hour | win) as $five | ($r.seven_day | win) as $seven
  | select($five or $seven)
  | (($old | objects) // {}) as $o
  | {five_hour: merge($o.five_hour | win; $five),
     seven_day: merge($o.seven_day | win; $seven),
     updated_at: (now | floor)}
' <<<"$input") || exit 0
[ -n "$new" ] || exit 0

mkdir -p "$(dirname "$out")" || exit 0
tmp=$(mktemp "$out.XXXXXX") || exit 0
{ printf '%s\n' "$new" >"$tmp" && mv -f "$tmp" "$out"; } || rm -f "$tmp"
exit 0
