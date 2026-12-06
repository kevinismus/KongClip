cask "kongclip" do
  version "1.0.0"
  sha256 "1cf1945b386f2e344c88946b9c18876976c425df83ab0a61d18c67594a43b5d9"

  url "https://github.com/kevinismus/KongClip/releases/download/v#{version}/KongClip-#{version}-universal.dmg"
  name "KongClip"
  desc "Native macOS clipboard history manager inspired by Windows Win+V"
  homepage "https://github.com/kevinismus/KongClip"

  depends_on macos: ">= :sonoma"

  app "KongClip.app"

  zap trash: [
    "~/Library/Application Support/KongClip",
    "~/Library/Preferences/com.kevinismus.KongClip.plist",
  ]
end
