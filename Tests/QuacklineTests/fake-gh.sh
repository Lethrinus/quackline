#!/bin/sh
# Stands in for `gh api -i <path> [-H "If-None-Match: …"]`.
[ "$1 $2" = "api -i" ] || exit 9
case "$3" in
signed-out) echo "To get started with GitHub CLI, please run:  gh auth login" >&2; exit 4 ;;
esac
if [ "$5" = 'If-None-Match: W/"one"' ]; then
  printf 'HTTP/2.0 304 Not Modified\r\nX-Ratelimit-Remaining: 4000\r\n\r\n'
  echo "gh: HTTP 304" >&2
  exit 1
fi
printf 'HTTP/2.0 200 OK\r\nEtag: W/"one"\r\nX-Ratelimit-Limit: 5000\r\nX-Ratelimit-Remaining: 4001\r\nX-Ratelimit-Reset: 1800000000\r\n\r\n{"a":"b\\n\\nc"}'
