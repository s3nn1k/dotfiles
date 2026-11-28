.PHONY: lint test install
lint:
	bash scripts/check-steps.sh
	for script in $$(find scripts install herdr platform -name '*.sh'); do bash -n "$$script" || exit 1; done
	shellcheck $$(find scripts install herdr platform -name '*.sh') tests/test-lib.sh
	find platform -path '*/swayidle/*.py' -print0 | PYTHONPYCACHEPREFIX=/tmp/dotfiles-pycache xargs -0 -r python3 -m py_compile
	jq empty omp/prompt.omp.json platform/fedora/waybar/config.jsonc platform/macos/iterm2.json
	jq -e '.policies | type == "object"' platform/fedora/librewolf/policies.json >/dev/null
	for rc in zshrc zprofile; do zsh -n "$$rc" || exit 1; done
	for repo_path in $$(grep -rho '/home/s3nn1k/dotfiles/[^"[:space:]]*' platform/fedora | sort -u); do test -e "$${repo_path#/home/s3nn1k/dotfiles/}" || { echo "lint: нет в репо $$repo_path" >&2; exit 1; }; done
	for unit in platform/fedora/systemd/user/*.service; do for entry in $$(awk '/^ExecStart=%h\/dotfiles\// { sub(/^ExecStart=%h\/dotfiles\//, ""); sub(/[[:space:]].*/, ""); print }' "$$unit"); do test -f "$$entry" && test -x "$$entry" || { echo "lint: нет исполняемого файла $$entry ($$unit)" >&2; exit 1; }; done; done
test:
	bash tests/test-lib.sh
install:
	./scripts/install.sh
