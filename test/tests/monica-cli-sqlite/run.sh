#!/bin/bash
set -eo pipefail

dir="$(dirname "$(readlink -f "$BASH_SOURCE")")"

image="$1"

if docker image inspect --format '{{ join .Config.Env "\n" }}' "$image" | grep '^MONICA_VERSION=v4\.' > /dev/null; then
	# Skip testing for version 4 (not compatible with SQLite)
	exit 0
fi

cid="$(docker run -d \
	-e DB_CONNECTION=sqlite \
	-e DB_DATABASE=/var/www/html/storage/database.sqlite \
	"$image")"
trap "docker rm -vf $cid > /dev/null" EXIT

_artisan() {
	docker exec "$cid" php artisan "$@"
}

# returns success when all database migrations are finished
_migrate_done() {
	local status
	status="$(_artisan migrate:status)"
	if grep -q ' Ran' <<<"$status" && ! grep -q ' Pending' <<<"$status"; then
		return 0
	fi
	return 1
}

# check artisan command for specific output; print and error when not found
_artisan_test() {
	local match="$1"; shift
	output="$(_artisan "$@")"
	if ! grep -iq "$match" <<<"$output"; then
		echo "Match: '$match' not found in: $output"
		return 1
	fi
}

# Give some time to install
. "$dir/../../retry.sh" --tries 30 '_migrate_done'

# Check if installation is complete
_artisan db:show > /dev/null
. "$dir/../../retry.sh" --tries 5 -- _artisan_test 'No scheduled commands are ready to run.' schedule:run
