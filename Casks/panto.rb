cask "panto" do
  version "0.7.1"
  sha256 "5e48c4dd04fb29be750337522a7802267da28585d0068c12bb89e558a73b0ae6"

  url "https://github.com/AbayAtazhan/panto/releases/download/v#{version}/Panto.dmg"
  name "Panto"
  desc "Record a screen, edit zooms and export videos"
  homepage "https://github.com/AbayAtazhan/panto"

  depends_on macos: :sequoia

  app "Panto.app"

  caveats <<~EOS
    Panto is not notarized by Apple yet. If macOS blocks the first launch, open
    System Settings > Privacy & Security, scroll down and click "Open Anyway".
    Recordings and saved project files are preserved when uninstalling.
  EOS

  zap trash: [
    "~/Library/Logs/Panto.log",
    "~/Library/Preferences/app.panto.recorder.plist",
  ]
end
