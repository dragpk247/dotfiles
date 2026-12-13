#!/usr/bin/env python3
"""
Omarchy Dotfiles Installer / Restorer
Restores all Omarchy shell plugins, shell.json, HexaCore workstation,
Hyprland shortcuts/bindings, and shortcut helper scripts.
"""

import os
import sys
import json
import shutil
import subprocess
from datetime import datetime
from pathlib import Path

DOTFILES_DIR = Path(__file__).resolve().parent.parent
OMARCHY_PLUGINS_DEST = Path.home() / ".config" / "omarchy" / "plugins"
OMARCHY_SHELL_DEST = Path.home() / ".config" / "omarchy" / "shell.json"
OMARCHY_EXTENSIONS_DEST = Path.home() / ".config" / "omarchy" / "extensions"
OMARCHY_SETTINGS_DEST = Path.home() / ".local" / "state" / "omarchy" / "settings"
HYPR_DEST = Path.home() / ".config" / "hypr"
BIN_DEST = Path.home() / ".local" / "bin"
HYPR_BINDINGS = HYPR_DEST / "bindings.lua"

MANIFEST_PATH = DOTFILES_DIR / "omarchy" / "plugins" / "plugins.json"
CUSTOM_PLUGINS_SRC = DOTFILES_DIR / "omarchy" / "plugins" / "custom"
HEXACORE_SRC = DOTFILES_DIR / "hexacore"
HYPR_SRC = DOTFILES_DIR / "hypr"
SHORTCUT_SCRIPTS_SRC = DOTFILES_DIR / "shortcuts" / "scripts"
OMARCHY_EXTENSIONS_SRC = DOTFILES_DIR / "omarchy" / "extensions"
SETTINGS_SRC = DOTFILES_DIR / "omarchy" / "settings"

def run_cmd(cmd, cwd=None, check=True):
    res = subprocess.run(cmd, cwd=cwd, shell=isinstance(cmd, str), capture_output=True, text=True)
    if check and res.returncode != 0:
        raise RuntimeError(f"Command failed ({res.returncode}): {cmd}\nStderr: {res.stderr}")
    return res

def install_plugins():
    print("==> Installing Omarchy plugins...")
    OMARCHY_PLUGINS_DEST.mkdir(parents=True, exist_ok=True)

    if not MANIFEST_PATH.exists():
        print(f"    Error: Manifest file {MANIFEST_PATH} not found.")
        return

    with open(MANIFEST_PATH, "r") as f:
        data = json.load(f)

    # 1. Install upstream plugins
    upstream_list = data.get("upstream_plugins", [])
    print(f"    Found {len(upstream_list)} upstream plugins to install/update.")
    for plugin in upstream_list:
        pid = plugin["id"]
        url = plugin["repo_url"]
        target = OMARCHY_PLUGINS_DEST / pid

        if target.exists() and (target / ".git").exists():
            print(f"    [Updating] {pid}...")
            run_cmd(["git", "-C", str(target), "pull", "--rebase"], check=False)
        else:
            if target.exists():
                shutil.rmtree(target)
            print(f"    [Cloning]  {pid} from {url}...")
            run_cmd(["git", "clone", url, str(target)], check=False)

    # 2. Install custom plugins
    custom_list = data.get("custom_plugins", [])
    print(f"    Found {len(custom_list)} custom plugins to restore.")
    for plugin in custom_list:
        pid = plugin["id"]
        src = CUSTOM_PLUGINS_SRC / pid
        target = OMARCHY_PLUGINS_DEST / pid

        if not src.exists():
            print(f"    Warning: Custom plugin source not found for {pid} at {src}")
            continue

        if target.is_symlink() or target.is_file():
            target.unlink()
        elif target.exists():
            shutil.rmtree(target)
        shutil.copytree(src, target)
        print(f"    [Installed] {pid} -> {target}")

def install_shell_config():
    print("==> Restoring Omarchy shell configuration...")
    import socket
    hostname = socket.gethostname().lower()
    layouts_dir = DOTFILES_DIR / "omarchy" / "layouts"

    if "laptop" in hostname and (layouts_dir / "shell.laptop.json").exists():
        src_shell = layouts_dir / "shell.laptop.json"
        print(f"    Detected laptop host ({hostname}); using {src_shell.name}")
    elif (layouts_dir / "shell.desktop.json").exists():
        src_shell = layouts_dir / "shell.desktop.json"
        print(f"    Detected desktop host ({hostname}); using {src_shell.name}")
    else:
        src_shell = DOTFILES_DIR / "omarchy" / "shell.json"

    if src_shell.exists():
        if OMARCHY_SHELL_DEST.exists():
            backup_path = OMARCHY_SHELL_DEST.with_suffix(f".json.bak.{int(datetime.now().timestamp())}")
            shutil.copy2(OMARCHY_SHELL_DEST, backup_path)
            print(f"    Backed up existing shell.json to {backup_path.name}")
        shutil.copy2(src_shell, OMARCHY_SHELL_DEST)
        print(f"    Restored {OMARCHY_SHELL_DEST}")
    else:
        print("    Warning: omarchy/shell.json not found in dotfiles.")

def install_settings():
    print("==> Restoring Omarchy settings...")
    OMARCHY_SETTINGS_DEST.mkdir(parents=True, exist_ok=True)
    src_workflows = SETTINGS_SRC / "dev-workflows.json"
    if src_workflows.exists():
        dest_workflows = OMARCHY_SETTINGS_DEST / "dev-workflows.json"
        if dest_workflows.exists():
            backup = dest_workflows.with_suffix(f".json.bak.{int(datetime.now().timestamp())}")
            shutil.copy2(dest_workflows, backup)
            print(f"    Backed up existing dev-workflows.json to {backup.name}")
        shutil.copy2(src_workflows, dest_workflows)
        print(f"    Restored {dest_workflows}")

def install_shortcuts():
    print("==> Restoring Omarchy shortcuts & Hyprland bindings...")
    HYPR_DEST.mkdir(parents=True, exist_ok=True)
    BIN_DEST.mkdir(parents=True, exist_ok=True)
    OMARCHY_EXTENSIONS_DEST.mkdir(parents=True, exist_ok=True)

    # 1. Restore Hyprland configs (bindings.lua, hyprland.lua, autostart.lua)
    for fname in ["bindings.lua", "hyprland.lua", "autostart.lua"]:
        src_file = HYPR_SRC / fname
        if src_file.exists():
            dest_file = HYPR_DEST / fname
            if dest_file.exists():
                backup = dest_file.with_suffix(f".lua.bak.{int(datetime.now().timestamp())}")
                shutil.copy2(dest_file, backup)
            shutil.copy2(src_file, dest_file)
            print(f"    Restored {dest_file}")

    # 2. Restore Omarchy Menu extensions
    src_menu = OMARCHY_EXTENSIONS_SRC / "omarchy-menu.jsonc"
    if src_menu.exists():
        dest_menu = OMARCHY_EXTENSIONS_DEST / "omarchy-menu.jsonc"
        shutil.copy2(src_menu, dest_menu)
        print(f"    Restored {dest_menu}")

    # 2b. Restore user XKB rules (e.g. winlock)
    xkb_src = DOTFILES_DIR / ".config" / "xkb"
    xkb_dest = Path.home() / ".config" / "xkb"
    if xkb_src.exists():
        xkb_dest.mkdir(parents=True, exist_ok=True)
        shutil.copytree(xkb_src, xkb_dest, dirs_exist_ok=True)
        print(f"    Restored user XKB rules -> {xkb_dest}")

    # 3. Restore shortcut helper scripts to ~/.local/bin
    if SHORTCUT_SCRIPTS_SRC.exists():
        for script_path in SHORTCUT_SCRIPTS_SRC.iterdir():
            if script_path.is_file():
                dest_bin = BIN_DEST / script_path.name
                shutil.copy2(script_path, dest_bin)
                dest_bin.chmod(0o755)
                print(f"    Installed shortcut helper: {script_path.name} -> {dest_bin}")

    # Reload Hyprland if running
    if shutil.which("hyprctl"):
        run_cmd(["hyprctl", "reload"], check=False)

def install_hexacore():
    print("==> Installing HexaCore Workstation...")
    BIN_DEST.mkdir(parents=True, exist_ok=True)
    src_wf = HEXACORE_SRC / "bin" / "workflow-hexacore"
    if src_wf.exists():
        target_wf = BIN_DEST / "workflow-hexacore"
        target_alias = BIN_DEST / "hexacore"
        shutil.copy2(src_wf, target_wf)
        target_wf.chmod(0o755)
        if target_alias.exists() or target_alias.is_symlink():
            target_alias.unlink()
        target_alias.symlink_to(target_wf)
        print(f"    Installed {target_wf} and alias {target_alias}")

    # Check keybinding
    if HYPR_BINDINGS.exists():
        content = HYPR_BINDINGS.read_text()
        if "workflow-hexacore" not in content:
            print("    Adding HexaCore keybinding to bindings.lua...")
            with open(HYPR_BINDINGS, "a") as f:
                f.write('\n-- HexaCore 6-workspace environment trigger\no.bind("SUPER + ALT + H", "Launch HexaCore 6-Workspace Workflow", "workflow-hexacore")\n')
            if shutil.which("hyprctl"):
                run_cmd(["hyprctl", "reload"], check=False)
        else:
            print("    HexaCore keybinding already present in bindings.lua.")

def install_omni():
    print("==> Installing OMNI CLI and remote tools...")
    BIN_DEST.mkdir(parents=True, exist_ok=True)
    omni_src = DOTFILES_DIR / "bin" / "omni"
    omni_dest = BIN_DEST / "omni"
    connect_dest = BIN_DEST / "connect"
    if omni_src.exists():
        omni_src.chmod(0o755)
        if omni_dest.exists() or omni_dest.is_symlink():
            omni_dest.unlink()
        omni_dest.symlink_to(omni_src)
        if connect_dest.exists() or connect_dest.is_symlink():
            connect_dest.unlink()
        connect_dest.symlink_to(omni_src)
        print(f"    Linked {omni_dest} and {connect_dest} -> {omni_src}")

def install_cli():
    print("==> Setting up omarchy-dotfiles CLI...")
    cli_src = DOTFILES_DIR / "bin" / "omarchy-dotfiles"
    cli_dest = BIN_DEST / "omarchy-dotfiles"
    if cli_src.exists():
        cli_src.chmod(0o755)
        if cli_dest.exists() or cli_dest.is_symlink():
            cli_dest.unlink()
        cli_dest.symlink_to(cli_src)
        print(f"    Linked {cli_dest} -> {cli_src}")

def install_hooks():
    print("==> Restoring Omarchy event hooks...")
    hooks_src = DOTFILES_DIR / "omarchy" / "hooks"
    hooks_dest = Path.home() / ".config" / "omarchy" / "hooks"
    if hooks_src.exists():
        for hook_dir in hooks_src.iterdir():
            if hook_dir.is_dir():
                target_dir = hooks_dest / hook_dir.name
                target_dir.mkdir(parents=True, exist_ok=True)
                for hook_file in hook_dir.iterdir():
                    if hook_file.is_file():
                        target_file = target_dir / hook_file.name
                        shutil.copy2(hook_file, target_file)
                        target_file.chmod(0o755)
                        print(f"    Installed hook: {hook_file.name} -> {target_file}")

def main():
    install_plugins()
    install_shell_config()
    install_settings()
    install_shortcuts()
    install_hexacore()
    install_omni()
    install_cli()
    install_hooks()
    print("\n✓ All components installed successfully!")

if __name__ == "__main__":
    main()
