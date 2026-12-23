# frozen_string_literal: true

cask "spindle" do
  version "0.1.0"
  sha256 "4b24d3979cce8b692161f717c86ee0552eda7c9ded366fefda62855111dcb123"

  url "https://github.com/Seo650/Spindle/releases/download/v#{version}/Spindle-#{version}.zip"
  name "Spindle"
  desc "Capture quick Markdown notes to Obsidian from the menu bar"
  homepage "https://github.com/Seo650/Spindle"

  depends_on macos: :sonoma

  app "Spindle.app"

  # Spindle is not notarized by Apple. Clearing the download flag here saves the "Open Anyway" trip through
  # System Settings. Done before the app is moved, so macOS does not ask for App Management permission.
  preflight_steps do
    run "/usr/bin/xattr", args: ["-dr", "com.apple.quarantine", "{{staged_path}}/Spindle.app"], must_succeed: false
  end

  uninstall quit: "io.github.seo650.spindle"

  zap trash: [
    "~/Library/Application Support/Spindle",
    "~/Library/Preferences/io.github.seo650.spindle.plist",
  ]

  caveats <<~EOS
    Spindle is self-signed and not notarized by Apple. This cask removes the quarantine flag from
    Spindle.app so that it opens without a warning. If macOS still blocks it, open
    System Settings > Privacy & Security and click "Open Anyway".
    macOS may ask for access to the folder your vault is in.
  EOS
end
