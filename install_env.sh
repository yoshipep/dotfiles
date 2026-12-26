#!/bin/bash

INSTALL="sudo env DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a apt install -y"
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Detect distro (ubuntu or debian) and its version
DISTRO=$(. /etc/os-release && echo "$ID")
OS_VERSION=$(. /etc/os-release && echo "$VERSION_ID")

removeSnap() {
	if [[ "$DISTRO" != "ubuntu" ]]; then
		echo "[*] Snap removal not supported on $DISTRO, skipping."
		return
	fi
	echo "[!] Do you want to remove snap from the system?"
	echo "    This will remove all snap packages, snapd, and prevent reinstallation."
	read -p "    Remove snap? (y/N): " -n 1 -r
	echo
	if [[ ! $REPLY =~ ^[Yy]$ ]]; then
		echo "[*] Skipping snap removal."
		return
	fi

	echo "[!] Starting snap removal process..."

	echo "[1/6] Checking installed snaps..."
	snap list 2>/dev/null || true
	echo

	echo "[2/6] Removing all snap packages..."
	SNAPS=$(snap list 2>/dev/null | awk 'NR>1 {print $1}')
	if [ -n "$SNAPS" ]; then
		for snap_pkg in $SNAPS; do
			echo "  [-] Removing snap: $snap_pkg"
			sudo snap remove --purge "$snap_pkg" 2>/dev/null || true
		done
	else
		echo "  [*] No snap packages found"
	fi
	echo

	echo "[3/6] Stopping and disabling snapd services..."
	sudo systemctl stop snapd.service 2>/dev/null || true
	sudo systemctl stop snapd.socket 2>/dev/null || true
	sudo systemctl stop snapd.seeded.service 2>/dev/null || true
	sudo systemctl disable snapd.service 2>/dev/null || true
	sudo systemctl disable snapd.socket 2>/dev/null || true
	sudo systemctl disable snapd.seeded.service 2>/dev/null || true
	echo

	echo "[4/6] Removing snapd packages..."
	sudo apt-get purge -y snapd gnome-software-plugin-snap 2>/dev/null || true
	sudo apt-get autoremove -y || true
	echo

	echo "[5/6] Cleaning up snap directories..."
	sudo rm -rf /snap
	sudo rm -rf /var/snap
	sudo rm -rf /var/lib/snapd
	sudo rm -rf /var/cache/snapd
	sudo rm -rf /usr/lib/snapd
	rm -rf ~/snap
	echo "  [*] Directories removed"
	echo

	echo "[6/6] Preventing snap from being reinstalled..."
	sudo tee /etc/apt/preferences.d/nosnap.pref > /dev/null << 'EOF'
# Prevent snap from being installed
Package: snapd
Pin: release a=*
Pin-Priority: -1

Package: gnome-software-plugin-snap
Pin: release a=*
Pin-Priority: -1
EOF
	echo "  [*] Created /etc/apt/preferences.d/nosnap.pref"
	echo

	echo "[+] Snap has been completely removed from the system!"
	echo "[+] Snap will not be reinstalled automatically."
	echo
}

# ============================================================================
# PACKAGE COMPONENTS
#
# Each install* function is self-contained so the component menu (bottom of the
# file) can select it individually. syspkgs-* are apt-only (Debian/Ubuntu) by
# design; the user-space toolchain/tool components work on any distro (and
# assume the needed system -dev libs are already present when apt isn't used).
# ============================================================================

# apt: core system packages (Debian/Ubuntu only). Root required.
installSyspkgsCore() {
	echo "[!] Installing core system packages (apt)..."
	if [[ "$DISTRO" == "ubuntu" ]]; then
		$INSTALL software-properties-common
		sudo add-apt-repository -y ppa:git-core/ppa
	fi
	sudo apt update
	sudo env DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a apt upgrade -y

	local PYTHON_VENV="python$(python3 -c 'import sys; print(f"{sys.version_info.major}.{sys.version_info.minor}")')-venv"
	local COMMON_PKGS=(
		build-essential git curl wget
		python3-pip pipx "$PYTHON_VENV"
		htop libclang-dev
		wl-clipboard xclip
		shellcheck shfmt tmux tmuxinator universal-ctags
		libssl-dev pkg-config
		cmake libfreetype-dev libfontconfig1-dev libxcb-xfixes0-dev libxkbcommon-dev
		unzip fontconfig
	)
	$INSTALL "${COMMON_PKGS[@]}"
}

# apt: full-mode-only system packages (texlive, gdb build-deps, java, ulogd2...). Root required.
installSyspkgsFull() {
	echo "[!] Installing full-mode system packages (apt)..."
	if [[ "$DISTRO" == "ubuntu" ]]; then
		sudo add-apt-repository -y ppa:phoerious/keepassxc
		sudo apt update
	fi
	local openjdk=$(apt-cache search openjdk | awk '{print $1}' | grep -oP '^openjdk-\d{1,2}-jdk$' | sort -V | tail -n 1)
	local FULL_PKGS=(
		keepassxc perl gawk socat
		python3-virtualenvwrapper ipython3
		libmpfr-dev libgmp-dev libmpc-dev
		flex bison autoconf automake
		libreadline-dev libncurses-dev python3-dev
		libexpat-dev zlib1g-dev libbabeltrace-dev libipt-dev
		ulogd2 ca-certificates gnupg texlive-full
		"$openjdk"
	)
	$INSTALL "${FULL_PKGS[@]}"
}

# pipx: Python CLI tools + pinned clangd/clang-format. User-space.
# clangd/clang-format are pinned here (PyPI wheels bundle the real native LLVM
# binaries) instead of apt, so C/C++ LSP + formatting are reproducible across
# distros. Neovim runs clangd natively and formats with clang-format (Neoformat);
# apt ships wildly varying versions (e.g. clangd 14 on Ubuntu 22.04, which can't
# parse newer .clang-format keys like SortUsingDeclarations: LexicographicNumeric).
# ~/.local/bin is ahead of /usr/bin on PATH (.zshenv), so Neovim picks these up.
# Bump LLVM_PIN to upgrade (keep clangd and clang-format on the same version).
installPipxTools() {
	echo "[!] Installing pipx tools (clangd/clang-format pinned)..."
	local LLVM_PIN="19.1.7"
	pipx install autopep8 isort pyright "clangd==${LLVM_PIN}" "clang-format==${LLVM_PIN}"
}

# Go toolchain -> /usr/local (root). Needed for lazydocker and other Go tools.
installGo() {
	echo "[!] Installing Go toolchain..."
	local GO_VERSION=$(curl -s https://go.dev/VERSION?m=text | head -1)
	curl -L -o /tmp/go.tar.gz "https://go.dev/dl/${GO_VERSION}.linux-amd64.tar.gz"
	sudo tar -C /usr/local -xzf /tmp/go.tar.gz
	rm /tmp/go.tar.gz
	export PATH="/usr/local/go/bin:$PATH"
}

# Rust/Cargo via rustup. User-space. Needed for tree-sitter, asm-lsp, alacritty, eza...
installRust() {
	echo "[!] Installing Rust/Cargo toolchain..."
	curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y
	source "$HOME/.cargo/env"
	rustup component add rust-analyzer
}

# tree-sitter CLI -> ~/.local/bin (already on PATH via .zshenv). No root, no Rust.
# nvim-treesitter is pinned to branch main, which *builds* parsers with this CLI,
# so nvim-plugins needs it. Taking the prebuilt binary instead of `cargo install
# tree-sitter-cli` keeps the minimal Neovim path free of the whole Rust toolchain.
installTreesitterCli() {
	echo "[!] Installing tree-sitter CLI (prebuilt)..."
	local LOCATION
	LOCATION=$(curl -s https://api.github.com/repos/tree-sitter/tree-sitter/releases/latest |
		grep -Eo '"browser_download_url":\s*"https://github.com/tree-sitter/tree-sitter/releases/download/[^"]+/tree-sitter-linux-x64\.gz"' |
		awk -F'"' '{ print $4 }')
	if [ -z "$LOCATION" ]; then
		echo "[!] Could not resolve a tree-sitter release URL (rate-limited or asset renamed)."
		return 1
	fi
	mkdir -p "$HOME/.local/bin"
	curl -L -o /tmp/tree-sitter.gz "$LOCATION" || return 1
	gunzip -f /tmp/tree-sitter.gz || return 1
	install -m 755 /tmp/tree-sitter "$HOME/.local/bin/tree-sitter"
	rm -f /tmp/tree-sitter
	export PATH="$HOME/.local/bin:$PATH"
	if ! command -v tree-sitter >/dev/null 2>&1; then
		echo "[!] tree-sitter not on PATH after install."
		return 1
	fi
}

# ltex-ls-plus (grammar/spell LSP for LaTeX) -> ~/.local/opt, linked into ~/.local/bin.
# Pinned; the platform tarball bundles its own Java runtime. ~320 MB download.
installLtex() {
	echo "[!] Installing ltex-ls-plus..."
	local VER="18.7.0" ARCH
	case "$(uname -m)" in
		x86_64) ARCH=x64 ;;
		aarch64) ARCH=aarch64 ;;
		*) echo "[!] ltex-ls-plus: unsupported arch $(uname -m)"; return 1 ;;
	esac
	local DIR="$HOME/.local/opt"
	mkdir -p "$DIR" "$HOME/.local/bin"
	curl -L -o /tmp/ltex-ls-plus.tar.gz \
		"https://github.com/ltex-plus/ltex-ls-plus/releases/download/${VER}/ltex-ls-plus-${VER}-linux-${ARCH}.tar.gz" || return 1
	tar -C "$DIR" -xzf /tmp/ltex-ls-plus.tar.gz || return 1
	rm -f /tmp/ltex-ls-plus.tar.gz
	ln -sf "$DIR/ltex-ls-plus-${VER}/bin/ltex-ls-plus" "$HOME/.local/bin/ltex-ls-plus"
}

# cargo CLI tools: asm-lsp, eza, bat, ripgrep, git-delta, stylua. User-space. Depends: rust.
# tree-sitter is NOT here — it comes prebuilt from treesitter-cli.
installCargoTools() {
	echo "[!] Installing cargo tools..."
	source "$HOME/.cargo/env"
	cargo install --locked asm-lsp
	cargo install --locked eza
	cargo install --locked bat
	cargo install --locked ripgrep
	cargo install --locked git-delta
	cargo install --locked stylua
}

# Alacritty (own component: GUI-only, needs system -dev libs). User-space build. Depends: rust.
installAlacritty() {
	echo "[!] Building Alacritty..."
	source "$HOME/.cargo/env"
	cargo install --locked alacritty --features=x11,wayland
}

# Node.js -> /usr/local (root) + npm globals (~/.npm-global). Needed for the npm language
# servers, prettier and markdown-preview.
installNode() {
	echo "[!] Installing Node.js + npm globals..."
	# --yes is required: the installer prompts "[yN]" (defaulting to No) and
	# reads the answer from /dev/tty, so it aborts outright when no terminal is
	# attached and skips Node on a stray Enter when one is.
	sudo bash -c "curl -sL install-node.vercel.app/lts | bash -s -- --yes"
	if ! command -v node >/dev/null 2>&1; then
		echo "[!] Node install failed — node not on PATH."
		return 1
	fi
	mkdir -p "$HOME/.npm-global"
	npm config set prefix "$HOME/.npm-global" --location=user
	export PATH="$HOME/.npm-global/bin:$PATH"
	npm i -g neovim yarn bash-language-server prettier dockerfile-language-server-nodejs vscode-langservers-extracted
}

# QEMU/KVM + libvirt + virt-manager (apt). Root, full-mode.
# Replaces VirtualBox: native Wayland client (clean keyboard-shortcuts-inhibit grab)
# and real virtio-gpu. VMs run on qemu:///system so the bridges are host-visible and
# firewall.sh can filter them. x86-only base; qemu-system-arm for the aarch64 kernel
# work is installed by hand when needed, not part of the standard environment.
installLibvirt() {
	echo "[!] Installing QEMU/KVM + libvirt + virt-manager..."
	$INSTALL qemu-system-x86 qemu-utils libvirt-daemon-system libvirt-clients \
		virt-manager virt-viewer ovmf virtiofsd

	# Manage VMs and networks without root.
	sudo usermod -a -G libvirt,kvm "$USER"

	# libvirtd is socket-activated on Debian 13, but enable it so net-autostart is
	# honored at boot.
	sudo systemctl enable --now libvirtd

	# Drop libvirt's stock 'default' NAT network: it injects its own MASQUERADE and
	# FORWARD ACCEPT rules that fight the default-DROP firewall. Our nets use
	# forward mode=open (zero libvirt rules), leaving firewall.sh authoritative.
	sudo virsh net-destroy default 2>/dev/null || true
	sudo virsh net-autostart default --disable 2>/dev/null || true
	sudo virsh net-undefine default 2>/dev/null || true

	# libvirt writes each network's guest MAC list to <name>.macs in this dir even with
	# dns/dhcp off, and does not create it itself: without it virt-install fails with
	# "Failed to create file '/var/lib/libvirt/dnsmasq/<net>.macs.new'".
	sudo install -d -m 0755 /var/lib/libvirt/dnsmasq

	# Define and autostart the three isolated VM networks (vmmail/vmweb/vmdev).
	for xml in "$REPO_DIR"/dotfiles/libvirt/*.xml; do
		netname=$(sed -n 's:.*<name>\(.*\)</name>.*:\1:p' "$xml")
		sudo virsh net-define "$xml"
		sudo virsh net-autostart "$netname"
		sudo virsh net-start "$netname" 2>/dev/null || true
	done
}

# Docker CE (apt via Docker repo). Root, full-mode.
installDocker() {
	echo "[!] Installing Docker..."
	for pkg in docker.io docker-doc docker-compose docker-compose-v2 podman-docker containerd runc; do sudo apt-get remove $pkg 2>/dev/null; done
	sudo install -m 0755 -d /etc/apt/keyrings
	sudo curl -fsSL "https://download.docker.com/linux/${DISTRO}/gpg" -o /etc/apt/keyrings/docker.asc
	sudo chmod a+r /etc/apt/keyrings/docker.asc
	echo \
	"deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/${DISTRO} \
	$(. /etc/os-release && echo "$VERSION_CODENAME") stable" | \
	sudo tee /etc/apt/sources.list.d/docker.list > /dev/null
	sudo apt update
	$INSTALL docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
	sudo usermod -a -G docker "$USER"
}

installShell() {
	echo "[!] Installing: zsh, oh my zsh, fzf, eza"
	read -n 1 -r -s -p $'Press enter to continue...\n'
	local zssh=$(command -v zsh)
	if [ -z "$zssh" ]; then
		$INSTALL zsh
	fi

	wget https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh
	# --unattended: skip oh-my-zsh's own chsh prompt and its final `exec zsh -l`,
	# which would otherwise pause the install inside an interactive shell.
	sh install.sh --unattended
	rm install.sh

	# Set zsh as the login shell explicitly (root via sudo, so no password prompt).
	if [ "$SHELL" != "$(command -v zsh)" ]; then
		sudo chsh -s "$(command -v zsh)" "$USER"
	fi

	git clone --depth 1 https://github.com/junegunn/fzf.git ~/.fzf
	# Non-interactive: generate ~/.fzf.zsh with bindings+completion, but don't touch
	# rc files (repo .zshrc sources ~/.fzf.zsh itself and is copied over later anyway).
	~/.fzf/install --key-bindings --completion --no-update-rc
}

# Neovim binary -> /opt/neovim (root) + symlink to /usr/local/bin/nvim.
installNeovim() {
	echo "[!] Installing: neovim"
	pushd /tmp > /dev/null

	sudo mkdir -p /opt/neovim
	LOCATION=$(curl -s https://api.github.com/repos/neovim/neovim/releases/latest |
		grep -Eo '"browser_download_url":\s*"https://github.com/neovim/neovim/releases/download/[^"]+/nvim-linux-x86_64\.tar\.gz"' |
		awk -F'"' '{ print $4 }')
	curl -L -o neovim.tar.gz "$LOCATION"
	tar -xf neovim.tar.gz
	sudo mv nvim-linux-x86_64/* /opt/neovim/
	rm -rf nvim-linux-x86_64
	rm neovim.tar.gz
	sudo ln -sf /opt/neovim/bin/nvim /usr/local/bin/nvim

	popd > /dev/null
}

# Ghidra -> /opt/ghidra (root).
installGhidra() {
	echo "[!] Installing: ghidra"
	pushd /tmp > /dev/null
	sudo mkdir -p /opt/ghidra
	LOCATION=$(curl -s https://api.github.com/repos/NationalSecurityAgency/ghidra/releases/latest |
		grep -Eo '"browser_download_url":\s*"https://github.com/NationalSecurityAgency/ghidra/releases/download/[^"]+ghidra_[^"]+_PUBLIC_[^"]+\.zip"' |
		awk -F'"' '{ print $4 }')
	curl -L -o ghidra.zip "$LOCATION"
	unzip -q ghidra.zip
	folder=$(find . -maxdepth 1 -type d -name "ghidra_*" | head -n1)
	sudo mv "$folder"/* /opt/ghidra/
	rm -rf "$folder"
	rm ghidra.zip
	sudo ln -sf /opt/ghidra/ghidraRun /usr/local/bin/ghidra
	popd > /dev/null
}

# lazydocker via go install. Depends: go.
installLazydocker() {
	echo "[!] Installing: lazydocker"
	export PATH="/usr/local/go/bin:$HOME/go/bin:$PATH"
	go install github.com/jesseduffield/lazydocker@latest
}

# GDB built from source (multi-arch + hex-escape patch) -> /opt/gdb. Depends: syspkgs-full.
installGdb() {
	echo "[!] Building GDB from source..."
	mkdir -p "$HOME/patches"
	cp -r "$REPO_DIR/patches/"* "$HOME/patches/"
	sudo mkdir -p /opt/gdb
	sudo chown "$USER:$USER" /opt/gdb
	pushd /opt/gdb > /dev/null
	# Pin to a fixed release tag so patches/gdb.patch always applies deterministically.
	# Master drifts constantly (the escape-printing code even moved valprint.c -> char-print.c),
	# which is why floating on master kept breaking the patch. To upgrade: bump GDB_TAG, then
	# regenerate patches/gdb.patch against the new tag.
	local GDB_TAG="gdb-16.3-release"
	git clone --depth 1 --branch "$GDB_TAG" https://sourceware.org/git/binutils-gdb.git .
	git apply --3way "$HOME/patches/gdb.patch"
	CFLAGS="-O2 -march=native -pipe" \
	CXXFLAGS="-O2 -march=native -pipe" ./configure --enable-targets=all \
		--with-system-readline \
		--with-python=/usr/bin/python3 \
		--enable-gdbserver \
		--disable-binutils --disable-ld --disable-gold \
		--disable-gas --disable-gprof --disable-sim
	make -j "$(nproc)"
	sudo make install
	popd > /dev/null
}

# GEF + GEP (GDB plugins). Depends: gdb.
installGefGep() {
	echo "[!] Installing GEF + GEP..."
	cd "$HOME"
	# Fetch the latest GEF into a stable, version-less filename that ~/.gdbinit sources
	# (see dotfiles/.gdbinit). We avoid the blah.cat installer because it writes a
	# version-stamped filename (~/.gef-<tag>.py) and a matching source line into ~/.gdbinit
	# that installConfigDeploy later overwrites when it copies the repo's .gdbinit.
	local GEF_FILE="$HOME/.gef-gdb.py"
	curl -fsSL https://raw.githubusercontent.com/hugsy/gef/main/gef.py -o "$GEF_FILE"
	# Opcode spacing tweak: put a space between opcode bytes. Anchored on the code
	# expression (not a line number), so it keeps working across GEF version bumps.
	if grep -q '"".join(f"{b:02x}"' "$GEF_FILE"; then
		sed -i 's/"".join(f"{b:02x}"/" ".join(f"{b:02x}"/' "$GEF_FILE"
	else
		echo "[!] Warning: GEF opcode expression not found; spacing tweak not applied (upstream may have changed)"
	fi
	git clone --depth 1 https://github.com/lebr0nli/GEP.git "$HOME/.local/share/GEP"
	# --skip-gdbinit: the repo's .gdbinit already sources GEP (installConfigDeploy would clobber
	# any line GEP appends here anyway).
	"$HOME/.local/share/GEP/install.sh" --skip-gdbinit
}

installPlugins() {
	echo "[!] Installing: powerlevel10k, zsh-autosuggestions"
	read -n 1 -r -s -p $'Press enter to continue...\n'
	git clone --depth=1 https://github.com/romkatv/powerlevel10k.git ${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}/themes/powerlevel10k
	git clone https://github.com/zsh-users/zsh-autosuggestions ${ZSH_CUSTOM:-~/.oh-my-zsh/custom}/plugins/zsh-autosuggestions
}

selectTheme() {
	echo ""
	echo "[!] Select your Neovim color scheme:"
	echo "    1) molokai-dark (default)"
	echo "    2) catppuccin"
	echo "    3) kanagawa"
	echo "    4) onedark"
	echo "    5) vscode"
	echo "    6) dracula"
	echo "    7) tokyodark"
	echo "    8) gruvbox"
	echo ""
	read -p "Enter your choice [1-8] (default: 1): " theme_choice

	case "$theme_choice" in
		2) selected_theme="catppuccin" ;;
		3) selected_theme="kanagawa" ;;
		4) selected_theme="onedark" ;;
		5) selected_theme="vscode" ;;
		6) selected_theme="dracula" ;;
		7) selected_theme="tokyodark" ;;
		8) selected_theme="gruvbox" ;;
		*) selected_theme="molokai-dark" ;;
	esac

	echo "$selected_theme" > "$HOME/.vim_theme"
	echo "[+] Theme set to: $selected_theme"
	echo "    You can change it later by editing ~/.vim_theme"
}

setupAlacritty() {
	echo "[!] Setting up Alacritty desktop integration..."

	mkdir -p "$HOME/.local/share/applications"
	cat > "$HOME/.local/share/applications/alacritty.desktop" << 'EOF'
[Desktop Entry]
Type=Application
TryExec=alacritty
Exec=alacritty
Icon=alacritty
Terminal=false
Categories=System;TerminalEmulator;
Name=Alacritty
GenericName=Terminal
Comment=A fast, cross-platform, OpenGL terminal emulator
StartupNotify=true
EOF

	# Set Ctrl+Alt+T shortcut based on desktop environment.
	# Ubuntu reports XDG_CURRENT_DESKTOP as "ubuntu:GNOME", so match substrings.
	local DE="${XDG_CURRENT_DESKTOP,,}"
	case "$DE" in
		*gnome*|*ubuntu*|*pop*)
			echo "[+] Configuring GNOME shortcut..."
			# Free Ctrl+Alt+T from GNOME's built-in terminal launcher, which
			# otherwise shadows the custom keybinding.
			gsettings set org.gnome.settings-daemon.plugins.media-keys terminal "[]"

			local KB_PATH="/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/custom0/"
			dconf write /org/gnome/settings-daemon/plugins/media-keys/custom-keybindings "['${KB_PATH}']"
			dconf write "${KB_PATH}name" "'Alacritty'"
			dconf write "${KB_PATH}command" "'alacritty'"
			dconf write "${KB_PATH}binding" "'<Ctrl><Alt>t'"
			;;
		*)
			echo "[*] DE '$XDG_CURRENT_DESKTOP' not configured — set Ctrl+Alt+T shortcut manually to: alacritty"
			;;
	esac
}

installFont() {
	echo "[!] Installing: 0xProto font from nerd-fonts"
	read -n 1 -r -s -p $'Press enter to continue...\n'
	LOCATION=$(curl -s https://api.github.com/repos/ryanoasis/nerd-fonts/releases/latest |
		grep -Eo '"browser_download_url":\s*"https://github.com/ryanoasis/nerd-fonts/releases/download/[^"]+0xProto\.zip"' |
		awk -F'"' '{ print $4 }')
	curl -L -o /tmp/0xProto.zip "$LOCATION"
	pushd /tmp > /dev/null
	unzip 0xProto.zip 0xProtoNerdFont-Regular.ttf 0xProtoNerdFont-Bold.ttf 0xProtoNerdFont-Italic.ttf
	mkdir -p ~/.local/share/fonts/
	mv 0xProtoNerdFont-Regular.ttf 0xProtoNerdFont-Bold.ttf 0xProtoNerdFont-Italic.ttf ~/.local/share/fonts/
	rm 0xProto.zip
	popd > /dev/null
	fc-cache -f
}

# Config deploy (TIER-1 FLOOR): copy all dotfiles. No tools required, no root.
installConfigDeploy() {
	local MODE="${1:-full}"
	echo "[!] Deploying configuration files"
	mkdir -p "$HOME/repos"

	# Neovim config + snippet symlinks
	mkdir -p "$HOME/.config"
	cp -r "$REPO_DIR/dotfiles/.config/nvim" "$HOME/.config/"

	# Shell / git / editor / claude statusline / alacritty dotfiles
	cd "$HOME"
	cp "$REPO_DIR/dotfiles/.zshenv" "$HOME/"
	cp "$REPO_DIR/dotfiles/.zshrc" "$HOME/"
	cp "$REPO_DIR/dotfiles/.p10k.zsh" "$HOME/"
	cp "$REPO_DIR/dotfiles/.gitconfig" "$HOME/"
	cp "$REPO_DIR/dotfiles/.clang-format" "$HOME/"
	mkdir -p "$HOME/.config/rustfmt" "$HOME/.config/latexindent"
	cp "$REPO_DIR/dotfiles/.config/rustfmt/rustfmt.toml" "$HOME/.config/rustfmt/"
	cp "$REPO_DIR/dotfiles/.config/latexindent/latexindent.yaml" "$HOME/.config/latexindent/"
	# Only the statusline: settings.json and the rest are personal-config, so a
	# work box keeps its own Claude settings and just gains the script to point at.
	mkdir -p "$HOME/.claude"
	cp "$REPO_DIR/dotfiles/.claude/statusline.sh" "$HOME/.claude/"
	cp -r "$REPO_DIR/dotfiles/.config/alacritty" "$HOME/.config/"
	cp "$REPO_DIR/dotfiles/.tmux.conf" "$HOME/.tmux.conf"
	setupAlacritty

	if [[ "$MODE" == "full" ]]; then
		cp "$REPO_DIR/dotfiles/.gdbinit" "$HOME/"
		cp "$REPO_DIR/dotfiles/.gef.rc" "$HOME/"
		mkdir -p "$HOME/scripts"
		cp -r "$REPO_DIR/scripts/"* "$HOME/scripts/"
		chmod +x "$HOME/scripts/"*
	fi
}

# Personal machines only, never dev-core: these overwrite whatever a work box has.
# .ssh/config names the home rpi and the key for the personal GitHub account;
# the Claude files are this setup's settings, permissions and agents.
installPersonalConfig() {
	echo "[!] Deploying personal configuration (SSH hosts, Claude settings)"
	install -d -m 700 "$HOME/.ssh"
	install -m 600 "$REPO_DIR/dotfiles/.ssh/config" "$HOME/.ssh/config"
	mkdir -p "$HOME/.claude/agents"
	cp "$REPO_DIR/dotfiles/.claude/settings.json" "$HOME/.claude/"
	cp "$REPO_DIR/dotfiles/.claude/programming.md" "$HOME/.claude/"
	cp "$REPO_DIR/dotfiles/.claude/agents/"*.md "$HOME/.claude/agents/"
}

# Sway/Wayland desktop: WM + bar + launcher + screenshot + portals + audio. Root, apt.
installSway() {
	echo "[!] Installing Sway desktop..."
	# grim: flameshot captures via xdg-desktop-portal-wlr, which shells out to grim.
	# Do NOT drop it — without grim the portal fails with "unable to capture screen".
	# xwayland: the sway config has `xwayland force`; X11-only apps fail without it.
	# jq: scripts/vm-shutdown.sh reads the focused window's PID out of `swaymsg -t get_tree`.
	# brightnessctl: drives the backlight keys; dotfiles/backlight.rules grants it write access.
	# libnotify-bin: notify-send, which the menu/battery/vm scripts report through (mako shows it).
	# libglib2.0-bin + dconf-gsettings-backend: the sway config sets dark mode with
	# gsettings; without the dconf backend `gsettings set` silently stores nothing.
	# qt{5,6}-gtk-platformtheme: QT_QPA_PLATFORMTHEME=gtk3 makes Qt apps follow it too.
	$INSTALL sway xwayland swaybg swayidle gtklock fuzzel gammastep flameshot grim imagemagick \
		mako-notifier libnotify-bin mate-polkit jq brightnessctl \
		libglib2.0-bin dconf-gsettings-backend \
		qt5-gtk-platformtheme qt6-gtk-platformtheme \
		udiskie ntfs-3g exfatprogs \
		waybar xdg-desktop-portal-wlr xdg-desktop-portal-gtk \
		pipewire pipewire-pulse wireplumber
	mkdir -p "$HOME/.config"
	cp -r "$REPO_DIR/dotfiles/.config/sway" "$HOME/.config/"
	cp -r "$REPO_DIR/dotfiles/.config/waybar" "$HOME/.config/"
	cp -r "$REPO_DIR/dotfiles/.config/gtklock" "$HOME/.config/"
	cp -r "$REPO_DIR/dotfiles/.config/mako" "$HOME/.config/"
	cp -r "$REPO_DIR/dotfiles/.config/fuzzel" "$HOME/.config/"
	cp -r "$REPO_DIR/dotfiles/.config/gammastep" "$HOME/.config/"
	cp -r "$REPO_DIR/dotfiles/.config/xdg-desktop-portal" "$HOME/.config/"
	cp -r "$REPO_DIR/dotfiles/.config/environment.d" "$HOME/.config/"
	cp -r "$REPO_DIR/dotfiles/.config/gtk-3.0" "$HOME/.config/"
	cp -r "$REPO_DIR/dotfiles/.config/gtk-4.0" "$HOME/.config/"
	# alacritty is cargo-installed (~/.cargo/bin), which a display-manager-launched
	# Sway session does NOT put on PATH (environment.d isn't honored for the bare
	# sway.desktop session), so `exec alacritty` in the config can't find it. Symlink
	# it where the session PATH always looks so the terminal keybind works.
	[ -x "$HOME/.cargo/bin/alacritty" ] && sudo ln -sf "$HOME/.cargo/bin/alacritty" /usr/local/bin/alacritty

	# waybar's clock module sets "locale": "en_GB.UTF-8" (dd/mm dates, Monday-first
	# calendar). If that locale isn't generated waybar silently drops the whole clock.
	# A no-desktop Debian install only generates the installer's locale (en_US).
	# Debian's locale-gen ignores arguments and reads /etc/locale.gen; Ubuntu's takes one.
	if ! locale -a 2>/dev/null | grep -qix 'en_GB\.utf-\?8'; then
		echo "[!] Generating en_GB.UTF-8 locale for the waybar clock..."
		$INSTALL locales
		if grep -q '^# *en_GB\.UTF-8 UTF-8' /etc/locale.gen 2>/dev/null; then
			sudo sed -i 's/^# *\(en_GB\.UTF-8 UTF-8\)/\1/' /etc/locale.gen
			sudo locale-gen
		else
			sudo locale-gen en_GB.UTF-8
		fi
	fi

	# scripts/lock.sh styles the lock via gtklock's config.ini + style.css, which
	# needs gtklock >= 4.0.0. Ubuntu < 25.04 ships 2.1.0; warn (don't fail) so the
	# desktop still installs and locks, just unstyled, until built from source.
	local GTKLOCK_MIN="4.0.0" gtklock_ver gtklock_lower
	gtklock_ver=$(gtklock --version 2>/dev/null | grep -oP '\d+\.\d+\.\d+' | head -1)
	if [ -n "$gtklock_ver" ]; then
		gtklock_lower=$(printf '%s\n%s\n' "$GTKLOCK_MIN" "$gtklock_ver" | sort -V | head -1)
		if [ "$gtklock_lower" = "$gtklock_ver" ] && [ "$gtklock_ver" != "$GTKLOCK_MIN" ]; then
			echo "[!] gtklock $gtklock_ver is older than $GTKLOCK_MIN — the styled lock screen needs >= $GTKLOCK_MIN."
			echo "    Build it from source (https://github.com/jovanlanik/gtklock) for the themed lock."
		fi
	fi
}

# Neovim plugin setup (headless). Depends: neovim, node, plugins, config-deploy.
installNvimPlugins() {
	echo "[!] Setting up Neovim plugins (headless)..."
	# Neovim's Python host: a WORKON_HOME venv (workon neovim) with a current pynvim +
	# the isort library that stsewd/isort.nvim imports. Keeps them ahead of apt's
	# python3-pynvim (which lags a source-built nvim) without fighting PEP 668. Must
	# exist before nvim runs so isort.nvim's rplugin registers via UpdateRemotePlugins.
	local NVIM_VENV="${WORKON_HOME:-$HOME/.virtualenvs}/neovim"
	mkdir -p "$(dirname "$NVIM_VENV")"
	python3 -m venv "$NVIM_VENV"
	"$NVIM_VENV/bin/pip" install --quiet --upgrade pip pynvim isort
	# init.lua clones lazy.nvim on first start; restore pins every plugin to lazy-lock.json.
	# The first run may print errors from config that needs plugins not cloned yet.
	/opt/neovim/bin/nvim --headless +"Lazy! restore" +qa
	/opt/neovim/bin/nvim --headless +"Lazy! restore" +qa
	/opt/neovim/bin/nvim --headless +"UpdateRemotePlugins" +qa
	/opt/neovim/bin/nvim --headless +"TSInstall c cpp python bash lua vim vimdoc markdown markdown_inline latex rust json yaml toml html css javascript make cmake" +qa
	/opt/neovim/bin/nvim --headless +"TSUpdate" +qa
}

# Network: firewall + static IP + services + docker compose (root, full). Depends: docker.
installNetwork() {
	# ============================================================================
	# NETWORK CONFIGURATION
	# ============================================================================
	echo ""
	echo "[+] Configuring network settings..."

	# nft loads the ruleset, ulogd2 logs what it drops, NetworkManager holds the static IP
	$INSTALL nftables ulogd2 network-manager ||
		{ echo "[!] ERROR: could not install nftables/ulogd2/network-manager"; return 1; }

	if [ ! -f "$REPO_DIR/network.conf" ]; then
		cp "$REPO_DIR/network.conf.example" "$REPO_DIR/network.conf"
		echo "[!] Created network.conf from template"
	fi

	read -n 1 -r -s -p $'[!] REQUIRED: Configure network settings in network.conf\n    - DNS_SERVER: Your DNS server IP (Pi-hole, router, or 8.8.8.8)\n    - HOST_IP: This machine\'s static IP address\n    - GATEWAY: Your router\'s IP address\n    - NETMASK: Network mask (default: 24 for 255.255.255.0)\n    - LAN_NET: Network address without prefix (e.g. 192.168.1.0)\n    - WAN_IFACE: Leave empty for auto-detection or specify interface name\n    - WIFI_SSID: Only if WAN_IFACE is wifi: the network to use\nPress enter to open the file...\n'
	/opt/neovim/bin/nvim "$REPO_DIR/network.conf"

	source "$REPO_DIR/network.conf"

	if [ -z "$DNS_SERVER" ] || [ -z "$HOST_IP" ] || [ -z "$GATEWAY" ] || [ -z "$LAN_NET" ]; then
		echo "[!] ERROR: DNS_SERVER, HOST_IP, GATEWAY and LAN_NET are required in network.conf"
		return 1
	fi
	if [[ "$LAN_NET" == */* ]]; then
		echo "[!] ERROR: LAN_NET must be a bare network address (e.g. 192.168.1.0); NETMASK supplies the prefix"
		return 1
	fi

	if [ -z "$WAN_IFACE" ]; then
		WAN_IFACE=$(ip -o link show | awk -F': ' '$2 !~ /^(lo|vm|virbr|docker|br-)/ {print $2; exit}')
		if [ -z "$WAN_IFACE" ]; then
			echo "[!] ERROR: Could not auto-detect network interface. Please specify WAN_IFACE in network.conf"
			return 1
		fi
		echo "[+] Auto-detected network interface: $WAN_IFACE"
		# Persist it: the template ships WAN_IFACE empty and neither firewall.sh nor
		# network-static.sh has a runtime fallback, so the copy landing in
		# /etc/network.conf must carry a concrete interface name.
		sed -i "s|^WAN_IFACE=.*|WAN_IFACE=${WAN_IFACE}|" "$REPO_DIR/network.conf"
	fi

	NETMASK="${NETMASK:-24}"

	echo "[+] Applying network configuration..."
	echo "    DNS_SERVER: $DNS_SERVER"
	echo "    HOST_IP: $HOST_IP"
	echo "    GATEWAY: $GATEWAY"
	echo "    NETMASK: $NETMASK"
	echo "    LAN_NET: $LAN_NET"
	echo "    WAN_IFACE: $WAN_IFACE"
	[ -n "$WIFI_SSID" ] && echo "    WIFI_SSID: $WIFI_SSID"

	# Config, scripts (they source the config at runtime), the ruleset firewall.sh loads, and
	# the units. All or nothing: a half-installed firewall is worse than none.
	if ! { sudo install -o root -g root -m 600 "$REPO_DIR/network.conf" /etc/network.conf &&
		sudo install -o root -g root -m 700 "$REPO_DIR/dotfiles/network-static.sh" /etc/network-static.sh &&
		sudo install -o root -g root -m 700 "$REPO_DIR/dotfiles/firewall.sh" /etc/firewall.sh &&
		sudo install -o root -g root -m 644 "$REPO_DIR/dotfiles/firewall.nft" /etc/firewall.nft &&
		sudo install -o root -g root -m 644 "$REPO_DIR/dotfiles/firewall.service" /etc/systemd/system/firewall.service; }; then
		echo "[!] ERROR: could not install the network/firewall files to /etc"
		return 1
	fi

	# Catch a bad network.conf or ruleset now, before anything depends on it loading at boot
	if ! sudo /etc/firewall.sh check; then
		echo "[!] ERROR: the firewall ruleset does not validate with /etc/network.conf (see above)."
		echo "    Fix it, then re-run this component."
		return 1
	fi

	# Process Docker configurations (copy as-is, configs loaded via env vars at runtime)
	mkdir -p "$HOME/dockers"
	for docker_dir in "$REPO_DIR/dockers/"*/; do
		docker_name=$(basename "$docker_dir")
		mkdir -p "$HOME/dockers/$docker_name"
		cp -r "$docker_dir"* "$HOME/dockers/$docker_name/"
	done
	# Each stack's .env, so compose (here and by hand) gets network.conf's values
	bash "$REPO_DIR/scripts/compose-env.sh" "$HOME/dockers" "$REPO_DIR/network.conf" >/dev/null ||
		{ echo "[!] ERROR: could not write the compose .env files"; return 1; }

	# Shared class-networks, created before any compose stack needs them -- external to
	# every project so they outlive a single `compose down`, and host-reachable so
	# they're browsable by a human. Bridge names are pinned because firewall.nft matches
	# on them by name; left alone docker invents br-<hash>, which no rule names and the
	# host can't reach.
	# The docker group added by installDocker only applies from the next login, so on a
	# fresh install this same run can't reach the socket yet: fall back to sudo.
	local -a DOCKER=(docker)
	docker info >/dev/null 2>&1 || DOCKER=(sudo docker)
	local net
	for net in devnet hostnet; do
		"${DOCKER[@]}" network inspect "$net" >/dev/null 2>&1 && continue
		if ! "${DOCKER[@]}" network create --opt com.docker.network.bridge.name="br-$net" "$net"; then
			echo "[!] ERROR: could not create docker network $net (br-$net); firewall.nft relies on it"
			return 1
		fi
	done

	echo "[+] Network configuration applied successfully"

	# Start the stacks (network.conf's values come from each one's .env, written above)
	local stack compose_file f
	for stack in "$HOME/dockers/"*/; do
		compose_file=""
		for f in docker-compose.yaml docker-compose.yml compose.yaml compose.yml; do
			[ -f "$stack$f" ] && { compose_file="$stack$f"; break; }
		done
		[ -n "$compose_file" ] || continue
		# No -f: from the stack's dir compose also loads a docker-compose.override.yaml
		# (claude_state links one into ~/dockers/claude)
		if ! (cd "$stack" && "${DOCKER[@]}" compose up -d); then
			echo "[!] WARNING: could not start $(basename "$stack") ($compose_file)"
		fi
	done



	# ipv6 is unused here and denied in every chain of firewall.nft. Generated rather than
	# shipped as dotfiles: these are machine config, not user config. The reasoning lives in
	# the files themselves, which is where someone debugging this will actually look.
	read -r -p "[?] Disable ipv6 (y/n): " user_input
	if [[ "$user_input" == "y" ]]; then
		sudo tee /etc/sysctl.d/99-no-ipv6.conf > /dev/null << 'EOF'
# ipv6 is unused on this machine and already denied in every chain of firewall.nft.
# This removes v6 addressing/routing so nothing reaches for it in the first place.
#
# Deliberately NOT `ipv6.disable=1` on the kernel cmdline: that unregisters AF_INET6
# outright, so a client binding a v6 socket before ever trying v4 fails with
# EAFNOSUPPORT instead of falling back -- hits mullvad's userspace wireguard exactly
# this way, reporting only "Failed to start connection to remote server", nothing
# naming ipv6.
#
# NetworkManager overrides this per connection on activation, which is why
# /etc/NetworkManager/conf.d/99-no-ipv6.conf exists alongside it.
net.ipv6.conf.all.disable_ipv6 = 1
net.ipv6.conf.default.disable_ipv6 = 1
EOF
		sudo chown root:root /etc/sysctl.d/99-no-ipv6.conf
		sudo chmod 644 /etc/sysctl.d/99-no-ipv6.conf
		sudo sysctl -p /etc/sysctl.d/99-no-ipv6.conf > /dev/null

		if [ -d /etc/NetworkManager ]; then
			sudo mkdir -p /etc/NetworkManager/conf.d
			sudo tee /etc/NetworkManager/conf.d/99-no-ipv6.conf > /dev/null << 'EOF'
# The sysctl above is applied at boot and then quietly undone: NetworkManager writes
# disable_ipv6=0 on any interface whose connection has ipv6.method=auto, so a fe80::
# address comes back after reboot. Measured, not assumed. Makes `disabled` the default.
#
# Only affects connections without their own stored ipv6.method -- profiles saved before
# this file existed still need a one-time fix:
#     sudo nmcli connection modify <name> ipv6.method disabled
[connection]
ipv6.method=disabled
EOF
			sudo chown root:root /etc/NetworkManager/conf.d/99-no-ipv6.conf
			sudo chmod 644 /etc/NetworkManager/conf.d/99-no-ipv6.conf
			sudo systemctl reload NetworkManager 2>/dev/null || true
			echo "[*] ipv6 disabled via sysctl + NetworkManager"
			echo "    Connections saved earlier keep their own ipv6.method. Fix each once:"
			echo "      sudo nmcli connection modify <name> ipv6.method disabled"
		else
			echo "[*] ipv6 disabled via sysctl (no NetworkManager here)"
		fi

		# The check that matters. A machine can look correctly configured and still be
		# unable to run a userspace vpn client, and that failure names nothing on its own.
		if python3 -c 'import socket; socket.socket(socket.AF_INET6, socket.SOCK_DGRAM).bind(("::",0))' 2>/dev/null; then
			echo "[*] AF_INET6 still bindable, as it must be"
		else
			echo "[!] AF_INET6 is NOT bindable -- a userspace vpn client cannot start."
			echo "    Remove ipv6.disable=1 from /etc/default/grub, then: sudo update-grub"
		fi
	fi

	echo ""
	read -n 1 -r -s -p $'[!] REQUIRED: Enable IPv4 forwarding in /etc/sysctl.conf\n    Add or uncomment: net.ipv4.ip_forward=1\nPress enter to open the file...\n'
	sudo /opt/neovim/bin/nvim /etc/sysctl.conf

	# Configure ulogd2 for firewall logging
	sudo mkdir -p /var/log/ulog
	sudo cp "$REPO_DIR/dotfiles/ulogd.conf" /etc/ulogd.conf
	sudo chown root:root /etc/ulogd.conf
	sudo chmod 644 /etc/ulogd.conf

	# Reconcile the firewall's egress path when a vpn tunnel device appears or goes. Inert
	# without /etc/vpn.conf (firewall.sh then has no vpn path), so installed unconditionally.
	if ! sudo install -o root -g root -m 644 "$REPO_DIR/dotfiles/vpn-sync.rules" /etc/udev/rules.d/90-vpn-sync.rules; then
		echo "[!] ERROR: could not install the vpn-sync udev rule"
		return 1
	fi
	sudo udevadm control --reload

	# Keep USB input devices from waking the machine while it is suspended. Only
	# on machines with a lid: a desktop has no other way back up, so muting the
	# keyboard and mouse there would leave the power button as the only wake.
	if grep -q 'Lid Switch' /proc/bus/input/devices 2>/dev/null; then
		sudo cp "$REPO_DIR/dotfiles/usb-wakeup.rules" /etc/udev/rules.d/90-usb-wakeup.rules
		sudo chown root:root /etc/udev/rules.d/90-usb-wakeup.rules
		sudo chmod 644 /etc/udev/rules.d/90-usb-wakeup.rules
		sudo udevadm control --reload
		sudo udevadm trigger --subsystem-match=usb --action=add
	else
		echo "[*] No lid switch found — skipping USB wakeup rule (desktop)"
	fi

	# Let the desktop user drive the panel backlight. Two halves, both required: the rule
	# makes the brightness file group-writable, and the user has to be in video to use
	# that. Skipped where there is no backlight — a desktop monitor is not one.
	if [ -n "$(ls -A /sys/class/backlight 2>/dev/null)" ]; then
		sudo cp "$REPO_DIR/dotfiles/backlight.rules" /etc/udev/rules.d/90-backlight.rules
		sudo chown root:root /etc/udev/rules.d/90-backlight.rules
		sudo chmod 644 /etc/udev/rules.d/90-backlight.rules
		sudo udevadm control --reload
		# The rule fires on add, which already happened at boot. Replay it so the
		# backlight that is present right now picks up the new permissions.
		sudo udevadm trigger --subsystem-match=backlight --action=add
		sudo usermod -aG video "$USER"
		echo "[*] Added $USER to the video group — log out and back in for it to apply"
	else
		echo "[*] No backlight device found — skipping backlight rule (desktop)"
	fi

	# Static IP: NetworkManager owns it from here on. Replaces the old network-static.service
	# (it set the address with ip(8) at every boot, fighting whatever else ran DHCP).
	if [ -f /etc/systemd/system/network-static.service ]; then
		sudo systemctl disable network-static.service
		sudo rm -f /etc/systemd/system/network-static.service
	fi
	# Without this NetworkManager DHCPs any wired port it has no profile for
	sudo mkdir -p /etc/NetworkManager/conf.d
	printf '[main]\n# Only configured profiles: no automatic DHCP "Wired connection 1"\nno-auto-default=*\n' |
		sudo tee /etc/NetworkManager/conf.d/10-no-auto-default.conf > /dev/null
	if ! { sudo systemctl enable NetworkManager && sudo systemctl restart NetworkManager; }; then
		echo "[!] ERROR: NetworkManager did not start"
		return 1
	fi
	if ! sudo /etc/network-static.sh apply; then
		echo "[!] ERROR: could not apply the static IP through NetworkManager (see above)"
		return 1
	fi

	# A firewall that fails to start stops the component: the menu then reports it as FAILED.
	sudo systemctl daemon-reload
	if ! sudo systemctl enable firewall.service; then
		echo "[!] ERROR: could not enable firewall.service"
		return 1
	fi
	if ! sudo systemctl start firewall.service; then
		echo "[!] ERROR: firewall.service failed to start:"
		sudo journalctl -u firewall.service -n 20 --no-pager
		return 1
	fi
	# Logging only: a failure here doesn't leave the machine unprotected
	sudo systemctl enable --now ulogd2.service || echo "[!] WARNING: ulogd2 (firewall logging) did not start"
	# Debian's ulogd2 writes /var/log/ulog/ as ulog:adm 640. Ubuntu puts the first user in
	# adm; Debian doesn't, so without this firewall.log is unreadable without sudo.
	# Takes effect at next login.
	sudo usermod -aG adm "$USER" || echo "[!] WARNING: could not add $USER to adm (firewall.log needs sudo)"

	echo "[*] NOTE: If dual-booting with Windows, run: sudo timedatectl set-local-rtc 1"

	# Cleanup unwanted packages
	sudo apt remove -y cups-client cups-common ufw 'libreoffice*' gdb gdb-multiarch 2>/dev/null
	sudo apt autoremove -y

}

# ============================================================================
# COMPONENT REGISTRY + SELECTION MENU
#
# Each component maps to one install function, its dependencies, and whether it
# needs root. The menu offers presets or a custom pick-list; dependencies are
# auto-included, and selected components always run in CANON_ORDER (the proven
# original pipeline order) so prerequisites run first.
# ============================================================================

declare -A COMP_FN COMP_ROOT COMP_DEPS COMP_DESC COMP_CHECK

reg() { # name fn root(y/n) deps desc
	COMP_FN["$1"]="$2"; COMP_ROOT["$1"]="$3"; COMP_DEPS["$1"]="$4"; COMP_DESC["$1"]="$5"
}

# Optional post-install verification for components whose install function can
# exit 0 while the real work failed. Register a check with check() and it runs
# after the component; a non-zero return is reported like an install failure.
# Components without a check are trusted on exit status alone (the default).
check() { COMP_CHECK["$1"]="$2"; }

# nvim-plugins runs headless nvim, which exits 0 even when Lazy restore
# or a treesitter build fails -- exactly how the missing tree-sitter CLI hid for
# a whole run. Assert the artifacts actually landed.
checkNvimPlugins() {
	local ok=0
	command -v tree-sitter >/dev/null 2>&1 || { echo "  [check] tree-sitter CLI not on PATH"; ok=1; }
	[ -d "$HOME/.local/share/nvim/lazy/blink.cmp" ] || { echo "  [check] lazy.nvim plugins not installed"; ok=1; }
	local nparser
	nparser=$(ls "$HOME/.local/share/nvim/site/parser" 2>/dev/null | wc -l)
	[ "$nparser" -ge 10 ] || { echo "  [check] only $nparser treesitter parsers built (expected >=10)"; ok=1; }
	return $ok
}

reg config       installConfigDeploy  n ""                           "Deploy all dotfiles (the floor)"
reg personal-config installPersonalConfig n ""                       "SSH hosts + Claude settings/agents (personal machines only)"
reg syspkgs-core installSyspkgsCore    y ""                           "apt: core system packages"
reg syspkgs-full installSyspkgsFull    y ""                           "apt: full extras (texlive, gdb deps, java)"
reg rust         installRust           n ""                           "Rust/Cargo (rustup)"
reg go           installGo             y ""                           "Go toolchain"
reg node         installNode           y ""                           "Node.js + npm globals"
reg pipx-tools   installPipxTools      n "syspkgs-core"               "clangd, clang-format (pinned), autopep8, isort, pyright"
reg treesitter-cli installTreesitterCli n ""                          "tree-sitter CLI (prebuilt, no Rust needed)"
reg cargo-tools  installCargoTools     n "rust treesitter-cli"        "asm-lsp, eza, bat, ripgrep, git-delta, stylua"
reg ltex         installLtex           n "syspkgs-core"               "ltex-ls-plus (LaTeX grammar/spell LSP)"
reg alacritty    installAlacritty      n "rust syspkgs-core"          "Alacritty terminal (cargo build)"
reg shell        installShell          y "syspkgs-core"               "zsh + oh-my-zsh + fzf"
reg neovim       installNeovim         y ""                           "Neovim binary -> /opt"
reg plugins      installPlugins        n "shell"                      "powerlevel10k, zsh-autosuggestions"
reg nvim-plugins installNvimPlugins    n "neovim node plugins config treesitter-cli" "Neovim plugins (headless lazy.nvim restore/TS)"
check nvim-plugins checkNvimPlugins
reg font         installFont           n "syspkgs-core"               "0xProto Nerd Font"
reg theme        selectTheme           n ""                           "Pick Neovim colorscheme"
reg ghidra       installGhidra         y "syspkgs-full"               "Ghidra"
reg gdb          installGdb            y "syspkgs-full"               "GDB from source (multi-arch)"
reg gef-gep      installGefGep         y "gdb"                        "GEF + GEP (gdb plugins)"
reg lazydocker   installLazydocker     n "go"                         "lazydocker"
reg docker       installDocker         y ""                           "Docker CE"
reg libvirt      installLibvirt        y ""                           "QEMU/KVM + libvirt + virt-manager"
reg network      installNetwork        y "docker"                     "Firewall + static IP + services + compose"
reg sway         installSway           y "syspkgs-core config font alacritty plugins" "Sway desktop: WM, waybar, launcher, screenshot, portals"
reg removesnap   removeSnap            y ""                           "Remove snap (Ubuntu)"

# Canonical execution order (mirrors the original FULL pipeline).
CANON_ORDER=(removesnap syspkgs-core syspkgs-full pipx-tools go rust treesitter-cli cargo-tools ltex alacritty node libvirt docker shell neovim ghidra lazydocker gdb gef-gep font plugins theme config personal-config nvim-plugins sway network)

PRESET_PERSONAL="removesnap syspkgs-core syspkgs-full pipx-tools go rust treesitter-cli cargo-tools ltex alacritty node libvirt docker shell neovim ghidra lazydocker gdb gef-gep font plugins theme config personal-config nvim-plugins sway network"
PRESET_DEVCORE="config syspkgs-core rust go node pipx-tools cargo-tools alacritty shell plugins neovim nvim-plugins font theme"

# Capability detection (Debian/Ubuntu apt-based by design).
# CAN_ROOT here is PROVISIONAL: `command -v sudo` proves the binary exists, not
# that this user may use it (a locked corporate box has sudo installed but the
# user is not in sudoers). It drives the informational header only; run_selection
# re-validates with `sudo -v` before running anything that actually needs root.
if [ "$(id -u)" -eq 0 ] || command -v sudo >/dev/null 2>&1; then CAN_ROOT=1; else CAN_ROOT=0; fi
command -v apt-get >/dev/null 2>&1 && HAS_APT=1 || HAS_APT=0

# OS-version guard. Below the per-distro minimum, only the dotfiles + user-space
# dev-core (PRESET_DEVCORE) are offered; the GUI desktop and full-system pieces
# need a recent OS, while the toolchain and dotfiles work fine on old releases.
# Override with ALLOW_OLD_OS=1. Distros without a known minimum (or no VERSION_ID,
# e.g. Debian testing) are not gated — fail open.
declare -A OS_MIN=([ubuntu]=24.04 [debian]=13)
OLD_OS=0
OS_MIN_REQ="${OS_MIN[$DISTRO]:-}"
if [ "${ALLOW_OLD_OS:-0}" != "1" ] && [ -n "$OS_MIN_REQ" ] && [ -n "$OS_VERSION" ]; then
	if [ "$(printf '%s\n%s\n' "$OS_MIN_REQ" "$OS_VERSION" | sort -V | head -1)" = "$OS_VERSION" ] &&
		[ "$OS_VERSION" != "$OS_MIN_REQ" ]; then
		OLD_OS=1
	fi
fi
# Set once resolve_deps exists (needs the transitive dev-core closure, e.g.
# treesitter-cli is a dep of nvim-plugins but not named in the preset).
OLD_OS_ALLOW=""

# True when a component is withheld solely because the OS is below the minimum.
os_gated() {
	[ "$OLD_OS" -eq 1 ] || return 1
	case " $OLD_OS_ALLOW " in *" $1 "*) return 1 ;; esac
	return 0
}

# A component is runnable here if we have the privilege/tooling it needs.
comp_available() {
	local c="$1"
	os_gated "$c" && return 1
	[ "${COMP_ROOT[$c]}" = "y" ] && [ "$CAN_ROOT" -eq 0 ] && return 1
	case "$c" in
		syspkgs-core|syspkgs-full|docker|libvirt|network|removesnap)
			[ "$HAS_APT" -eq 1 ] || return 1 ;;
	esac
	return 0
}

# Expand a selection with all transitive deps, emitted in canonical order.
resolve_deps() {
	local -A seen=()
	local queue=($1) c d
	while [ ${#queue[@]} -gt 0 ]; do
		c="${queue[0]}"; queue=("${queue[@]:1}")
		[ -n "${seen[$c]:-}" ] && continue
		seen[$c]=1
		for d in ${COMP_DEPS[$c]}; do
			[ -n "${seen[$d]:-}" ] || queue+=("$d")
		done
	done
	local out=() x
	for x in "${CANON_ORDER[@]}"; do
		[ -n "${seen[$x]:-}" ] && out+=("$x")
	done
	echo "${out[*]}"
}

# Below-threshold allowlist = dotfiles + the full user-space dev-core closure
# (resolve_deps pulls transitive deps the preset doesn't name, e.g. treesitter-cli).
OLD_OS_ALLOW="$(resolve_deps "$PRESET_DEVCORE")"

run_selection() {
	local resolved; resolved="$(resolve_deps "$1")"
	local c rc needs_root=0 skipped=() failed=()

	# Re-validate CAN_ROOT before printing the plan: the provisional value only
	# knows sudo exists. Only probe when the selection actually needs root, so a
	# pure user-space pick never triggers a password prompt.
	#   `sudo -n true` succeeds non-interactively under NOPASSWD (and keeps
	#     unattended runs working); note `sudo -v` FAILS under NOPASSWD, so it
	#     cannot be the primary probe.
	#   Falling back to `sudo -v </dev/tty` prompts a password-sudo user once and
	#     validates. Reading from /dev/tty (not the script's stdin) keeps it from
	#     swallowing menu input on a piped run and makes it fail fast with no tty.
	# Both fail (not in sudoers, or no tty to prompt) -> CAN_ROOT=0, and the root
	# components are skipped as "assumed already satisfied" instead of failing
	# mid-run on `sudo apt...`.
	for c in $resolved; do
		[ "${COMP_ROOT[$c]}" = "y" ] && { needs_root=1; break; }
	done
	if [ "$needs_root" -eq 1 ] && [ "$(id -u)" -ne 0 ]; then
		if command -v sudo >/dev/null 2>&1 && { sudo -n true 2>/dev/null || sudo -v </dev/tty; }; then
			CAN_ROOT=1
		else
			CAN_ROOT=0
			echo ""
			echo "[!] Root components are selected but sudo could not be validated"
			echo "    (not in sudoers, or no terminal for the password prompt)."
			echo "    Those components will be skipped, assuming their system"
			echo "    dependencies are already present."
		fi
	fi

	echo ""
	echo "[+] Plan (dependencies resolved, in order):"
	for c in $resolved; do
		if comp_available "$c"; then
			printf "    - %-13s %s\n" "$c" "${COMP_DESC[$c]}"
		else
			skipped+=("$c")
			if os_gated "$c"; then
				printf "    - %-13s %s  [SKIP: needs %s >= %s]\n" "$c" "${COMP_DESC[$c]}" "$DISTRO" "$OS_MIN_REQ"
			else
				printf "    - %-13s %s  [SKIP: missing capability]\n" "$c" "${COMP_DESC[$c]}"
			fi
		fi
	done
	[ ${#skipped[@]} -gt 0 ] && echo "" && \
		echo "[!] ${#skipped[@]} component(s) will be skipped (need root/apt); assuming already satisfied."
	echo ""
	read -r -p "Proceed? (y/N): " ok
	[[ "$ok" =~ ^[Yy]$ ]] || { echo "[*] Aborted."; exit 0; }
	for c in $resolved; do
		comp_available "$c" || { echo "[*] Skipping $c (missing capability)"; continue; }
		echo ""
		echo "==== $c : ${COMP_DESC[$c]} ===="
		"${COMP_FN[$c]}"
		rc=$?
		if [ "$rc" -ne 0 ]; then
			echo "[!] FAILED: $c (exit $rc)"
			failed+=("$c")
		elif [ -n "${COMP_CHECK[$c]:-}" ] && ! "${COMP_CHECK[$c]}"; then
			echo "[!] FAILED (post-check): $c installed but its artifacts are missing"
			failed+=("$c")
		fi
	done
	echo ""
	# A component that exits non-zero is reported here rather than being lost in
	# the scrollback. Note this only catches failures the function actually
	# returns: steps whose last command succeeds while the work inside it failed
	# (headless nvim always exits 0, for instance) still need a post-check.
	if [ ${#failed[@]} -gt 0 ]; then
		echo "[!] ${#failed[@]} component(s) FAILED:"
		for c in "${failed[@]}"; do
			printf "    - %-13s %s\n" "$c" "${COMP_DESC[$c]}"
		done
		echo ""
		echo "[!] Fix the cause, then re-run just those components (menu option 4)."
		return 1
	fi
	echo "[+] Done. Restart your shell (or: source ~/.zshrc)."
}

# ---------------------------------------------------------------------------
# Menu
# ---------------------------------------------------------------------------
echo "[!] Installation script by Josep Comes (Debian/Ubuntu, apt-based)."
echo ""
[ "$CAN_ROOT" -eq 1 ] && echo "[*] root: available" || echo "[*] root: NONE — apt/system components will be skipped"
[ "$HAS_APT" -eq 1 ] || echo "[*] apt: not found — syspkgs/docker/libvirt/network unavailable on this box"
[ "$OLD_OS" -eq 1 ] && echo "[*] OS: $DISTRO $OS_VERSION is below the $OS_MIN_REQ minimum — GUI/full components gated to config + dev-core (override: ALLOW_OLD_OS=1)"
echo ""
echo "[?] Choose what to install:"
echo "    1) personal  - full personal environment (everything)"
echo "    2) dev-core  - shell + editor + tmux + cargo tools (corporate-friendly)"
echo "    3) config    - deploy dotfiles only (no installs)"
echo "    4) custom    - pick components individually"
echo ""
read -r -p "Enter choice [1-4] (default: 1): " menu_choice

case "$menu_choice" in
	2) SELECTION="$PRESET_DEVCORE" ;;
	3) SELECTION="config" ;;
	4)
		echo ""
		echo "[?] Available components (dependencies are added automatically):"
		declare -a MENU_IDX
		i=1
		for c in "${CANON_ORDER[@]}"; do
			MENU_IDX[$i]="$c"
			avail=""
			if os_gated "$c"; then avail="   [needs $DISTRO >= $OS_MIN_REQ]"
			elif ! comp_available "$c"; then avail="   [unavailable here]"; fi
			printf "   %2d) %-13s %s%s\n" "$i" "$c" "${COMP_DESC[$c]}" "$avail"
			i=$((i + 1))
		done
		echo ""
		read -r -p "Enter numbers (space-separated): " picks
		SELECTION=""
		for n in $picks; do
			[ -n "${MENU_IDX[$n]:-}" ] && SELECTION="$SELECTION ${MENU_IDX[$n]}"
		done
		;;
	*) SELECTION="$PRESET_PERSONAL" ;;  # 1 or empty (default) -> full personal env
esac

run_selection "$SELECTION"
