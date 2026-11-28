#!/bin/sh
# Fail when the read list in tools.nix drifts from the tools upstream marks read-only.
set -eu

server=$1
shift

actual=$(
	{
		printf '%s\n' \
			'{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"check-tools","version":"0"}}}' \
			'{"jsonrpc":"2.0","method":"notifications/initialized"}' \
			'{"jsonrpc":"2.0","id":2,"method":"tools/list"}'
		sleep 3
	} | GITHUB_PERSONAL_ACCESS_TOKEN=dummy "$server" stdio --toolsets=all |
		jq -r 'select(.id == 2) | .result.tools[] | select(.annotations.readOnlyHint == true) | .name' |
		sort
)
expected=$(printf '%s\n' "$@" | sort)

if [ "$actual" != "$expected" ]; then
	echo "tools.nix is out of date with the read-only tools upstream:" >&2
	printf '%s\n' "$expected" >expected.txt
	printf '%s\n' "$actual" >actual.txt
	diff -u expected.txt actual.txt >&2 || true
	exit 1
fi
