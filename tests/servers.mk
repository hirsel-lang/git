# Real servers on loopback: OpenSSH's `sshd`, run by the current user, and stock `git http-backend` behind TLS.
# Server keys, certificates and settings are made for the run under target/, and nothing of the user's own is read:
# stock Git gets an `ssh` with its own settings file, since OpenSSH looks in the home directory whatever HOME says.
# A newer sshd turns an address away for a while after refused logins, which PerSourcePenalties prevents.
# The first five origins include three bad certificates. Two proxies reach the first origin.
# The last three listeners test client authentication at the origin and separately at the proxy.
# tests/clients contains only synthetic loopback identities. The server pins their test authority.
# Each `git http-backend` has a log of its own, since it writes a line in pieces that could join a line of another process.
# The servers end when the shell that started them does, however that ends.
# On macOS a program can't be given an authority of its own, so only SSH runs there.
GIT_HTTPS ?=
.PHONY: git-https
git-https:
	@set -eu; mkdir -p target; \
	case "$$(uname -s)-$$(uname -m)" in \
		Linux-x86_64) approve=sha256:a589e5257d415dd0868793aff9bd84fbeddd035aaaea51f85fac27c2bf466a10 ;; \
		Linux-aarch64|Linux-arm64) approve=sha256:740c6882f8032bb3bfea70577574ac5225109a236a2675d95a5292001b26022a ;; \
		*) echo "Unsupported host for git_https approval digest: $$(uname -s)-$$(uname -m)" >&2; exit 1 ;; \
	esac; \
	"$${HIRSEL:-hirsel}" build tools/git_https --frozen --grant 'Exec=host' --approve "$$approve" -o target/git_https

.PHONY: transport-interop
transport-interop: stock-git $(if $(WORDING),,wording) $(if $(GIT_HTTPS)$(filter Darwin,$(shell uname -s)),,git-https)
	@set -eu; mkdir -p target; \
	serve=$(or $(GIT_HTTPS),target/git_https); serve=$$(cd "$$(dirname "$$serve")" && pwd)/$$(basename "$$serve"); \
	root=$$(mktemp -d target/servers.XXXXXX); root=$$(cd "$$root" && pwd -P); \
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
	printf '%s\n' '#!/bin/sh' "exec sh '$$PWD/tests/stock_ssh.sh' '$$(command -v ssh)' \"\$$@\"" >"$$root/bin/ssh"; \
	chmod +x "$$root/run" "$$root/bin/ssh"; \
	sshd=$$(PATH="$$PATH:/usr/sbin" command -v sshd) || { echo "No sshd here: install OpenSSH's server" >&2; exit 1; }; \
	per_source=; \
	printf '%s\n' 'Port 2222' 'ListenAddress 127.0.0.1' "HostKey \"$$root/host\"" 'PidFile none' >"$$root/sshd_probe"; \
	if "$$sshd" -t -f "$$root/sshd_probe" -o PerSourcePenalties=no 2>/dev/null; then per_source='PerSourcePenalties no'; fi; \
	try=0; ready=; \
	while test -z "$$ready"; do \
		try=$$((try + 1)); test "$$try" -le 5 || { cat "$$root/log" >&2; echo "sshd does not start" >&2; exit 1; }; \
		port=$$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()'); \
		printf '%s\n' "Port $$port" 'ListenAddress 127.0.0.1' "HostKey \"$$root/host\"" "AuthorizedKeysFile \"$$root/ssh/id_ed25519.pub\"" \
			'PidFile none' 'StrictModes no' 'UsePAM no' 'PasswordAuthentication no' 'KbdInteractiveAuthentication no' \
			'PermitUserRC no' 'AcceptEnv GIT_PROTOCOL' "ForceCommand '$$root/run'" 'MaxStartups 100' >"$$root/sshd_config"; \
		test -z "$$per_source" || printf '%s\n' "$$per_source" >>"$$root/sshd_config"; \
		rm -f "$$root/ssh-err"; mkfifo "$$root/ssh-err"; : >"$$root/log"; \
		"$$sshd" -D -e -f "$$root/sshd_config" 2>"$$root/ssh-err" 8>&- & \
		pid=$$!; \
		exec 7<"$$root/ssh-err"; \
		while IFS= read -r line <&7; do \
			printf '%s\n' "$$line" >>"$$root/log"; \
			case $$line in *'Server listening'*) ready=yes; echo "$$pid" >>"$$root/pids"; break;; esac; \
		done; \
		if test -n "$$ready"; then \
			(cat <&7 >>"$$root/log") 8>&- & \
			exec 7<&-; \
		else \
			exec 7<&-; \
			kill "$$pid" 2>/dev/null || :; wait "$$pid" 2>/dev/null || :; \
		fi; \
	done; \
	echo "[127.0.0.1]:$$port $$(cut -d' ' -f1,2 "$$root/host.pub")" >"$$root/ssh/known_hosts"; \
	export SERVERS="$$root" PATH="$$root/bin:$$PATH"; \
	tables() { $(MAKE) --no-print-directory TABLES="$$2" PART=1/1 AT="$$1" worktree-interop 8>&-; }; \
	code=0; \
	tables "ssh://$$(id -un)@127.0.0.1:$$port" "remotes ssh_failures" || code=1; \
	test "$$(uname -s)" != Darwin || exit $$code; \
	here=$$PWD; cp -R tests/clients "$$root/"; cd "$$root"; \
	ec='-newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes'; \
	authority() { openssl req -x509 $$ec -keyout "$$1.key" -out "$$1.pem" -days 2 -subj "/CN=Test authority $$1"; }; \
	site() { \
		openssl req $$ec -keyout "$$1.pem" -out "$$1.csr" -subj /CN=localhost && \
		printf '%s\n' "subjectAltName=$$2" 'extendedKeyUsage=serverAuth' >"$$1.ext" && \
		openssl ca -batch -config ca.cnf -cert "$$3.pem" -keyfile "$$3.key" -in "$$1.csr" -startdate 20200101000000Z -enddate "$$4" \
			-extfile "$$1.ext" -notext -out "$$1.crt" && \
		openssl x509 -in "$$1.crt" -outform DER -out "$$1.der" && \
		openssl pkcs8 -topk8 -nocrypt -in "$$1.pem" -outform DER -out "$$1.key"; \
	}; \
	{ \
		printf '%s\n' '[ca]' 'default_ca = made' '[made]' 'database = index' 'serial = serial' 'new_certs_dir = .' 'default_md = sha256' \
			'policy = names' 'unique_subject = no' '[names]' 'commonName = supplied' >ca.cnf && : >index && echo 01 >serial && \
		authority ca && authority other && \
		site site DNS:localhost,IP:127.0.0.1 ca 20491231000000Z && site stranger DNS:localhost other 20491231000000Z && \
		site misnamed DNS:elsewhere.example ca 20491231000000Z && site expired DNS:localhost ca 20210101000000Z && \
		site proxy IP:127.0.0.1 ca 20491231000000Z; \
	} >openssl.log 2>&1 || { cat openssl.log >&2; exit 1; }; \
	mkfifo port; mkdir serve logs; : >logs/0; \
	printf '%s\n' '#!/bin/sh' "exec '$$(command -v git)' \"\$$@\" 2>>'$$root/logs/'\$$\$$" >serve/git; chmod +x serve/git; \
	HOME="$$root/home" PATH="$$root/serve:$$PATH" LC_ALL=C GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.directory GIT_CONFIG_VALUE_0='*' \
		"$$serve" site.der site.key site.der site.key stranger.der stranger.key misnamed.der misnamed.key expired.der expired.key proxy.der proxy.key proxy.der proxy.key \
		site.der site.key proxy.der proxy.key proxy.der proxy.key <held >port 2>requests 8>&- & \
	read -r ports <port; cd "$$here"; \
	export PORTS="$$ports" GIT_SSL_CAINFO="$$root/ca.pem" SSL_CERT_FILE="$$root/ca.pem"; \
	tables "https://localhost:$${ports%% *}" "remotes https_failures" || code=1; \
	exit $$code
