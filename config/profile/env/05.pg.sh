# shellcheck shell=bash

if [[ -n "${HOMEBREW_PREFIX:-}" && -d "$HOMEBREW_PREFIX/opt/libpq/bin" ]]; then
  [[ ":$PATH:" != *":$HOMEBREW_PREFIX/opt/libpq/bin:"* ]] && export PATH="$PATH:$HOMEBREW_PREFIX/opt/libpq/bin"
fi

export PSQLRC="$XDG_CONFIG_HOME/pg/psqlrc"
export PSQL_HISTORY="$XDG_STATE_HOME/pg/psql_history"
export PGPASSFILE="$XDG_CONFIG_HOME/pg/pgpass"
# export PGSERVICEFILE="$XDG_CONFIG_HOME/pg/pg_service.conf"

[[ -d "$XDG_CONFIG_HOME/pg" ]] || mkdir -p "$XDG_CONFIG_HOME/pg"
[[ -d "$XDG_STATE_HOME/pg" ]] || mkdir -p "$XDG_STATE_HOME/pg"
