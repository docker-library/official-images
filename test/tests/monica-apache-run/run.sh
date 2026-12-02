#!/bin/bash
set -eo pipefail

dir="$(dirname "$(readlink -f "$BASH_SOURCE")")"

image="$1"

cid="$(docker run -d \
	-e DB_CONNECTION=sqlite \
	-e DB_DATABASE=/var/www/html/database/database.sqlite \
	"$image")"
trap "docker rm -vf $cid > /dev/null" EXIT

_request() {
	local method="$1"
	shift

	local url="${1#/}"
	shift

	docker run --rm --link "$cid":apache "$image" \
		curl -fsL -X"$method" "$@" "http://apache/$url"
}

# Make sure that Apache is listening and ready
. "$dir/../../retry.sh" --tries 30 '_request GET /login --output /dev/null'

# Check that we can request / and that it contains the pattern "Monica" somewhere
_request GET '/login' | grep -i "Monica" > /dev/null
