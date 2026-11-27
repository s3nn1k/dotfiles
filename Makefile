.PHONY: lint test install list-fedora list-macos
lint:
	for script in $$(find scripts install herdr platform -name '*.sh'); do bash -n "$$script" || exit 1; done
	shellcheck $$(find scripts install herdr platform -name '*.sh')
	find platform -path '*/swayidle/*.py' -print0 | PYTHONPYCACHEPREFIX=/tmp/dotfiles-pycache xargs -0 -r python3 -m py_compile
	jq empty omp/prompt.omp.json platform/fedora/waybar/config.jsonc platform/macos/iterm2.json
	jq -e '.policies | type == "object"' platform/fedora/librewolf/policies.json >/dev/null
	for rc in platform/*/zshrc platform/*/zprofile; do zsh -n "$$rc" || exit 1; done
test:
	bash tests/test-lib.sh
install:
	./scripts/install.sh
list-fedora:
	DOTFILES_PLATFORM=fedora ./scripts/install.sh --list
list-macos:
	DOTFILES_PLATFORM=macos ./scripts/install.sh --list
