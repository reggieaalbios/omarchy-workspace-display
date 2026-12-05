# Changelog

## Unreleased

### Bug Fixes

- Bound settings reads and the number of saved workspaces and layouts. Cap
  login auto-launch at 24 app attempts or 90 seconds.
- Prevent saved layouts from running custom shell commands at login. Layouts
  containing custom commands can still be launched manually.

## v0.4.2

- Saved layouts verify that a window came from the launch before moving or
  arranging it. Unrelated windows keep their workspace and window state.
- If an application opens its window through an existing process, the layout
  may report the app as missing and continue with the remaining steps.

## v0.4.1

- Fixed theme colours on Qt 6.12 by explicitly using the Omarchy palette.
- Refreshed the README preview with the focused-window outline, Scratchpad
  Auto-launch settings, and Dwindle layout editor.

## v0.4.0

### Added

- The bar outlines the exact focused window icon, even when several windows
  share the same app icon. The outline follows the icon shape and works in
  split and maximized views.
- VMware and KeePass now have dedicated app glyphs.

### Changed

- Numbered workspaces and Scratchpad share the same tile styling. The focused
  tile uses a filled background, and inactive tiles retain their colour tints.
- Visible pinned Drop Mode windows appear under Scratchpad while it is open.
  If Scratchpad closes while a Drop Mode window stays visible, its icon returns
  to the numbered workspace.

### Fixed

- Scratchpad settings can open from the Scratchpad tile. Keyboard shortcuts
  anchor the editor to the requested tile when it is visible, matching
  right-click.
- Clicking the Auto-launch selector a second time closes its list without
  reopening it.
- After dismissing the colour picker by clicking elsewhere, one click on the
  colour swatch reopens it.

## v0.3.0

- Added named Dwindle and Scrolling launch layouts for numbered workspaces and
  Scratchpad, with manual launch and optional login auto-launch.
- Added keyboard navigation for the workspace editor and its dropdowns.
- Improved app glyph matching and colour picker dismissal.

## v0.1.0

- Initial release with workspace names, colours, app icons, and a compact
  Scratchpad indicator.
- Added right-click workspace settings and optional Hyprland keybindings.
