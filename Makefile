.PHONY: lint install
lint:
	for script in scripts/*.sh herdr/bin/*.sh waybar/*.sh install/lib.sh install/*.sh; do bash -n "$$script" || exit 1; done
	shellcheck $$(find scripts install herdr -name '*.sh')
	find scripts swayidle -name '*.py' -print0 | PYTHONPYCACHEPREFIX=/tmp/dotfiles-pycache xargs -0 -r python3 -m py_compile
	jq empty waybar/config.jsonc
	jq -e '.policies | type == "object"' librewolf/policies.json >/dev/null
	zsh -n zshrc
	zsh -n zprofile
install:
	./scripts/install.sh
