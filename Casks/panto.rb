cask "panto" do
  version "0.7.0"
  sha256 "4e01cbcb7abcdfb5a3321b65afc03589b20b90f6eaf46a1a562666854a5e773c"

  url "https://github.com/AbayAtazhan/panto/releases/download/v#{version}/Panto.dmg"
  name "Panto"
  desc "Record a screen, edit zooms and export videos"
  homepage "https://github.com/AbayAtazhan/panto"

  depends_on macos: :sequoia

  app "Panto.app"

  caveats <<~EOS
    This release is not notarized by Apple. If macOS blocks it, build from source.
    Recordings and saved project files are preserved when uninstalling.
  EOS

  zap trash: [
    "~/Library/Logs/Panto.log",
    "~/Library/Preferences/app.panto.recorder.plist",
  ]
end
