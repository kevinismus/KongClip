cask "kongclip" do
  version "1.0.0"
  sha256 "6145777bb736c0984f13cc7e3ffc34f6c396655773ca62977be97625e39c41ee"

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
