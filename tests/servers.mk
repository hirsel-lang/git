# Real servers on loopback: OpenSSH's `sshd`, run by the current user, and stock `git http-backend` behind TLS.
# Keys, certificates and settings are made for the run under target/, and nothing of the user's own is read:
# stock Git gets an `ssh` with its own settings file, since OpenSSH looks in the home directory whatever HOME says.
# The servers end when the shell that started them does, however that ends.
# On macOS a program can't be given an authority of its own, so only SSH runs there.
GIT_HTTPS ?=
.PHONY: git-https
git-https:
	@mkdir -p target; cd tools && "$${HIRSEL:-hirsel}" build git_https --frozen --grant 'Exec=host' -o ../target/git_https

.PHONY: transport-interop
transport-interop: stock-git $(if $(WORDING),,wording) $(if $(GIT_HTTPS)$(filter Darwin,$(shell uname -s)),,git-https)
	@set -eu; mkdir -p target; \
	serve=$(or $(GIT_HTTPS),target/git_https); serve=$$(cd "$$(dirname "$$serve")" && pwd)/$$(basename "$$serve"); \
	root=$$(cd "$$(mktemp -d target/servers.XXXXXX)" && pwd -P); \
	mkfifo "$$root/held"; : >"$$root/pids"; \
	(cat "$$root/held"; for pid in $$(cat "$$root/pids"); do kill "$$pid"; done) >/dev/null 2>&1 & \
	exec 8>"$$root/held"; \
	trap 'code=$$?; exec 8>&-; wait; exit $$code' EXIT; trap 'exit 1' HUP INT TERM; \
	unset GIT_SSH GIT_SSH_COMMAND GIT_SSH_VARIANT SSH_AUTH_SOCK http_proxy https_proxy HTTPS_PROXY all_proxy ALL_PROXY; \
	unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES; \
	mkdir "$$root/ssh" "$$root/bin" "$$root/home"; \
	for name in ssh/id_ed25519 host; do ssh-keygen -q -t ed25519 -N '' -C test -f "$$root/$$name"; done; \
	printf '%s\n' '#!/bin/sh' "export HOME='$$root/home' PATH='$$PATH' LC_ALL=C GIT_CONFIG_NOSYSTEM=1" \
		"export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.directory GIT_CONFIG_VALUE_0='*'" \
		'exec sh -c "$$SSH_ORIGINAL_COMMAND"' >"$$root/run"; \
	printf '%s\n' '#!/bin/sh' "exec '$$(command -v ssh)' -F '$$root/ssh_config' \"\$$@\"" >"$$root/bin/ssh"; \
	chmod +x "$$root/run" "$$root/bin/ssh"; \
	printf '%s\n' "IdentityFile \"$$root/ssh/id_ed25519\"" 'IdentitiesOnly yes' 'IdentityAgent none' 'BatchMode yes' \
		"UserKnownHostsFile \"$$root/ssh/known_hosts\"" 'GlobalKnownHostsFile /dev/null' 'StrictHostKeyChecking yes' >"$$root/ssh_config"; \
	sshd=$$(PATH="$$PATH:/usr/sbin" command -v sshd) || { echo "No sshd here: install OpenSSH's server" >&2; exit 1; }; \
	try=0; ready=; \
	while test -z "$$ready"; do \
		try=$$((try + 1)); test "$$try" -le 20 || { cat "$$root/log" >&2; echo "sshd does not start" >&2; exit 1; }; \
		port=$$((20000 + ($$$$ + try * 997) % 12000)); \
		printf '%s\n' "Port $$port" 'ListenAddress 127.0.0.1' "HostKey \"$$root/host\"" "AuthorizedKeysFile \"$$root/ssh/id_ed25519.pub\"" \
			'PidFile none' 'StrictModes no' 'UsePAM no' 'PasswordAuthentication no' 'KbdInteractiveAuthentication no' \
			'PermitUserRC no' 'AcceptEnv GIT_PROTOCOL' "ForceCommand '$$root/run'" 'MaxStartups 100' >"$$root/sshd_config"; \
		"$$sshd" -D -e -f "$$root/sshd_config" 2>"$$root/log" 8>&- & \
		pid=$$!; polls=0; \
		while kill -0 "$$pid" 2>/dev/null && test "$$polls" -lt 100; do \
			if grep -q 'Server listening' "$$root/log"; then ready=yes; echo "$$pid" >>"$$root/pids"; break; fi; \
			polls=$$((polls + 1)); sleep 0.1; \
		done; \
		test -n "$$ready" || kill "$$pid" 2>/dev/null || :; \
	done; \
	echo "[127.0.0.1]:$$port $$(cut -d' ' -f1,2 "$$root/host.pub")" >"$$root/ssh/known_hosts"; \
	export SERVERS="$$root" PATH="$$root/bin:$$PATH"; \
	tables() { $(MAKE) --no-print-directory TABLES=remotes PART=1/1 AT="$$1" worktree-interop 8>&-; }; \
	code=0; \
	tables "ssh://$$(id -un)@127.0.0.1:$$port" || code=1; \
	test "$$(uname -s)" != Darwin || exit $$code; \
	here=$$PWD; cd "$$root"; \
	ec='-newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes'; \
	{ \
		openssl req -x509 $$ec -keyout ca.key -out ca.pem -days 2 -subj '/CN=Test authority' && \
		openssl req $$ec -keyout site.pem -out site.csr -subj /CN=localhost && \
		printf '%s\n' 'subjectAltName=DNS:localhost' 'extendedKeyUsage=serverAuth' >site.ext && \
		openssl x509 -req -in site.csr -CA ca.pem -CAkey ca.key -CAcreateserial -days 2 -extfile site.ext -outform DER -out site.der && \
		openssl pkcs8 -topk8 -nocrypt -in site.pem -outform DER -out site.key; \
	} >openssl.log 2>&1 || { cat openssl.log >&2; exit 1; }; \
	mkfifo port; \
	HOME="$$root/home" LC_ALL=C GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.directory GIT_CONFIG_VALUE_0='*' \
		"$$serve" site.der site.key <held >port 8>&- & \
	read -r port <port; cd "$$here"; \
	export GIT_SSL_CAINFO="$$root/ca.pem" SSL_CERT_FILE="$$root/ca.pem"; \
	tables "https://localhost:$$port" || code=1; \
	exit $$code
