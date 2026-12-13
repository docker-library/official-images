#!/bin/bash
set -eo pipefail

dir="$(dirname "$(readlink -f "$BASH_SOURCE")")"

image="$1"

if docker image inspect --format '{{ join .Config.Env "\n" }}' "$image" | grep '^MONICA_VERSION=v4\.' > /dev/null; then
	# Skip testing for version 4 (not compatible with PostgreSQL)
	exit 0
fi

dbImage='postgres:18-alpine'
# ensure the dbImage is ready and available
if ! docker image inspect "$dbImage" &> /dev/null; then
	docker pull "$dbImage" > /dev/null
fi
dbPass="test-$RANDOM-password-$RANDOM-$$"
dbName="test-$RANDOM-db"
dbUsr="test-$RANDOM-db"

# Create an instance of the container-under-test
dbCid="$(docker run -d \
	-e POSTGRES_DB="$dbName" \
	-e POSTGRES_USER="$dbUsr" \
	-e POSTGRES_PASSWORD="$dbPass" \
	"$dbImage")"
trap "docker rm -vf $dbCid > /dev/null" EXIT

cid="$(docker run -d \
	--link "$dbCid":db \
	-e DB_HOST=db \
	-e DB_CONNECTION=pgsql \
	-e DB_DATABASE="$dbName" \
	-e DB_USERNAME="$dbUsr" \
	-e DB_PASSWORD="$dbPass" \
	"$image")"
trap "docker rm -vf $cid $dbCid > /dev/null" EXIT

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
