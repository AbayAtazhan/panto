cask "panto" do
  version "0.7.0"
  sha256 "fbc0bb0fbfb2138231f98a47b2649cf5b3dff9de653604e4dfa48b1017dbe299"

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
