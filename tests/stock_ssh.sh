#!/bin/sh
# stock_ssh.sh SSH ARGUMENTS: OpenSSH reads the settings in the home directory of the account, whatever HOME says,
# so stock Git gets those of $HOME/.ssh by name, and after them what the client does without being told.
ssh=$1; shift
settings=$HOME/.ssh/stock.$$
sed "s#~/#$HOME/#g" "$HOME/.ssh/config" 2>/dev/null >"$settings"
echo 'Host *' >>"$settings"
grep -qi '^[[:blank:]]*identityfile' "$settings" || printf 'IdentityFile "%s/.ssh/id_ed25519"\n' "$HOME" >>"$settings"
printf '%s\n' "UserKnownHostsFile \"$HOME/.ssh/known_hosts\"" 'GlobalKnownHostsFile /dev/null' 'IdentityAgent none' 'IdentitiesOnly yes' \
	'BatchMode yes' >>"$settings"
exec "$ssh" -F "$settings" "$@"
